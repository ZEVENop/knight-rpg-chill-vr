class_name SheatheController
extends Node3D
## SheatheController — draw / sheathe weapon system (external
## controller: player, combat and locomotion code stay untouched).
##
## Toggle with R (physical key; note "rest" also uses R, but rest
## only acts at a campfire/bed via the Interactor, so the two never
## fight in practice) or the DRAW touch button this controller
## draws itself on touch platforms (no touch_controls edit needed).
##
## What it does:
##  * TPP: the class weapon is reparented from the hand onto a
##    carry anchor built on the knight model, with an eased arc
##    animation + a reach-to-hip/back arm pose blended AFTER the
##    locomotion pass (tree order), so it never fights the gait.
##      knight: sword -> hip scabbard (mesh built here), shield -> back
##      mage:   staff -> back (diagonal)
##      elf:    bow   -> back (diagonal, quiver already on model)
##      dwarf:  axe   -> back (belt loop anchor also provided)
##  * FPP/VR: SwordPivot/ShieldPivot view-models hide; drawing
##    slides the weapon child up into the guard pose. TPP drawn
##    sword's home is the RightHand anchor (grip origin, blade
##    forward in guard); carry/draw reparents Sword between
##    RightHand and the hip scabbard anchor, preserving the
##    village/Chill/calm-riding auto-sheathe behaviour.
##  * Auto-draw on attack press (toggleable, persisted to
##    user://sheathe.cfg). With auto-draw OFF, attack presses are
##    swallowed while sheathed.
##  * Village guards stand with spears slung on their backs
##    (one cheap pass; guards all live in safe zones).
##
## Locomotion integration contract (for the locomotion pass):
##  * player metadata: "weapon_sheathed" (bool),
##    "arm_swing_weight_l"/"arm_swing_weight_r" (0..1 — 1.0 when
##    sheathed for a natural free swing, damped when drawn),
##    "sheathe_arm_pose" (Dictionary of overrides while drawing).
##  * signals sheathe_changed / draw_started / sheathe_started.
## Until locomotion reads those, this controller adds the extra
## free-swing itself post-gait from the animator's phase, which
## is additive-only and cannot accumulate (locomotion rewrites
## arm rotations absolutely every frame).
##
## Model rebuilds (equipment change, class switch) free the old
## model children — including carried weapons and anchors. A
## 0.25 s poll detects the new model/weapon and re-applies the
## sheathed state to the fresh weapon.

signal sheathe_changed(is_sheathed: bool)
signal draw_started
signal sheathe_started

const TRANSITION_TIME: float = 0.45
const CONFIG_PATH: String = "user://sheathe.cfg"

## Main TPP weapon node name per class (view-model is always
## named "Sword" by ClassVisuals.build_viewmodel).
const WEAPON_NODE: Dictionary = {
	"knight": "Sword", "mage": "Staff", "elf": "Bow", "dwarf": "Axe",
}
## Carry anchor per class + local transform of the weapon on it.
## Weapon grip is at the node origin, blade/shaft along +Y.
const CARRY: Dictionary = {
	"knight": {"anchor": "CarryHipL",
		"pos": Vector3(0.0, 0.02, 0.0),
		"rot": Vector3(deg_to_rad(166.0), 0.0, 0.0)},
	"mage": {"anchor": "CarryBack",
		"pos": Vector3(0.10, -0.05, 0.02),
		"rot": Vector3(deg_to_rad(-8.0), 0.0, deg_to_rad(24.0))},
	"elf": {"anchor": "CarryBack",
		"pos": Vector3(-0.08, 0.0, 0.03),
		"rot": Vector3(deg_to_rad(-6.0), deg_to_rad(12.0), deg_to_rad(-28.0))},
	"dwarf": {"anchor": "CarryBack",
		"pos": Vector3(0.05, 0.12, 0.02),
		"rot": Vector3(deg_to_rad(168.0), 0.0, deg_to_rad(-20.0))},
}
const SHIELD_CARRY_POS := Vector3(0.04, 0.02, 0.17)
const SHIELD_CARRY_ROT := Vector3(deg_to_rad(6.0), deg_to_rad(180.0), 0.0)

var is_sheathed: bool = false
var auto_draw_on_attack: bool = true
## Auto-sheathe in safe villages / Chill / peaceful walking /
## riding, and auto-draw (with a metallic "shing!") on attack,
## block or nearby combat. A manual toggle overrides auto-
## sheathe for 25 s; danger always auto-draws.
var auto_sheathe_enabled: bool = true
const MANUAL_OVERRIDE_MS: int = 25000
const PEACEFUL_AFTER_COMBAT_MS: int = 8000
## Exposed for locomotion: 1.0 = free natural swing (sheathed).
var arm_swing_weight_l: float = 0.35
var arm_swing_weight_r: float = 0.35

var _player: Node3D
var _combat: Node
var _model: Node3D
var _anchors: Dictionary = {} # anchor name -> Node3D
var _carried: Array = [] # [{node, home_parent, home_transform, anchor, carry_transform}]
var _transition: float = -1.0 # 0..1 while animating, -1 idle
var _transition_to_sheathed: bool = false
var _poll_timer: float = 0.0
var _guards_done: bool = false
var _touch_button: Button
var _manual_override_until: int = 0
var _last_danger_msec: int = -100000
var _auto_timer: float = 0.0
var _combat_wired: bool = false
var _previous_carried: Dictionary = {}
var _fpp_rest: Dictionary = {} # pivot child -> rest transform


func _ready() -> void:
	add_to_group("sheathe_controller")
	# Run after the player's physics locomotion pass, which
	# rewrites arm/sword rotations every physics frame.
	process_physics_priority = 100
	_load_config()
	_build_touch_button()
	call_deferred("refresh")
	# Equipment/class rebuilds replace the model; re-carry after
	# they finish (deferred so all rebuild handlers run first).
	ProgressManager.equipment_changed.connect(
		func() -> void: call_deferred("refresh"))


# ------------------------------------------------------------------
# Public API
# ------------------------------------------------------------------

func toggle_sheathe() -> void:
	set_sheathed(not is_sheathed, false, true)


func draw_weapon() -> void:
	set_sheathed(false)


func sheathe_weapon() -> void:
	set_sheathed(true)


## instant=true skips the arc animation (tests, capture, model
## rebuild re-apply). Returns false if no player/weapon found yet.
func set_sheathed(value: bool, instant: bool = false,
		manual: bool = false) -> bool:
	if manual:
		_manual_override_until = Time.get_ticks_msec() \
			+ MANUAL_OVERRIDE_MS
	if not refresh():
		return false
	if value == is_sheathed and _transition < 0.0 and not instant:
		return true
	is_sheathed = value
	_publish_state()
	if value:
		sheathe_started.emit()
		_begin_carry()
	else:
		draw_started.emit()
		_begin_draw()
	if instant:
		_finish_transition()
	else:
		_transition = 0.0
		_transition_to_sheathed = value
		if value:
			AudioManager.play_sfx("mug_clink", -10.0, 0.03)
		else:
			_play_shing()
	sheathe_changed.emit(is_sheathed)
	_update_touch_button()
	return true


func set_auto_draw(value: bool) -> void:
	auto_draw_on_attack = value
	_save_config()


func set_auto_sheathe(value: bool) -> void:
	auto_sheathe_enabled = value
	_save_config()


func _save_config() -> void:
	var config := ConfigFile.new()
	config.set_value("sheathe", "auto_draw_on_attack",
		auto_draw_on_attack)
	config.set_value("sheathe", "auto_sheathe_enabled",
		auto_sheathe_enabled)
	config.save(CONFIG_PATH)


## Metallic "shing!" — layered steel ring + whoosh as the blade
## leaves the scabbard (synth has no dedicated draw sample).
func _play_shing() -> void:
	AudioManager.play_sfx("crit_hit", -11.0, 0.01)
	AudioManager.play_sfx("swing_1", -8.0, 0.02)
	AudioManager.play_sfx("block_clang", -19.0, 0.01)


## One auto-sheathe/draw decision. Called at 2 Hz from _process;
## public so tests can drive it deterministically.
func auto_check() -> void:
	if _player == null or not is_instance_valid(_player) \
			or not GameState.session_started \
			or GameState.controls_locked or GameState.dialogue_active:
		return
	var now := Time.get_ticks_msec()
	if _danger_nearby():
		_last_danger_msec = now
		if is_sheathed:
			set_sheathed(false) # shing! — combat auto-draw
		return
	if is_sheathed or not auto_sheathe_enabled:
		return
	if now < _manual_override_until:
		return # player explicitly drew; respect it for a while
	if _combat != null and (_combat.is_swinging()
			or bool(_combat.get("is_blocking"))):
		return
	var peaceful: bool = GameState.is_chill() \
		or ProgressManager.is_safe_position(_player.global_position) \
		or _player.get("mounted_horse") != null \
		or now - _last_danger_msec > PEACEFUL_AFTER_COMBAT_MS
	if peaceful:
		set_sheathed(true)


func current_class_id() -> String:
	return ProgressManager.character_class \
		if ProgressManager.character_class in WEAPON_NODE else "knight"


## (Re)find player/model/weapon and (re)build carry anchors.
## Safe to call any time; cheap when nothing changed.
func refresh() -> bool:
	if _player == null or not is_instance_valid(_player):
		_player = get_tree().get_first_node_in_group("player") as Node3D
		if _player == null:
			return false
		_combat = _player.get_node_or_null("XROrigin3D/XRCamera3D/Combat")
		if _combat != null and not _combat_wired:
			_combat_wired = true
			_combat.damaged.connect(func(_a: float, _b: bool) -> void:
				_last_danger_msec = Time.get_ticks_msec()
				if is_sheathed:
					set_sheathed(false))
	var model := _player.get_node_or_null("KnightModel") as Node3D
	if model == null:
		return false
	if model != _model or not _anchors_valid(model):
		_model = model
		_carried.clear()
		_build_anchors(model)
		if is_sheathed:
			# Fresh model (class/equipment rebuild): re-carry the
			# new weapon immediately so state stays truthful.
			_begin_carry()
			_finish_transition()
	_publish_state()
	return true


func anchor_named(anchor_name: String) -> Node3D:
	var anchor: Variant = _anchors.get(anchor_name)
	return anchor if anchor != null and is_instance_valid(anchor) else null


## The TPP weapon node currently carried (or in hand when drawn).
func tpp_weapon() -> Node3D:
	if _model == null or not is_instance_valid(_model):
		return null
	return _find_weapon(_model, current_class_id())


# ------------------------------------------------------------------
# Input: R toggle, auto-draw / attack block, touch button
# ------------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if TouchControls.is_emulated_mouse_event(event):
		return
	if GameState.controls_locked or GameState.dialogue_active \
			or get_tree().paused or not GameState.session_started:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo \
				and key.physical_keycode == KEY_R:
			# Don't steal R from the campfire sit/stand flow.
			var rest := get_tree().get_first_node_in_group("rest_controller")
			if rest != null and bool(rest.get("is_sitting")):
				return
			toggle_sheathe()
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed("block") and is_sheathed:
		draw_weapon() # BLK auto-draws with a shing, block proceeds
		return
	if event.is_action_pressed("attack") and is_sheathed:
		if auto_draw_on_attack:
			# _input runs before the player's _unhandled_input,
			# so the same press both draws and swings.
			draw_weapon()
		else:
			get_viewport().set_input_as_handled()


func _build_touch_button() -> void:
	# DRAW/SHEATHE lives in the touch-controls action cluster now;
	# this controller no longer builds a duplicate button.
	_touch_button = null


func _update_touch_button() -> void:
	if _touch_button != null:
		_touch_button.text = "DRAW" if is_sheathed else "SHEATHE"
		_touch_button.visible = _wants_touch() \
			and GameState.session_started \
			and not GameState.controls_locked \
			and not get_tree().paused


static func _wants_touch() -> bool:
	if "--touch-controls" in OS.get_cmdline_user_args():
		return true
	return OS.get_name() in ["Android", "iOS"] \
		or DisplayServer.is_touchscreen_available()


# ------------------------------------------------------------------
# Carry anchors + scabbard mesh
# ------------------------------------------------------------------

func _anchors_valid(model: Node3D) -> bool:
	for anchor_name in ["CarryHipL", "CarryBack", "CarryBeltR"]:
		var anchor: Variant = _anchors.get(anchor_name)
		if anchor == null or not is_instance_valid(anchor) \
				or not model.is_ancestor_of(anchor):
			return false
	return true


## Anchors hang off UpperPivot when locomotion built one (so they
## lean/roll with the torso), else off the model root. Positions
## are authored in model space and converted by the pivot offset.
func _build_anchors(model: Node3D) -> void:
	_anchors.clear()
	var parent := model.get_node_or_null("UpperPivot") as Node3D
	if parent == null:
		parent = model
	var offset := parent.position if parent != model else Vector3.ZERO
	var defs := {
		# Left hip, scabbard mouth at belt height.
		"CarryHipL": Vector3(-0.38, 1.08, 0.02),
		# Centre back between the shoulder blades.
		"CarryBack": Vector3(0.0, 1.42, 0.30),
		# Right belt loop (dwarf axe alternative / generic).
		"CarryBeltR": Vector3(0.36, 1.02, 0.02),
	}
	for anchor_name in defs:
		var existing := parent.get_node_or_null(anchor_name) as Node3D
		if existing != null:
			existing.queue_free()
		var anchor := Node3D.new()
		anchor.name = anchor_name
		anchor.position = (defs[anchor_name] as Vector3) - offset
		parent.add_child(anchor)
		_anchors[anchor_name] = anchor
	_build_scabbard(_anchors["CarryHipL"])
	_build_belt_loop(_anchors["CarryBeltR"])


## Leather scabbard with brass throat + tip, angled back from the
## left hip. Always present for the knight (empty when drawn);
## hidden for other classes in _publish_state.
func _build_scabbard(hip: Node3D) -> void:
	var scabbard := Node3D.new()
	scabbard.name = "Scabbard"
	scabbard.rotation = Vector3(deg_to_rad(-14.0), 0.0, 0.0)
	hip.add_child(scabbard)
	var leather := PixelMaterials.flat(Color(0.32, 0.19, 0.10))
	var brass := PixelMaterials.named("gold")
	_mesh(scabbard, "ScabbardBody", Vector3(0, -0.49, 0),
		_cylinder(0.055, 0.085, 0.98), leather, Vector3(1.25, 1, 0.55))
	_mesh(scabbard, "ScabbardThroat", Vector3(0, -0.02, 0),
		_cylinder(0.075, 0.085, 0.09), brass, Vector3(1.3, 1, 0.6))
	_mesh(scabbard, "ScabbardTip", Vector3(0, -1.0, 0),
		_cylinder(0.012, 0.055, 0.12), brass, Vector3(1.2, 1, 0.55))
	_mesh(scabbard, "ScabbardStrap", Vector3(0.05, 0.06, 0),
		_cylinder(0.02, 0.02, 0.22), leather)
	# Second strap angled to the belt.
	var strap := _mesh(scabbard, "ScabbardStrap2", Vector3(-0.06, 0.04, 0),
		_cylinder(0.018, 0.018, 0.2), leather)
	strap.rotation.z = deg_to_rad(28.0)


func _build_belt_loop(belt: Node3D) -> void:
	var loop_mesh := TorusMesh.new()
	loop_mesh.inner_radius = 0.055
	loop_mesh.outer_radius = 0.085
	loop_mesh.rings = 12
	loop_mesh.ring_segments = 6
	_mesh(belt, "BeltLoop", Vector3(0, -0.05, 0), loop_mesh,
		PixelMaterials.flat(Color(0.3, 0.3, 0.34)))


static func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 10
	return mesh


static func _mesh(parent: Node, mesh_name: String, pos: Vector3,
		mesh: Mesh, material: Material,
		mesh_scale: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = mesh_name
	instance.position = pos
	instance.scale = mesh_scale
	instance.mesh = mesh
	instance.set_surface_override_material(0, material)
	parent.add_child(instance)
	return instance


# ------------------------------------------------------------------
# Carry / draw mechanics
# ------------------------------------------------------------------

func _find_weapon(model: Node3D, class_id: String) -> Node3D:
	var weapon_name: String = WEAPON_NODE[class_id]
	# Prefer the weapon under an arm (elf also has a hip dagger
	# named "Sword"; the bow is what we carry).
	for arm_name in ["ArmR", "ArmL"]:
		var arm := model.find_child(arm_name, true, false)
		if arm != null:
			var found := arm.find_child(weapon_name, true, false) as Node3D
			if found != null:
				return found
	for anchor_name in _anchors:
		var anchor := anchor_named(anchor_name)
		if anchor != null:
			var found := anchor.find_child(weapon_name, true, false) as Node3D
			if found != null:
				return found
	return model.find_child(weapon_name, true, false) as Node3D


func _begin_carry() -> void:
	# Preserve entries for nodes already carried (auto-sheathe
	# followed by a manual toggle must not lose the home parent
	# or the per-frame carry re-assert).
	var previous: Dictionary = {}
	for entry in _carried:
		previous[entry["node"]] = entry
	_carried.clear()
	_previous_carried = previous
	var class_id := current_class_id()
	var carry: Dictionary = CARRY[class_id]
	var weapon := _find_weapon(_model, class_id)
	if weapon != null:
		_carry_node(weapon, String(carry["anchor"]),
			Transform3D(Basis.from_euler(carry["rot"]), carry["pos"]))
	if class_id == "knight":
		var shield := _model.find_child("Shield", true, false) as Node3D
		if shield != null:
			_carry_node(shield, "CarryBack",
				Transform3D(Basis.from_euler(SHIELD_CARRY_ROT),
					SHIELD_CARRY_POS))


func _carry_node(node: Node3D, anchor_name: String,
		carry_transform: Transform3D) -> void:
	var anchor := anchor_named(anchor_name)
	if anchor == null:
		return
	if node.get_parent() == anchor:
		var existing: Variant = _previous_carried.get(node)
		if existing != null:
			existing["carry_transform"] = carry_transform
			existing["to_transform"] = carry_transform
			_carried.append(existing)
		return
	var from_global: Transform3D = node.global_transform
	var entry := {
		"node": node,
		"home_parent": node.get_parent(),
		"home_transform": node.transform,
		"anchor": anchor,
		"carry_transform": carry_transform,
		"from_transform": anchor.global_transform.affine_inverse()
			* from_global,
		"to_transform": carry_transform,
	}
	node.get_parent().remove_child(node)
	anchor.add_child(node)
	node.transform = entry["from_transform"]
	_carried.append(entry)


func _begin_draw() -> void:
	for entry in _carried:
		var node: Variant = entry["node"]
		if not is_instance_valid(node):
			continue
		var home: Node = entry["home_parent"]
		if home == null or not is_instance_valid(home):
			continue
		var from_global: Transform3D = node.global_transform
		node.get_parent().remove_child(node)
		home.add_child(node)
		entry["from_transform"] = (home as Node3D).global_transform \
			.affine_inverse() * from_global
		entry["to_transform"] = entry["home_transform"]


func _finish_transition() -> void:
	for entry in _carried:
		var node: Variant = entry["node"]
		if is_instance_valid(node):
			node.transform = entry["to_transform"]
	_transition = -1.0
	if not is_sheathed:
		_carried.clear()
	_apply_fpp_visibility(1.0)


## FPP view-model: hidden while sheathed; on draw the weapon
## child slides from low-right into its rest pose (Combat owns
## the pivot transform, so we animate the child instead).
func _apply_fpp_visibility(blend: float) -> void:
	if _combat == null or not is_instance_valid(_combat):
		return
	var tpp: bool = _player != null and _player.has_method("is_tpp") \
		and _player.is_tpp()
	for pivot_name in ["SwordPivot", "ShieldPivot"]:
		var pivot := _combat.get_node_or_null(pivot_name) as Node3D
		if pivot == null:
			continue
		if is_sheathed:
			pivot.visible = false
		else:
			pivot.visible = not tpp
			# Drawn sword/hand live under RightHand inside the
			# pivot (v0.3.4); shield/hand stay direct children.
			var slide_nodes: Array = []
			for child in pivot.get_children():
				if child is Node3D and child.name in ["Sword", "Shield", "Hand"]:
					slide_nodes.append(child)
				elif child.name == "RightHand":
					for sub in child.get_children():
						if sub is Node3D and sub.name in ["Sword", "Hand"]:
							slide_nodes.append(sub)
			for child in slide_nodes:
				var node := child as Node3D
				if not _fpp_rest.has(node):
					_fpp_rest[node] = node.transform
				var rest: Transform3D = _fpp_rest[node]
				var tucked := Transform3D(
					Basis.from_euler(Vector3(deg_to_rad(38.0), 0, deg_to_rad(-24.0)))
						* rest.basis,
					rest.origin + Vector3(0.22, -0.38, 0.12))
				node.transform = tucked.interpolate_with(rest, blend)


# ------------------------------------------------------------------
# Per-frame: transition arc, arm pose, free swing, guards, poll
# ------------------------------------------------------------------

func _process(delta: float) -> void:
	_poll_timer -= delta
	if _poll_timer <= 0.0:
		_poll_timer = 0.25
		refresh()
		_update_touch_button()
	_auto_timer -= delta
	if _auto_timer <= 0.0:
		_auto_timer = 0.5
		auto_check()
		if not _guards_done:
			_guards_done = _sheathe_guards()
	if _player == null or not is_instance_valid(_player):
		return
	_apply_fpp_visibility(1.0 if _transition < 0.0 else
		_ease_in_out(_transition) if not _transition_to_sheathed
		else 1.0 - _ease_in_out(_transition))


func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _transition >= 0.0:
		_transition = minf(1.0, _transition + delta / TRANSITION_TIME)
		var t := _ease_in_out(_transition)
		for entry in _carried:
			var node: Variant = entry["node"]
			if not is_instance_valid(node):
				continue
			var from_t: Transform3D = entry["from_transform"]
			var to_t: Transform3D = entry["to_transform"]
			var pose := from_t.interpolate_with(to_t, t)
			# Lift through an arc so the blade clears the body.
			pose.origin += Vector3.UP * sin(t * PI) * 0.16
			node.transform = pose
		_apply_reach_pose(sin(t * PI))
		if _transition >= 1.0:
			_finish_transition()
	else:
		if is_sheathed:
			for entry in _carried:
				var node: Variant = entry["node"]
				if is_instance_valid(node):
					node.transform = entry["carry_transform"]
			_apply_free_swing()


## Reach-to-hip/back arm pose during the transition, blended
## after locomotion (additive rotation, rewritten next frame).
func _apply_reach_pose(weight: float) -> void:
	if weight <= 0.01 or _model == null or not is_instance_valid(_model):
		return
	var arm_r := _model.find_child("ArmR", true, false) as Node3D
	if arm_r != null:
		# Hand travels back-down toward hip (knight/dwarf) or up
		# over the shoulder (mage/elf back carry).
		var reach := -0.85 if current_class_id() in ["knight", "dwarf"] else 2.35
		arm_r.rotation.x = lerpf(arm_r.rotation.x, reach, weight * 0.85)
		arm_r.rotation.z = lerpf(arm_r.rotation.z, deg_to_rad(16.0), weight * 0.5)
	var fore_r := _model.find_child("ForearmPivot", true, false) as Node3D
	if fore_r != null and arm_r != null and arm_r.is_ancestor_of(fore_r):
		fore_r.rotation.x = lerpf(fore_r.rotation.x, -0.7, weight * 0.6)


## Natural free arm swing while sheathed: locomotion damps the
## weapon/shield arms (factors 0.22/0.32); add the missing swing
## from the gait phase. Additive post-pass, no accumulation.
func _apply_free_swing() -> void:
	if _model == null or not is_instance_valid(_model):
		return
	var loco: Variant = _player.get("_loco")
	if loco == null:
		return
	var weight: float = float(loco.get("weight"))
	if weight < 0.05:
		return
	var phase: float = float(loco.get("phase"))
	var swing := sin(TAU * phase) * 0.30 * weight
	var arm_l := _model.find_child("ArmL", true, false) as Node3D
	var arm_r := _model.find_child("ArmR", true, false) as Node3D
	if arm_l != null:
		arm_l.rotation.x += swing
	if arm_r != null:
		arm_r.rotation.x -= swing


func _danger_nearby() -> bool:
	if GameState.boss_active:
		return true
	var party := get_tree().get_first_node_in_group("party_manager")
	if party != null and float(party.get("combat_alert_timer")) > 0.0:
		return true
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy is Node3D and bool(enemy.get("provoked")) \
				and float(enemy.get("hp")) > 0.0 \
				and _player.global_position.distance_to(
					(enemy as Node3D).global_position) < 18.0:
			return true
	return false


func _publish_state() -> void:
	arm_swing_weight_l = 1.0 if is_sheathed else 0.35
	arm_swing_weight_r = 1.0 if is_sheathed else 0.30
	if _player != null and is_instance_valid(_player):
		_player.set_meta("weapon_sheathed", is_sheathed)
		_player.set_meta("arm_swing_weight_l", arm_swing_weight_l)
		_player.set_meta("arm_swing_weight_r", arm_swing_weight_r)
		_player.set_meta("sheathe_arm_pose", {
			"arm_r_weight": 1.0 if _transition >= 0.0 else 0.0,
			"free_swing": is_sheathed,
		})
	# Scabbard only makes sense for the knight.
	var hip := anchor_named("CarryHipL")
	if hip != null:
		var scabbard := hip.get_node_or_null("Scabbard") as Node3D
		if scabbard != null:
			scabbard.visible = current_class_id() == "knight"


## Village guards stand easy: spear slung diagonally on the back
## instead of held at attention. One pass over guard NPCs (all
## posted inside safe zones); patrol guards keep walking fine.
func _sheathe_guards() -> bool:
	var found := 0
	var stack: Array = [get_tree().current_scene]
	if stack[0] == null:
		stack = [get_parent()]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node == null:
			continue
		if "Guard" in node.name and node is CharacterBody3D \
				and not node.has_meta("guard_sheathed"):
			if _sling_guard_spear(node as Node3D):
				found += 1
		for child in node.get_children():
			stack.append(child)
	return found > 0


func _sling_guard_spear(guard: Node3D) -> bool:
	var visuals := guard.get_node_or_null("Visuals") as Node3D
	if visuals == null:
		return false
	var arm_r := visuals.find_child("ArmR", true, false)
	if arm_r == null or arm_r.get_node_or_null("SpearShaft") == null:
		return false
	var anchor := Node3D.new()
	anchor.name = "SpearCarry"
	anchor.position = Vector3(0.16, 1.5, 0.30)
	anchor.rotation = Vector3(deg_to_rad(-10.0), 0.0, deg_to_rad(32.0))
	visuals.add_child(anchor)
	# Part offsets relative to the shaft centre (arm-local values
	# from CharacterVisuals.build_knight spear option).
	var parts := {
		"SpearShaft": Vector3(0, 0, 0),
		"SpearTip": Vector3(0, 1.57, 0),
		"SpearPennant": Vector3(0.15, 1.27, 0),
	}
	for part_name in parts:
		var part := arm_r.get_node_or_null(part_name) as Node3D
		if part == null:
			continue
		arm_r.remove_child(part)
		anchor.add_child(part)
		part.position = parts[part_name]
		part.rotation = Vector3.ZERO
	guard.set_meta("guard_sheathed", true)
	return true


static func _ease_in_out(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


func _load_config() -> void:
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) == OK:
		auto_draw_on_attack = bool(config.get_value(
			"sheathe", "auto_draw_on_attack", true))
		auto_sheathe_enabled = bool(config.get_value(
			"sheathe", "auto_sheathe_enabled", true))
