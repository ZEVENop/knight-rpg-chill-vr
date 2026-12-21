class_name IntroSequence
extends Node3D
## IntroSequence — skippable story cinematic (~36 seconds).
##
## Camera glides through the existing world (kingdom vista, throne
## hall, meadow, dark fortress, back to the hub) while story panels
## tell how it came to be, using the player's chosen name. No
## external assets; the title theme keeps playing underneath.

signal finished

const SHOTS: Array = [
	{
		"pos": Vector3(10, 7, 176), "look": Vector3(0, 3, 148),
		"title": "Emberford Village",
		"body": "For three hundred years, this kingdom knew only peace — village markets by day, campfires by night, and not a single quest anyone was forced to take.",
	},
	{
		"pos": Vector3(7, 6, 118), "look": Vector3(-16, 4, 84),
		"title": "The North Road",
		"body": "From Emberford the road runs north past the old shrine to Willowmere Hamlet, then over the river bridge to the capital — a real journey, with goblins in between.",
	},
	{
		"pos": Vector3(6, 8, 44), "look": Vector3(-24, 7, -4),
		"title": "The Capital",
		"body": "King Aldric ruled kindly from his throne hall, and his daughter, Princess Elia, was loved by every villager from Emberford to the meadow.",
	},
	{
		"pos": Vector3(0, 6.5, -66), "look": Vector3(0, 9, -98),
		"title": "Darkness Rising",
		"body": "Then, one moonless night, the Demon King descended from his dark fortress and carried Princess Elia away beyond the Whispering Meadow.",
	},
	{
		"pos": Vector3(8, 3.4, 170), "look": Vector3(-8, 2.5, 150),
		"title": "A Knight Arrives",
		"body": "That is when you rode into Emberford, {name} — wooden sword at your side, shield on your arm, and no orders but your own heart.",
	},
	{
		"pos": Vector3(0, 4.2, 168), "look": Vector3(0, 3, 120),
		"title": "Your Story, Your Pace",
		"body": "Gear up, grow stronger, rescue the princess… or farm, fish, ride and simply chill. The whole kingdom is open, {name} — the choice is always yours.",
	},
]
const SHOT_SECONDS: float = 6.0

var _camera: Camera3D
var _layer: CanvasLayer
var _title_label: Label
var _body_label: Label
var _panel: PanelContainer
var _dots_label: Label
var _time: float = 0.0
var _shot_index: int = -1
var _playing: bool = false
var _player_camera: Camera3D


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_camera = Camera3D.new()
	_camera.name = "IntroCamera"
	_camera.far = 700.0
	_camera.fov = 62.0
	add_child(_camera)
	_build_ui()
	visible = false
	_layer.visible = false


func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 32
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	# Letterbox bars for the cinematic feel.
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color(0, 0, 0, 0.88)
		bar.set_anchors_preset(
			Control.PRESET_TOP_WIDE if top else Control.PRESET_BOTTOM_WIDE)
		bar.offset_bottom = 64 if top else 0
		bar.offset_top = 0 if top else -64
		_layer.add_child(bar)
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_panel.position = Vector2(-460, -268)
	_panel.size = Vector2(920, 168)
	_layer.add_child(_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_panel.add_child(vbox)
	_title_label = MenuStyle.make_label("", 34, MenuStyle.GOLD)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title_label)
	_body_label = MenuStyle.make_label("", 24)
	_body_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_body_label)
	_dots_label = MenuStyle.make_label("", 22, Color(1, 1, 1, 0.65))
	_dots_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_dots_label.position = Vector2(-100, 76)
	_dots_label.size = Vector2(200, 34)
	_dots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_layer.add_child(_dots_label)
	var skip := MenuStyle.make_button("Skip ▸▸", 22, 52)
	skip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	skip.position = Vector2(-176, 76)
	skip.size = Vector2(152, 52)
	skip.pressed.connect(skip_intro)
	_layer.add_child(skip)


func play(player_camera: Camera3D) -> void:
	_player_camera = player_camera
	_time = 0.0
	_shot_index = -1
	_playing = true
	visible = true
	_layer.visible = true
	GameState.controls_locked = true
	_camera.make_current()
	AudioManager.play_sfx("intro_whoosh", -7.0)


func skip_intro() -> void:
	if _playing:
		_finish()


func is_playing() -> bool:
	return _playing


func current_shot() -> int:
	return _shot_index


func _finish() -> void:
	_playing = false
	visible = false
	_layer.visible = false
	if _player_camera != null:
		_player_camera.make_current()
	finished.emit()


func _process(delta: float) -> void:
	if not _playing:
		return
	_time += delta
	var total := SHOT_SECONDS * SHOTS.size()
	if _time >= total:
		_finish()
		return
	var index := mini(int(_time / SHOT_SECONDS), SHOTS.size() - 1)
	var shot_time := fposmod(_time, SHOT_SECONDS)
	var t := clampf(shot_time / SHOT_SECONDS, 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t)
	if index != _shot_index:
		_shot_index = index
		_title_label.text = GameState.format_text(SHOTS[index]["title"])
		_body_label.text = GameState.format_text(SHOTS[index]["body"])
		var dots := ""
		for i in SHOTS.size():
			dots += "● " if i == index else "○ "
		_dots_label.text = dots
		AudioManager.play_sfx("intro_whoosh", -11.0)
	# Glide from this shot toward the next; gentle sway on top.
	var from_pos: Vector3 = SHOTS[index]["pos"]
	var from_look: Vector3 = SHOTS[index]["look"]
	var next_index := mini(index + 1, SHOTS.size() - 1)
	var to_pos: Vector3 = SHOTS[next_index]["pos"]
	var to_look: Vector3 = SHOTS[next_index]["look"]
	var drift := clampf(eased * 0.55, 0.0, 0.55)
	var pos := from_pos.lerp(to_pos, drift)
	pos.y += sin(_time * 0.6) * 0.14
	_camera.global_position = pos
	_camera.look_at(from_look.lerp(to_look, drift), Vector3.UP)
	# Story panel fades in/out at shot edges.
	var fade := clampf(minf(shot_time / 0.7, (SHOT_SECONDS - shot_time) / 0.7),
		0.0, 1.0)
	_panel.modulate.a = fade
