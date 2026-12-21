extends Node3D
## RestController — campfire sitting with a cinematic 360° orbit
## camera, bed sleeping (fade + advance to morning), tavern drink
## effects (warmth vignette, tasteful drunk sway), door fade
## teleports and the on-screen hint line.
##
## Deliberately external to player.gd: it drives the knight model
## pivots (LegL/LegR/ArmL/ArmR + optional Locomotion Shin/Forearm/
## Head pivots) and the shared camera from outside, so locomotion
## work never has to know about resting. While sitting the player's
## physics process is paused (velocity zeroed) and this controller
## owns pose + camera each frame after the player has processed.

signal sat_down(fire: Node3D)
signal stood_up
signal slept(bed_id: String, hours: float)
signal drank(item_id: String)

## Tavern catalogue: id -> display data + effects. TavernMenu reads
## this; buy_item() is the single spend/effect path (tests use it).
const CATALOG: Dictionary = {
	"ale": {"name": "Ember Ale", "icon": "🍺", "price": 6,
		"heal": 12.0, "drunk": 1.0, "desc": "Foamy and warm. +12 HP."},
	"mead": {"name": "Honey Mead", "icon": "🍯", "price": 10,
		"heal": 18.0, "drunk": 1.4, "tonic": 20.0,
		"desc": "Sweet courage. +18 HP, brief damage buff."},
	"milk": {"name": "Warm Milk", "icon": "🥛", "price": 4,
		"heal": 20.0, "drunk": 0.0, "desc": "No regrets. +20 HP."},
	"juice": {"name": "Berry Juice", "icon": "🧃", "price": 5,
		"heal": 14.0, "drunk": 0.0, "stamina": true,
		"desc": "Bright and cold. +14 HP, full stamina."},
	"stew": {"name": "Hearty Stew", "icon": "🍲", "price": 12,
		"heal": 35.0, "drunk": 0.0, "desc": "Barkeep's best. +35 HP."},
	"bread_plate": {"name": "Bread & Cheese", "icon": "🧀", "price": 7,
		"heal": 18.0, "drunk": 0.0, "desc": "Crusty and golden. +18 HP."},
}
const INN_RENT: int = 15
## Game-hours that pass per real second while sitting by a fire:
## a full night (22:00 -> 07:00) drifts by in about 90 seconds.
const SIT_TIME_RATE: float = 0.10

var is_sitting: bool = false
var orbit_yaw: float = 0.0
var orbit_pitch: float = 0.34
var orbit_distance: float = 4.6
var drunk_level: float = 0.0
var warmth: float = 0.0
var inn_room_paid: bool = false

var _player: Node3D
var _fire: Node3D
var _seat_pos: Vector3
var _seat_dir: Vector3 = Vector3(0, 0, 1) # fire -> seat
var _sit_yaw: float = 0.0
var _prev_camera_mode: int = 0
var _sit_blend: float = 0.0
var _sit_time: float = 0.0
var _drag_idle: float = 0.0
var _fading: bool = false
var _sleeping: bool = false
var _drink_timer: float = 0.0
var _drink_color: Color = Color(0.95, 0.65, 0.2)
var _mug: Node3D
var _time: float = 0.0

var _fade_rect: ColorRect
var _warmth_rect: ColorRect
var _hint_label: Label


func _ready() -> void:
	add_to_group("rest_controller")
	_build_overlay()


# ------------------------------------------------------------------
# Overlay: warmth vignette, fade-to-black, hint line
# ------------------------------------------------------------------

func _build_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.name = "RestOverlay"
	layer.layer = 25
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	_warmth_rect = ColorRect.new()
	_warmth_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_warmth_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform float alpha : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec2 uv = UV - vec2(0.5);
	float dist = length(uv * vec2(1.15, 1.45));
	float edge = smoothstep(0.25, 0.75, dist);
	COLOR = vec4(1.0, 0.55, 0.18, edge * alpha);
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	_warmth_rect.material = material
	layer.add_child(_warmth_rect)
	_fade_rect = ColorRect.new()
	_fade_rect.color = Color(0, 0, 0, 0)
	_fade_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_fade_rect)
	_hint_label = Label.new()
	_hint_label.add_theme_font_size_override("font_size", 26)
	_hint_label.add_theme_color_override("font_color",
		Color(1.0, 0.92, 0.75))
	_hint_label.add_theme_color_override("font_shadow_color",
		Color(0, 0, 0, 0.85))
	_hint_label.add_theme_constant_override("shadow_offset_x", 2)
	_hint_label.add_theme_constant_override("shadow_offset_y", 2)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint_label.position = Vector2(-520, -176)
	_hint_label.size = Vector2(1040, 44)
	_hint_label.visible = false
	layer.add_child(_hint_label)


func show_hint(text: String) -> void:
	_hint_label.text = text
	_hint_label.visible = text != ""


func _toast(text: String) -> void:
	var hud := get_tree().get_first_node_in_group("hud")
	if hud != null and hud.has_method("show_toast"):
		hud.show_toast(text)


# ------------------------------------------------------------------
# Campfire sitting + 360 orbit camera
# ------------------------------------------------------------------

func sit_at_campfire(fire: Node3D, player: Node3D) -> bool:
	if is_sitting or _fading or _sleeping or player == null:
		return false
	if player.get("mounted_horse") != null:
		_toast("Dismount before you sit by the fire.")
		return false
	_player = player
	_fire = fire
	var away := player.global_position - fire.global_position
	away.y = 0.0
	if away.length() < 0.4:
		away = Vector3(0, 0, 1)
	away = away.normalized()
	# Snap to the nearest log seat (builder places three logs at
	# these angles) so the knight always sits ON a log.
	var best_dir := away
	var best_dot := -2.0
	for i in 3:
		var angle := TAU * float(i) / 3.0 + 0.5
		var log_dir := Vector3(cos(angle), 0, sin(angle))
		if away.dot(log_dir) > best_dot:
			best_dot = away.dot(log_dir)
			best_dir = log_dir
	_seat_dir = best_dir
	_seat_pos = fire.global_position + _seat_dir * 1.95
	_seat_pos.y = fire.global_position.y
	# Face the fire (characters face -Z).
	_sit_yaw = atan2(_seat_dir.x, _seat_dir.z)
	is_sitting = true
	_sit_blend = 0.0
	_sit_time = 0.0
	_drag_idle = 0.0
	_prev_camera_mode = int(player.get("camera_mode"))
	player.global_position = _seat_pos
	player.rotation.y = _sit_yaw
	player.set("_model_yaw", _sit_yaw)
	player.set("velocity", Vector3.ZERO)
	player.set_physics_process(false)
	player.set_meta("seated", true)
	var shape := player.get_node_or_null("CollisionShape3D") \
		as CollisionShape3D
	if shape != null:
		shape.disabled = true
	var combat: Node = player.get_node_or_null(
		"XROrigin3D/XRCamera3D/Combat")
	if combat != null and combat.has_method("set_blocking"):
		combat.set_blocking(false)
	if combat != null and not combat.damaged.is_connected(_on_player_damaged):
		combat.damaged.connect(_on_player_damaged)
	# Cinematic third-person orbit (VR keeps its headset camera).
	if not bool(player.get("vr_active")) and player.has_method("set_camera_mode"):
		player.set_camera_mode(1)
	var model := player.get_node_or_null("KnightModel") as Node3D
	if model != null:
		model.visible = true
		model.rotation.y = 0.0
	orbit_yaw = atan2(_seat_dir.x, _seat_dir.z)
	orbit_pitch = 0.34
	orbit_distance = 4.6
	warmth = maxf(warmth, 0.85)
	show_hint("Resting by the fire — drag to look around · "
		+ "USE / JUMP / move to stand")
	sat_down.emit(fire)
	return true


func stand_up(restore_position: bool = true) -> void:
	if not is_sitting:
		return
	is_sitting = false
	show_hint("")
	var player := _player
	_fire = null
	if player == null or not is_instance_valid(player):
		return
	if restore_position:
		# Step back from the log so the capsule never spawns in it.
		player.global_position = _seat_pos + _seat_dir * 0.65 \
			+ Vector3(0, 0.15, 0)
	player.rotation.y = _sit_yaw
	player.set("_yaw_target", _sit_yaw)
	player.set("_model_yaw", _sit_yaw)
	player.set("velocity", Vector3.ZERO)
	var model := player.get_node_or_null("KnightModel") as Node3D
	if model != null:
		model.position.y = 0.0
		model.rotation.y = 0.0
	player.set_meta("seated", false)
	var shape := player.get_node_or_null("CollisionShape3D") \
		as CollisionShape3D
	if shape != null:
		shape.disabled = false
	player.set_physics_process(true)
	if not bool(player.get("vr_active")) \
			and player.has_method("set_camera_mode"):
		player.set_camera_mode(_prev_camera_mode)
		# set_camera_mode hands yaw between rigs; pin facing to the fire.
		player.rotation.y = _sit_yaw
		player.set("_yaw_target", _sit_yaw)
		player.set("_model_yaw", _sit_yaw)
	stood_up.emit()


func _on_player_damaged(_amount: float, _blocked: bool) -> void:
	if is_sitting:
		stand_up()
		_toast("Ambush! You leap up from the fire!")


func _input(event: InputEvent) -> void:
	if _sleeping or _fading:
		if event.is_action_pressed("interact") \
				or event.is_action_pressed("jump") \
				or event.is_action_pressed("attack"):
			get_viewport().set_input_as_handled()
		return
	if not is_sitting:
		return
	if event.is_action_pressed("interact") \
			or event.is_action_pressed("jump"):
		stand_up()
		get_viewport().set_input_as_handled()
		return
	# No swinging/blocking/powers from the log seat.
	for action in ["attack", "block", "use_power", "toggle_camera",
			"whistle", "mount"]:
		if event.is_action_pressed(action):
			get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseMotion \
			and not TouchControls.is_emulated_mouse_event(event):
		var motion := event as InputEventMouseMotion
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
				or (motion.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			orbit_yaw -= motion.relative.x * 0.005
			orbit_pitch = clampf(orbit_pitch + motion.relative.y * 0.004,
				-0.05, 0.9)
			_drag_idle = 0.0
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		orbit_yaw -= drag.relative.x * 0.006
		orbit_pitch = clampf(orbit_pitch + drag.relative.y * 0.005,
			-0.05, 0.9)
		_drag_idle = 0.0
	elif event is InputEventMouseButton and event.pressed:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			orbit_distance = clampf(orbit_distance - 0.4, 2.8, 7.5)
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			orbit_distance = clampf(orbit_distance + 0.4, 2.8, 7.5)


# ------------------------------------------------------------------
# Sleeping + door teleports (fade to black)
# ------------------------------------------------------------------

## Pay the nightly inn rent without sleeping yet (tavern menu).
func rent_room() -> String:
	if inn_room_paid:
		return "Room already paid for tonight."
	if not QuestManager.spend_gold(INN_RENT):
		AudioManager.play_sfx("shop_error", -6.0)
		return "Not enough gold (%d needed)." % INN_RENT
	inn_room_paid = true
	AudioManager.play_sfx("coin", -5.0)
	return ""


## Synchronous sleep core (fade midpoint + tests): charge rent if
## needed, advance to morning, heal fully. Returns "" or an error.
func sleep_now(player: Node3D, bed_id: String, rent: int) -> String:
	if rent > 0 and not inn_room_paid:
		var error := rent_room()
		if error != "":
			return error
	var cycle := get_tree().get_first_node_in_group("day_night")
	var hours := 0.0
	if cycle != null and cycle.has_method("rest_until_morning"):
		hours = cycle.rest_until_morning()
	if player != null:
		var combat: Node = player.get_node_or_null(
			"XROrigin3D/XRCamera3D/Combat")
		if combat != null and combat.has_method("heal"):
			combat.heal(1000.0)
	drunk_level = 0.0
	inn_room_paid = false # a new night needs a new rent
	AudioManager.play_sfx("rest_chime", -5.0)
	slept.emit(bed_id, hours)
	return ""


func sleep_in_bed(player: Node3D, bed_id: String, rent: int) -> bool:
	if _sleeping or _fading or is_sitting:
		return false
	if rent > 0 and not inn_room_paid \
			and QuestManager.gold < INN_RENT:
		AudioManager.play_sfx("shop_error", -6.0)
		_toast("The inn room costs %d gold a night." % INN_RENT)
		return false
	_sleeping = true
	_player = player
	player.set("velocity", Vector3.ZERO)
	player.set_physics_process(false)
	show_hint("Sleeping…")
	var tween := create_tween()
	tween.tween_property(_fade_rect, "color:a", 1.0, 0.9)
	tween.tween_callback(func() -> void:
		var error := sleep_now(player, bed_id, rent)
		if error != "":
			_toast(error))
	tween.tween_interval(0.7)
	tween.tween_property(_fade_rect, "color:a", 0.0, 1.1)
	tween.tween_callback(func() -> void:
		_sleeping = false
		show_hint("")
		if is_instance_valid(player):
			player.set_physics_process(true)
		_toast("☀ Morning. You feel fully rested."))
	return true


func fade_teleport(player: Node3D, destination: Vector3,
		yaw: float) -> bool:
	if _fading or _sleeping or is_sitting or player == null:
		return false
	_fading = true
	AudioManager.play_sfx("door_creak", -5.0)
	var tween := create_tween()
	tween.tween_property(_fade_rect, "color:a", 1.0, 0.32)
	tween.tween_callback(func() -> void:
		if is_instance_valid(player):
			player.global_position = destination
			player.rotation.y = yaw
			player.set("_yaw_target", yaw)
			player.set("_model_yaw", yaw)
			player.set("_cam_yaw", yaw)
			player.set("_cam_yaw_target", yaw)
			player.set("velocity", Vector3.ZERO))
	tween.tween_interval(0.08)
	tween.tween_property(_fade_rect, "color:a", 0.0, 0.42)
	tween.tween_callback(func() -> void:
		_fading = false)
	return true


# ------------------------------------------------------------------
# Tavern drinks / food
# ------------------------------------------------------------------

## Buy + consume a catalogue item. Returns "" or a failure reason.
func buy_item(item_id: String) -> String:
	if not CATALOG.has(item_id):
		return "Not on the menu."
	var item: Dictionary = CATALOG[item_id]
	if not QuestManager.spend_gold(int(item["price"])):
		AudioManager.play_sfx("shop_error", -6.0)
		return "Not enough gold."
	apply_drink(item_id)
	AudioManager.play_sfx("coin", -7.0)
	return ""


func apply_drink(item_id: String) -> void:
	var item: Dictionary = CATALOG.get(item_id, {})
	if item.is_empty():
		return
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		var combat: Node = player.get_node_or_null(
			"XROrigin3D/XRCamera3D/Combat")
		if combat != null:
			if combat.has_method("heal"):
				combat.heal(float(item.get("heal", 0.0)))
			if item.has("tonic"):
				combat.set("tonic_timer", maxf(
					float(combat.get("tonic_timer")),
					float(item["tonic"])))
			if item.get("stamina", false):
				combat.set("stamina", combat.get("max_stamina"))
				combat.stamina_changed.emit(combat.get("stamina"),
					combat.get("max_stamina"))
	drunk_level += float(item.get("drunk", 0.0))
	warmth = 1.0
	_drink_timer = 1.7
	_drink_color = Color(0.98, 0.72, 0.25) if item_id in ["ale", "mead"] \
		else Color(0.95, 0.9, 0.82) if item_id == "milk" \
		else Color(0.75, 0.25, 0.45) if item_id == "juice" \
		else Color(0.65, 0.4, 0.2)
	AudioManager.play_sfx("mug_clink", -8.0)
	AudioManager.play_sfx("drink_gulp", -6.0)
	if drunk_level >= 3.0:
		_toast("The room sways gently… maybe slow down, knight.")
	else:
		_toast("%s %s — warm and content." % [item["icon"], item["name"]])
	drank.emit(item_id)


# ------------------------------------------------------------------
# Per-frame: sitting pose/camera/time, drink pose, drunk sway
# ------------------------------------------------------------------

func _process(delta: float) -> void:
	_time += delta
	drunk_level = maxf(0.0, drunk_level - delta / 35.0)
	if not is_sitting:
		warmth = maxf(0.0, warmth - delta / 45.0)
	(_warmth_rect.material as ShaderMaterial).set_shader_parameter(
		"alpha", warmth * 0.2)
	if _drink_timer > 0.0:
		_drink_timer -= delta
		_apply_drink_pose()
	elif _mug != null:
		_mug.visible = false
	if is_sitting:
		_process_sitting(delta)
	elif drunk_level >= 3.0:
		_apply_drunk_sway()
	else:
		var player := get_tree().get_first_node_in_group("player")
		if player != null:
			var camera := player.get_node_or_null(
				"XROrigin3D/XRCamera3D") as Camera3D
			if camera != null and not bool(player.get("vr_active")):
				camera.rotation.z = lerpf(camera.rotation.z, 0.0,
					clampf(delta * 4.0, 0.0, 1.0))
				camera.h_offset = lerpf(camera.h_offset, 0.0,
					clampf(delta * 4.0, 0.0, 1.0))


func _process_sitting(delta: float) -> void:
	# Respawn / fast-travel / load while seated cancels the sit
	# without dragging the player back to the fire.
	if _player != null and is_instance_valid(_player) \
			and _player.global_position.distance_to(_seat_pos) > 3.0:
		stand_up(false)
		return
	_sit_time += delta
	_drag_idle += delta
	_sit_blend = minf(1.0, _sit_blend + delta * 2.2)
	# Time drifts by while resting; the Demon Moon crosses the sky.
	var cycle := get_tree().get_first_node_in_group("day_night")
	if cycle != null and cycle.has_method("set_time_hours"):
		cycle.set_time_hours(cycle.get_time_hours()
			+ delta * SIT_TIME_RATE)
	# Slow cinematic auto-orbit, paused briefly after a manual drag.
	if _drag_idle > 3.5:
		orbit_yaw += delta * 0.11
	_apply_sit_pose()
	_update_orbit_camera()
	# Move input stands you up (after a grace beat so the interact
	# press / approach momentum never cancels the sit).
	if _sit_time > 0.7:
		var move := Input.get_vector("move_left", "move_right",
			"move_forward", "move_back")
		if move.length() > 0.6:
			stand_up()


func _update_orbit_camera() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if bool(_player.get("vr_active")):
		return
	var camera := _player.get_node_or_null(
		"XROrigin3D/XRCamera3D") as Camera3D
	if camera == null:
		return
	var center := _seat_pos + Vector3(0, 1.05, 0)
	if _fire != null and is_instance_valid(_fire):
		center = center.lerp(
			_fire.global_position + Vector3(0, 0.85, 0), 0.35)
	var offset := Vector3(sin(orbit_yaw) * cos(orbit_pitch),
		sin(orbit_pitch) + 0.32, cos(orbit_yaw) * cos(orbit_pitch))
	var desired := center + offset * orbit_distance
	desired.y = maxf(desired.y, _seat_pos.y + 0.55)
	# Pull in if scenery blocks the orbit.
	var space := get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(center, desired)
	if _player is CollisionObject3D:
		query.exclude = [(_player as CollisionObject3D).get_rid()]
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		var allowed := maxf(1.2,
			center.distance_to(hit.position) - 0.3)
		desired = center + (desired - center).normalized() * allowed
	camera.global_position = camera.global_position.lerp(desired,
		1.0 - exp(-7.0 * get_process_delta_time())) \
		if _sit_time > 0.05 else desired
	camera.look_at(center, Vector3.UP)


## Seated pose on the log: thighs forward, shins down (when the
## Locomotion joint pivots exist), hands resting toward the knees,
## gentle breathing. Eased in with _sit_blend.
func _apply_sit_pose() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	var model := _player.get_node_or_null("KnightModel") as Node3D
	if model == null:
		return
	var b := _sit_blend
	var breathe := sin(_time * 1.6) * 0.03
	model.position = Vector3(0, lerpf(0.0, -0.33, b), 0)
	_pose_limb(model, "LegL", lerpf(0.0, 1.38, b), 0.16 * b)
	_pose_limb(model, "LegR", lerpf(0.0, 1.38, b), -0.16 * b)
	_pose_joint(model, "LegL", "ShinPivot", -1.34 * b)
	_pose_joint(model, "LegR", "ShinPivot", -1.34 * b)
	_pose_joint(model, "LegL", "FootPivot", 0.1 * b)
	_pose_joint(model, "LegR", "FootPivot", 0.1 * b)
	_pose_limb(model, "ArmL", (0.88 + breathe) * b, 0.1 * b)
	_pose_limb(model, "ArmR", (0.88 - breathe) * b, -0.1 * b)
	_pose_joint(model, "ArmL", "ForearmPivot", 0.35 * b)
	_pose_joint(model, "ArmR", "ForearmPivot", 0.35 * b)
	var upper := model.get_node_or_null("UpperPivot") as Node3D
	if upper != null:
		upper.rotation.x = -0.08 * b + breathe * 0.4
	var head := model.find_child("HeadPivot", true, false) as Node3D
	if head != null:
		head.rotation.x = 0.1 * b - breathe * 0.5
		head.rotation.y = sin(_time * 0.35) * 0.22 * b


func _find(model: Node, node_name: String) -> Node3D:
	if model.name == node_name and model is Node3D:
		return model as Node3D
	for child in model.get_children():
		var found := _find(child, node_name)
		if found != null:
			return found
	return null


func _pose_limb(model: Node, limb_name: String, swing: float,
		spread: float) -> void:
	var limb := _find(model, limb_name)
	if limb != null:
		limb.rotation.x = swing
		limb.rotation.z = spread + (deg_to_rad(6.0)
			if limb_name == "ArmR" else -deg_to_rad(6.0)
			if limb_name == "ArmL" else 0.0)


func _pose_joint(model: Node, limb_name: String, joint_name: String,
		angle: float) -> void:
	var limb := _find(model, limb_name)
	if limb == null:
		return
	var joint := limb.get_node_or_null(joint_name) as Node3D
	if joint == null:
		joint = limb.find_child(joint_name, true, false) as Node3D
	if joint != null:
		joint.rotation.x = angle


## Mug-raise: TPP arm pose + a first-person mug that lifts to the
## camera. Runs after the player so it wins over the gait pose.
func _apply_drink_pose() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var t := clampf(1.0 - _drink_timer / 1.7, 0.0, 1.0)
	var raise := sin(clampf(t, 0.0, 1.0) * PI)
	raise = raise * raise * (3.0 - 2.0 * raise)
	var camera := player.get_node_or_null(
		"XROrigin3D/XRCamera3D") as Camera3D
	if camera != null and not bool(player.get("vr_active")):
		if _mug == null or not is_instance_valid(_mug):
			_mug = _build_mug(_drink_color)
			camera.add_child(_mug)
		_mug.visible = not (player.has_method("is_tpp")
			and player.is_tpp()) and not is_sitting
		_mug.position = Vector3(0.34, -0.42, -0.62).lerp(
			Vector3(0.05, -0.16, -0.42), raise)
		_mug.rotation = Vector3(lerpf(0.0, -0.85, raise), 0.3, 0.0)
	var model := player.get_node_or_null("KnightModel") as Node3D
	if model != null and model.visible:
		_pose_limb(model, "ArmR", lerpf(0.1, 0.55, raise),
			-0.05)
		_pose_joint(model, "ArmR", "ForearmPivot",
			lerpf(0.25, 2.15, raise))


func _build_mug(drink_color: Color) -> Node3D:
	var mug := Node3D.new()
	mug.name = "DrinkMug"
	var body := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.055
	mesh.bottom_radius = 0.045
	mesh.height = 0.13
	mesh.radial_segments = 12
	mesh.material = PixelMaterials.named("wood_planks")
	body.mesh = mesh
	mug.add_child(body)
	var foam := MeshInstance3D.new()
	var foam_mesh := CylinderMesh.new()
	foam_mesh.top_radius = 0.05
	foam_mesh.bottom_radius = 0.05
	foam_mesh.height = 0.025
	foam_mesh.radial_segments = 12
	foam_mesh.material = PixelMaterials.flat(drink_color, 0.25)
	foam.mesh = foam_mesh
	foam.position.y = 0.07
	mug.add_child(foam)
	var handle := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.028
	torus.outer_radius = 0.045
	torus.material = PixelMaterials.named("wood_planks")
	handle.mesh = torus
	handle.position.x = 0.065
	mug.add_child(handle)
	return mug


## After 3+ drinks the world sways a little; it decays on its own.
func _apply_drunk_sway() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null or bool(player.get("vr_active")):
		return
	var camera := player.get_node_or_null(
		"XROrigin3D/XRCamera3D") as Camera3D
	if camera == null:
		return
	var strength := clampf((drunk_level - 2.0) * 0.5, 0.0, 1.0)
	camera.rotation.z = sin(_time * 0.85) * 0.035 * strength
	camera.h_offset = sin(_time * 0.6) * 0.03 * strength
