class_name ClassManager
extends Node
## ClassManager — playable character classes (Knight / Mage / Elf /
## Dwarf), implemented as an external controller so player.gd and
## combat.gd need no edits:
##
## * Model: swaps the children of the player's existing KnightModel
##   node for the class model (same LegL/ArmR/... pivots), so TPP
##   walk/attack animation and FPP/TPP visibility keep working.
## * View-model: swaps the "Sword" child of Combat/SwordPivot for a
##   staff/bow/axe; hides the shield for non-knights.
## * Stats: walk/sprint speed, max HP (re-asserted after level-ups
##   and respawns, which recompute it in Combat), swing speed, and
##   melee damage via Combat.next_swing_multiplier (dwarf heavy
##   swings hit 1.4x, mage staff-bashes 0.75x, ...).
## * Attacks: Mage/Elf intercept the attack action (click / ATK
##   button) and fire projectiles instead of swinging; when out of
##   mana/arrows the event falls through to a melee bash.
## * Ability: G key / POW touch button / X key triggers the class
##   ability (Shield Charge, Healing Glow, Swift Dash, Ground
##   Slam) when ready; otherwise the event falls through to the
##   normal selected power. Number keys 1-6 always use powers.
##
## The chosen class id lives in ProgressManager.character_class so
## it rides the existing save/export path; this node is created by
## main.gd (not an autoload) and re-applies on equipment changes
## (shop purchases, Continue/load) plus a slow watchdog that
## notices player-side model rebuilds.

signal class_changed(class_id: String)
signal mana_changed(current: float, maximum: float)
signal ability_used(class_id: String)

const CLASS_ORDER: Array[String] = ["knight", "mage", "elf", "dwarf"]

const CLASSES: Dictionary = {
	"knight": {
		"name": "Knight", "icon": "",
		"epithet": "Balanced blade of the Chill Kingdom",
		"desc": "Plate armour, sword and shield. No weaknesses, "
			+ "no tricks — just honest steel and a brave heart.",
		"bars": {"hp": 7, "dmg": 7, "agi": 5, "mana": 3},
		"hp_mult": 1.0, "speed_mult": 1.0, "damage_mult": 1.0,
		"swing_mult": 1.0, "max_mana": 30.0, "mana_regen": 3.0,
		"weapon": "Sword & Shield",
		"attack_name": "Sword combo",
		"ability_name": "Divine Golden Slash", "ability_icon": "",
		"ability_desc": "Charge forward, stunning enemies in your path.",
		"ability_cooldown": 25.0, "ability_mana": 15.0,
		"accent": Color(0.85, 0.3, 0.3),
		"starting_items": {},
	},
	"mage": {
		"name": "Mage", "icon": "",
		"epithet": "Fire-slinging wizard of the old tower",
		"desc": "Frail body, mighty magic. Hurl fireballs from your "
			+ "staff and mend your wounds with Healing Glow.",
		"bars": {"hp": 4, "dmg": 9, "agi": 5, "mana": 10},
		"hp_mult": 0.75, "speed_mult": 0.95, "damage_mult": 0.75,
		"swing_mult": 0.9, "max_mana": 100.0, "mana_regen": 6.0,
		"weapon": "Wizard Staff",
		"attack_name": "Fireball (8 mana)",
		"ability_name": "Arcane Explosion", "ability_icon": "",
		"ability_desc": "Restore 45 HP. Costs 30 mana.",
		"ability_cooldown": 25.0, "ability_mana": 40.0,
		"accent": Color(0.62, 0.45, 1.0),
		"starting_items": {"scroll_heal": 1, "mana_potion": 2},
	},
	"elf": {
		"name": "Elf", "icon": "",
		"epithet": "Swift archer of the whispering woods",
		"desc": "Fast feet, faster arrows. Kite your enemies, "
			+ "dash away, and never let them touch you.",
		"bars": {"hp": 5, "dmg": 7, "agi": 10, "mana": 5},
		"hp_mult": 0.85, "speed_mult": 1.22, "damage_mult": 0.9,
		"swing_mult": 0.85, "max_mana": 50.0, "mana_regen": 4.0,
		"weapon": "Longbow",
		"attack_name": "Arrow shot (uses arrows)",
		"ability_name": "Arrow Rain", "ability_icon": "",
		"ability_desc": "Dash forward in a blur. Costs 10 mana.",
		"ability_cooldown": 25.0, "ability_mana": 25.0,
		"accent": Color(0.4, 0.85, 0.45),
		"starting_items": {"arrows": 30},
	},
	"dwarf": {
		"name": "Dwarf", "icon": "",
		"epithet": "Mountain-born tank of Stonepeak",
		"desc": "Short, stocky and nearly unkillable. Slow feet, "
			+ "but every axe swing lands like a falling tree.",
		"bars": {"hp": 10, "dmg": 9, "agi": 3, "mana": 2},
		"hp_mult": 1.6, "speed_mult": 0.85, "damage_mult": 1.4,
		"swing_mult": 1.35, "max_mana": 20.0, "mana_regen": 2.0,
		"weapon": "Battle Axe",
		"attack_name": "Heavy axe swings (+40% dmg)",
		"ability_name": "Earthshaker", "ability_icon": "",
		"ability_desc": "Slam the earth: damage + stun all around you.",
		"ability_cooldown": 25.0, "ability_mana": 10.0,
		"accent": Color(0.95, 0.6, 0.25),
		"starting_items": {"health_potion": 1},
	},
}

const FIREBALL_MANA: float = 8.0
const FIREBALL_COOLDOWN: float = 0.55
const ARROW_COOLDOWN: float = 0.45

var current_class: String = "knight"
var mana: float = 30.0

var _player: Node3D
var _combat: Node
var _base_walk: float = 4.2
var _base_sprint: float = 7.0
var _base_swing: float = 0.38
var _ability_ready_at: float = 0.0
var _bow_draw_started: float = 0.0
var aiming: bool = false ## hold-to-aim (Mage/Elf, v0.4.4)
var _aim_ring: MeshInstance3D
var _crosshair: Label
var _arrow_rain: Array = [] # {at, pos}
var _ranged_ready_at: float = 0.0
var _watchdog: float = 0.0
var _mana_potions_seen: int = -1
var _applied_model_class: String = ""
var _applied_weapon_class: String = ""
var _ui_layer: CanvasLayer
var _mana_bar: ProgressBar
var _status_label: Label
var _ui_timer: float = 0.0


static func is_valid_class(class_id: String) -> bool:
	return CLASSES.has(class_id)


static func class_def(class_id: String) -> Dictionary:
	return CLASSES.get(class_id, CLASSES["knight"])


static func display_name(class_id: String) -> String:
	return String(class_def(class_id)["name"])


func def() -> Dictionary:
	return class_def(current_class)


func max_mana() -> float:
	return float(def()["max_mana"])


func _ready() -> void:
	add_to_group("class_manager")
	# ALWAYS so the mana-potion baseline stays correct across the
	# shop pause; gameplay updates guard on paused themselves.
	process_mode = Node.PROCESS_MODE_ALWAYS
	current_class = ProgressManager.character_class \
		if is_valid_class(ProgressManager.character_class) else "knight"
	mana = max_mana()
	ProgressManager.equipment_changed.connect(refresh_from_progress)
	ProgressManager.level_changed.connect(
		func(_l: int, _x: int, _n: int) -> void: _apply_stats())
	_build_ui()
	# Player may not be ready the same frame main creates us.
	call_deferred("refresh_from_progress")


func _find_player() -> bool:
	if _player != null and is_instance_valid(_player):
		return true
	_player = get_tree().get_first_node_in_group("player") as Node3D
	if _player == null:
		return false
	_combat = _player.get_node_or_null("XROrigin3D/XRCamera3D/Combat")
	_base_walk = float(_player.get("walk_speed"))
	_base_sprint = float(_player.get("sprint_speed"))
	if _combat != null:
		_base_swing = float(_combat.get("swing_duration"))
	return true


# ------------------------------------------------------------------
# Applying a class
# ------------------------------------------------------------------

## Set + apply a class. fresh=true grants starting gear and refills
## HP/mana (new game); false just re-applies model/stats (load,
## shop purchase, watchdog).
func apply_class(class_id: String, fresh: bool = false) -> void:
	if not is_valid_class(class_id):
		class_id = "knight"
	var changed := class_id != current_class
	current_class = class_id
	ProgressManager.character_class = class_id
	if fresh:
		mana = max_mana()
		_ability_ready_at = 0.0
		_ranged_ready_at = 0.0
		for item_id in def()["starting_items"]:
			ProgressManager.add_item(item_id,
				int(def()["starting_items"][item_id]))
		if class_id == "dwarf":
			# Reinforced starting gear: +6% defense via shield tier.
			ProgressManager.shield_tier = maxi(
				ProgressManager.shield_tier, 1)
	else:
		mana = clampf(mana, 0.0, max_mana())
	_apply_stats()
	_apply_model()
	_apply_viewmodel()
	if fresh and _combat != null:
		_combat.set("hp", _combat.get("max_hp"))
		_combat.hp_changed.emit(_combat.hp, _combat.max_hp)
	mana_changed.emit(mana, max_mana())
	if changed or fresh:
		class_changed.emit(current_class)
	_refresh_ui()


## Re-apply whatever ProgressManager says (Continue / load / shop).
func refresh_from_progress() -> void:
	apply_class(ProgressManager.character_class, false)


func _apply_stats() -> void:
	if not _find_player():
		return
	var d := def()
	_player.set("walk_speed", _base_walk * float(d["speed_mult"]))
	_player.set("sprint_speed", _base_sprint
		* (1.0 + (float(d["speed_mult"]) - 1.0) * 0.8))
	if _combat != null:
		var expected_max := roundf((140.0
			+ float(ProgressManager.level - 1) * 14.0)
			* float(d["hp_mult"]))
		if absf(float(_combat.get("max_hp")) - expected_max) > 0.01:
			_combat.set("max_hp", expected_max)
			_combat.set("hp", clampf(float(_combat.get("hp")),
				0.0, expected_max))
			_combat.hp_changed.emit(_combat.hp, _combat.max_hp)
		_combat.set("swing_duration",
			_base_swing * float(d["swing_mult"]))
		if not _combat.is_swinging():
			_combat.set("next_swing_multiplier",
				float(d["damage_mult"]))


func _model_key() -> String:
	return "%s:%d:%d" % [current_class, ProgressManager.weapon_tier,
		ProgressManager.armor_tier]


func _apply_model() -> void:
	if not _find_player():
		return
	var model := _player.get_node_or_null("KnightModel") as Node3D
	if model == null:
		return
	if String(model.get_meta("class_model_key", "")) == _model_key():
		return
	# v0.4.4: every class (knight included) gets the GLB hero.
	for child in model.get_children():
		model.remove_child(child)
		child.queue_free()
	# Build into a holder, then move the rig children into the
	# player's model node so its animation/visibility code (which
	# holds a reference to KnightModel) keeps working unchanged.
	var holder := Node3D.new()
	var built := ClassVisuals.build_class_model(current_class, holder, {
		"weapon_tier": ProgressManager.weapon_tier,
		"armor_tier": ProgressManager.armor_tier,
	})
	for child in built.get_children():
		built.remove_child(child)
		model.add_child(child)
	holder.queue_free()
	model.position.y = 0.0
	model.set_meta("class_model_key", _model_key())
	_applied_model_class = current_class
	# The player's Locomotion animator cached the old model's limb
	# nodes; re-attach it to the new rig (adds UpperPivot, ankle
	# and head pivots, footstep signals).
	if _player.has_method("_setup_locomotion"):
		_player.call("_setup_locomotion")


func _apply_viewmodel() -> void:
	if not _find_player() or _combat == null:
		return
	var sword_pivot := _combat.get_node_or_null("SwordPivot") as Node3D
	if sword_pivot != null and current_class == "knight" \
			and _applied_weapon_class in ["", "knight"]:
		# Player/art-builder sword is already correct for a knight.
		sword_pivot.set_meta("class_weapon_key", _model_key())
		_applied_weapon_class = "knight"
	elif sword_pivot != null and String(
			sword_pivot.get_meta("class_weapon_key", "")) != _model_key():
		for child_name in ["Sword", "ClassWeapon"]:
			var old := sword_pivot.get_node_or_null(child_name)
			if old != null:
				sword_pivot.remove_child(old)
				old.queue_free()
		ClassVisuals.build_viewmodel(current_class, sword_pivot,
			ProgressManager.weapon_tier)
		var hand := sword_pivot.get_node_or_null("Hand")
		if hand != null:
			sword_pivot.move_child(hand,
				sword_pivot.get_child_count() - 1)
		sword_pivot.set_meta("class_weapon_key", _model_key())
		_applied_weapon_class = current_class
	var shield_pivot := _combat.get_node_or_null("ShieldPivot") as Node3D
	if shield_pivot != null:
		var show_shield := current_class == "knight"
		for child in shield_pivot.get_children():
			if child is Node3D:
				(child as Node3D).visible = show_shield


# ------------------------------------------------------------------
# Combat: ranged attacks + class ability
# ------------------------------------------------------------------

func _gameplay_active() -> bool:
	return GameState.session_started and not GameState.controls_locked \
		and not GameState.dialogue_active and not get_tree().paused


func _input(event: InputEvent) -> void:
	if TouchControls.is_emulated_mouse_event(event):
		return
	if not _gameplay_active():
		return
	if current_class in ["mage", "elf"] and event.is_action_pressed("attack"):
		# Hold-to-aim: press enters aim (crosshair + ground ring),
		# drag look thumb to aim, release fires. NEVER a melee swing.
		get_viewport().set_input_as_handled()
		aiming = true
		if _find_player():
			_player.set_meta("aiming", true)
		_bow_draw_started = Time.get_ticks_msec() / 1000.0
		_update_aim_visuals()
	elif current_class in ["mage", "elf"] and event.is_action_released("attack"):
		get_viewport().set_input_as_handled()
		var draw := clampf(Time.get_ticks_msec() / 1000.0
			- _bow_draw_started, 0.0, 1.0) if _bow_draw_started > 0.0 else 0.3
		_bow_draw_started = 0.0
		aiming = false
		if _find_player():
			_player.set_meta("aiming", false)
		_update_aim_visuals()
		try_ranged_attack(0.45 + draw)
	elif event.is_action_pressed("use_power"):
		if try_class_ability():
			get_viewport().set_input_as_handled()
	elif event is InputEventKey and event.pressed and not event.echo \
			and (event as InputEventKey).physical_keycode == KEY_X:
		if try_class_ability():
			get_viewport().set_input_as_handled()


func ranged_cooldown_left() -> float:
	return maxf(0.0, _ranged_ready_at
		- Time.get_ticks_msec() / 1000.0)


func ability_cooldown_left() -> float:
	return maxf(0.0, _ability_ready_at
		- Time.get_ticks_msec() / 1000.0)


func reset_cooldowns() -> void:
	_ability_ready_at = 0.0
	_ranged_ready_at = 0.0


func _aim() -> Array:
	# [origin, direction] from the camera, so FPP and TPP both aim
	# where the player is looking.
	var camera := _player.get_node_or_null(
		"XROrigin3D/XRCamera3D") as Camera3D
	if camera == null:
		var forward := -_player.global_transform.basis.z
		return [_player.global_position + Vector3(0, 1.5, 0)
			+ forward, forward]
	var basis := camera.global_transform.basis
	var forward := -basis.z
	var origin := camera.global_position + forward * 1.0 \
		+ basis.x * 0.3 - basis.y * 0.12
	# Crosshair aim assist: bend toward the best enemy within a
	# 8-degree cone / 45 m of the crosshair line.
	var best_dir := forward
	var best_dot := cos(deg_to_rad(8.0))
	for group_name in ["enemies", "boss"]:
		for node in get_tree().get_nodes_in_group(group_name):
			var body := node as Node3D
			if body == null or float(body.get("hp")) <= 0.0:
				continue
			var to_target := body.global_position + Vector3(0, 1.1, 0) - origin
			if to_target.length() > 45.0 or to_target.length() < 1.0:
				continue
			var dot := forward.dot(to_target.normalized())
			if dot > best_dot:
				best_dot = dot
				best_dir = to_target.normalized()
	return [origin, best_dir]


## Hold-to-aim visuals: screen crosshair + ground target ring
## along the camera ray (identical FPP/TPP/VR via _aim()).
func aim_target_point() -> Vector3:
	var aim := _aim()
	var origin: Vector3 = aim[0]
	var dir: Vector3 = aim[1]
	var point := origin + dir * 18.0
	if _find_player():
		# Keep the ring on the player's ground plane.
		point.y = _player.global_position.y + 0.15
	return point


func _update_aim_visuals() -> void:
	if _crosshair != null:
		_crosshair.visible = aiming
	if aiming and _aim_ring == null and _find_player():
		_aim_ring = MeshInstance3D.new()
		_aim_ring.name = "AimRing"
		var torus := TorusMesh.new()
		torus.inner_radius = 0.85
		torus.outer_radius = 1.0
		torus.rings = 32
		torus.ring_segments = 8
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.55, 1.0, 0.65, 0.9)
		mat.emission_enabled = true
		mat.emission = Color(0.4, 1.0, 0.55)
		mat.emission_energy_multiplier = 2.5
		torus.material = mat
		_aim_ring.mesh = torus
		_aim_ring.cast_shadow = \
			GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_world().add_child(_aim_ring)
	if _aim_ring != null:
		_aim_ring.visible = aiming
		if aiming:
			_aim_ring.global_position = aim_target_point()


## Fire the class projectile. Returns it, or null when the attack
## cannot fire (cooldown / mana / arrows) so melee can fall through.
func try_ranged_attack(draw_power: float = 1.0) -> ClassProjectile:
	if current_class not in ["mage", "elf"] or not _find_player():
		return null
	if _combat != null and bool(_combat.get("is_dead")):
		return null
	if ranged_cooldown_left() > 0.0:
		return null
	var aim := _aim()
	var projectile: ClassProjectile
	if current_class == "mage":
		# Basic magic bolt is free; only POW/skills drain mana.
		_ranged_ready_at = Time.get_ticks_msec() / 1000.0 + 0.38
		projectile = ClassProjectile.launch(_world(), "bolt",
			aim[0], aim[1], 36.0,
			ProgressManager.weapon_damage() * 1.15 + 6.0)
		AudioManager.play_sfx("fireball_cast", -7.0)
	elif false:
		if mana < FIREBALL_MANA:
			ProgressManager.toast_requested.emit(
				"Not enough mana for Fireball!")
			AudioManager.play_sfx("shop_error", -8.0)
			return null
		mana -= FIREBALL_MANA
		_ranged_ready_at = Time.get_ticks_msec() / 1000.0 \
			+ FIREBALL_COOLDOWN
		projectile = ClassProjectile.launch(_world(), "fireball",
			aim[0], aim[1], 24.0,
			ProgressManager.weapon_damage() * 1.5 + 8.0)
		AudioManager.play_sfx("fireball_cast", -5.0)
	else:
		if ProgressManager.item_count("arrows") <= 0:
			ProgressManager.toast_requested.emit(
				"No arrows! Buy more at a shop.")
			AudioManager.play_sfx("shop_error", -8.0)
			return null
		ProgressManager.add_item("arrows", -1)
		_ranged_ready_at = Time.get_ticks_msec() / 1000.0 \
			+ ARROW_COOLDOWN
		projectile = ClassProjectile.launch(_world(), "arrow",
			aim[0], aim[1], 26.0 + 22.0 * draw_power,
			(ProgressManager.weapon_damage() * 1.25 + 4.0)
			* (0.7 + 0.8 * draw_power))
		AudioManager.play_sfx("bow_shoot", -6.0)
	mana_changed.emit(mana, max_mana())
	_play_rigged("shoot")
	_refresh_ui()
	return projectile


func _world() -> Node:
	var scene := get_tree().current_scene
	return scene if scene != null else get_parent()


func _facing() -> Vector3:
	var aim := _aim()
	var forward: Vector3 = aim[1]
	forward.y = 0.0
	return forward.normalized() if forward.length() > 0.01 \
		else -_player.global_transform.basis.z


## Trigger the class ability. False when on cooldown / low mana so
## the POW button can fall through to the selected power.
func try_class_ability() -> bool:
	if not _find_player():
		return false
	if _combat != null and bool(_combat.get("is_dead")):
		return false
	if ability_cooldown_left() > 0.0:
		return false
	var mana_cost := float(def()["ability_mana"])
	if mana < mana_cost:
		ProgressManager.toast_requested.emit(
			"Not enough mana for %s!" % def()["ability_name"])
		AudioManager.play_sfx("shop_error", -8.0)
		return false
	mana -= mana_cost
	_ability_ready_at = Time.get_ticks_msec() / 1000.0 \
		+ float(def()["ability_cooldown"])
	var pos := _player.global_position
	# --- ULTIMATES (POW): hit-stop + shake + SFX + AoE.
	CombatVFX.hit_stop(self, 0.09)
	if _player.has_method("add_camera_shake"):
		_player.add_camera_shake(0.09, 0.45)
	var aim := _aim()
	var target_point: Vector3 = pos + _facing() * 9.0
	# v0.4.4: drop-in UltimateSkillsVFX (hit-stop + light flash
	# + AoE damage/knockback inside), SFX per class here.
	match current_class:
		"knight":
			AudioManager.play_sfx("power_slash", -2.0)
			UltimateSkillsVFX.knight_divine_golden_slash(
				self, pos, _facing(), 999.0)
		"mage":
			AudioManager.play_sfx("fireball_cast", -2.0)
			UltimateSkillsVFX.mage_arcane_explosion(
				self, target_point, 240.0, 7.5)
		"elf":
			AudioManager.play_sfx("bow_shoot", -3.0)
			UltimateSkillsVFX.archer_arrow_rain(
				self, target_point, 55.0, 28)
		"dwarf":
			AudioManager.play_sfx("dwarf_slam", -2.0)
			UltimateSkillsVFX.dwarf_earthshaker(
				self, pos, 210.0, 7.0)
	mana_changed.emit(mana, max_mana())
	_play_rigged("pow")
	ability_used.emit(current_class)
	_refresh_ui()
	return true


func _dash_impulse(speed: float) -> void:
	var forward := _facing()
	var velocity: Vector3 = _player.get("velocity")
	velocity.x = forward.x * speed
	velocity.z = forward.z * speed
	_player.set("velocity", velocity)


func _enemies_within(radius: float) -> Array:
	var found: Array = []
	for group_name in ["enemies", "boss"]:
		for node in get_tree().get_nodes_in_group(group_name):
			var body := node as Node3D
			if body != null and body.has_method("take_damage") \
					and float(body.get("hp")) > 0.0 \
					and body.global_position.distance_to(
						_player.global_position) <= radius:
				found.append(body)
	return found


# ------------------------------------------------------------------
# Per-frame upkeep
# ------------------------------------------------------------------

func _process(delta: float) -> void:
	if aiming:
		_update_aim_visuals()
		if _player != null and is_instance_valid(_player):
			_player.set("walk_speed", _base_walk \
				* float(def()["speed_mult"]) * 0.45)
	if not _arrow_rain.is_empty():
		var now := Time.get_ticks_msec() / 1000.0
		for i in range(_arrow_rain.size() - 1, -1, -1):
			if now >= float(_arrow_rain[i]["at"]):
				var p: Vector3 = _arrow_rain[i]["pos"]
				ClassProjectile.launch(_world(), "arrow",
					p + Vector3(0, 24, 0), Vector3(0.08, -1, 0.03),
					38.0, 55.0)
				_arrow_rain.remove_at(i)
	# Mana potions also restore class mana (player.use_item already
	# clears power cooldowns). Track count so shop sales while
	# paused don't count as drinking.
	var potions := ProgressManager.item_count("mana_potion")
	if _mana_potions_seen >= 0 and potions < _mana_potions_seen \
			and not get_tree().paused:
		mana = clampf(mana + 50.0, 0.0, max_mana())
		mana_changed.emit(mana, max_mana())
	_mana_potions_seen = potions
	if get_tree().paused:
		return
	if mana < max_mana():
		mana = clampf(mana + float(def()["mana_regen"]) * delta,
			0.0, max_mana())
	# Keep melee multiplier armed between swings (Combat resets it
	# to 1.0 at swing end; Power Slash overwrites it deliberately).
	if _combat != null and not _combat.is_swinging():
		_combat.set("next_swing_multiplier",
			float(def()["damage_mult"]))
	_watchdog -= delta
	if _watchdog <= 0.0:
		_watchdog = 0.3
		# Notices player-side rebuilds (equipment change, respawn
		# stat recompute) and re-asserts class model/stats.
		_apply_stats()
		_apply_model()
		_apply_viewmodel()
	_ui_timer -= delta
	if _ui_timer <= 0.0:
		_ui_timer = 0.12
		_refresh_ui()


# ------------------------------------------------------------------
# Small HUD: mana bar + ability/arrows status under the HP bars
# ------------------------------------------------------------------

func _build_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "ClassHud"
	_ui_layer.layer = 12
	add_child(_ui_layer)
	_mana_bar = ProgressBar.new()
	_mana_bar.min_value = 0.0
	_mana_bar.max_value = 100.0
	_mana_bar.value = 100.0
	_mana_bar.show_percentage = false
	_mana_bar.custom_minimum_size = Vector2(240, 14)
	# Bottom-centre stack above the HUD status line; the left
	# column (bars/mode/name/gold/level/tracker) is full.
	_mana_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_mana_bar.position = Vector2(-120, -124)
	_mana_bar.size = Vector2(240, 14)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.35, 0.55, 1.0)
	fill.set_corner_radius_all(4)
	_mana_bar.add_theme_stylebox_override("fill", fill)
	_ui_layer.add_child(_mana_bar)
	_status_label = MenuStyle.make_label("", 16, Color(1, 1, 1, 0.92))
	_status_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_status_label.position = Vector2(-220, -152)
	_status_label.size = Vector2(440, 24)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ui_layer.add_child(_status_label)
	_crosshair = MenuStyle.make_label("+", 44,
		Color(0.65, 1.0, 0.75, 0.95))
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.position = Vector2(-22, -30)
	_crosshair.size = Vector2(44, 44)
	_crosshair.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crosshair.visible = false
	_ui_layer.add_child(_crosshair)
	_ui_layer.visible = false


func _refresh_ui() -> void:
	if _ui_layer == null:
		return
	var show := GameState.session_started \
		and not GameState.controls_locked \
		and not GameState.dialogue_active
	_ui_layer.visible = show
	if not show:
		return
	var uses_mana := current_class in ["mage", "elf"]
	_mana_bar.visible = uses_mana
	_mana_bar.max_value = max_mana()
	_mana_bar.value = mana
	var cooldown := ability_cooldown_left()
	var ability_text := "%s %s%s" % [def()["ability_icon"],
		def()["ability_name"],
		" · %.0fs" % ceilf(cooldown) if cooldown > 0.0 else " · ready"]
	var extra := ""
	if current_class == "elf":
		extra = "   🏹 Arrows: %d" % ProgressManager.item_count("arrows")
	elif current_class == "mage":
		extra = "   🔮 Mana: %d" % int(mana)
	_status_label.text = "%s %s   %s%s" % [def()["icon"],
		def()["name"], ability_text, extra]


## Drive the player's rigged GLB animator (v0.4.6).
func _play_rigged(kind: String) -> void:
	if not _find_player():
		return
	var animator := _player.find_child("RiggedAnimator", true, false)
	if animator != null and animator.has_method("play_action"):
		animator.play_action(kind)
