extends CanvasLayer
## HUD — HP/stamina, mode indicator, quest tracker, interact prompt,
## dialogue box, boss bar and pause overlay. Built in code so the
## scene file stays tiny and every control is easy to restyle later.

var _hp_bar: ProgressBar
var _stamina_bar: ProgressBar
var _mode_label: Label
var _prompt_label: Label
var _dialogue_panel: PanelContainer
var _dialogue_speaker: Label
var _dialogue_line: Label
var _boss_panel: VBoxContainer
var _boss_bar: ProgressBar
var _toast_label: Label
var _pause_panel: PanelContainer
var _toast_timer: float = 0.0


func _ready() -> void:
	layer = 10
	_build_bars()
	_build_mode_label()
	_build_quest_tracker()
	_build_prompt()
	_build_dialogue()
	_build_boss_bar()
	_build_toast()
	_build_pause()
	_connect_signals()
	_on_mode_changed(GameState.play_mode)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		var paused := not get_tree().paused
		get_tree().paused = paused
		set_pause_visible(paused)
		if not TouchControls.is_touch_platform():
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused else Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_label.visible = false


func show_toast(text: String) -> void:
	_toast_label.text = text
	_toast_label.visible = true
	_toast_timer = 2.6


func set_pause_visible(value: bool) -> void:
	_pause_panel.visible = value


func _bar(color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar.custom_minimum_size = Vector2(280, 22)
	bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.corner_radius_top_left = 4
	fill.corner_radius_top_right = 4
	fill.corner_radius_bottom_left = 4
	fill.corner_radius_bottom_right = 4
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _build_bars() -> void:
	var vbox := VBoxContainer.new()
	vbox.position = Vector2(24, 24)
	vbox.add_theme_constant_override("separation", 6)
	add_child(vbox)
	_hp_bar = _bar(Color(0.85, 0.22, 0.22))
	vbox.add_child(_hp_bar)
	_stamina_bar = _bar(Color(0.25, 0.8, 0.35))
	vbox.add_child(_stamina_bar)


func _build_mode_label() -> void:
	_mode_label = Label.new()
	_mode_label.add_theme_font_size_override("font_size", 24)
	_mode_label.position = Vector2(24, 84)
	add_child(_mode_label)


func _build_quest_tracker() -> void:
	var tracker := QuestTracker.new()
	tracker.position = Vector2(24, 124)
	tracker.custom_minimum_size = Vector2(340, 0)
	add_child(tracker)


func _build_prompt() -> void:
	_prompt_label = Label.new()
	_prompt_label.add_theme_font_size_override("font_size", 24)
	_prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_label.position = Vector2(-200, -150)
	_prompt_label.size = Vector2(400, 40)
	_prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_prompt_label)
	var crosshair := Label.new()
	crosshair.text = "+"
	crosshair.add_theme_font_size_override("font_size", 22)
	crosshair.set_anchors_preset(Control.PRESET_CENTER)
	crosshair.position = Vector2(-8, -16)
	add_child(crosshair)


func _build_dialogue() -> void:
	_dialogue_panel = PanelContainer.new()
	_dialogue_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_dialogue_panel.offset_left = 120
	_dialogue_panel.offset_right = -120
	_dialogue_panel.offset_top = -190
	_dialogue_panel.offset_bottom = -40
	_dialogue_panel.visible = false
	add_child(_dialogue_panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	_dialogue_panel.add_child(margin)
	var vbox := VBoxContainer.new()
	margin.add_child(vbox)
	_dialogue_speaker = Label.new()
	_dialogue_speaker.add_theme_font_size_override("font_size", 26)
	vbox.add_child(_dialogue_speaker)
	_dialogue_line = Label.new()
	_dialogue_line.add_theme_font_size_override("font_size", 24)
	_dialogue_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_dialogue_line)
	var hint := Label.new()
	hint.text = "E / Space — next"
	hint.modulate = Color(1, 1, 1, 0.6)
	vbox.add_child(hint)


func _build_boss_bar() -> void:
	_boss_panel = VBoxContainer.new()
	_boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_panel.position = Vector2(-320, 36)
	_boss_panel.size = Vector2(640, 60)
	_boss_panel.visible = false
	add_child(_boss_panel)
	var label := Label.new()
	label.text = "DEMON KING"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 28)
	_boss_panel.add_child(label)
	_boss_bar = _bar(Color(0.75, 0.1, 0.35))
	_boss_bar.custom_minimum_size = Vector2(640, 26)
	_boss_panel.add_child(_boss_bar)


func _build_toast() -> void:
	_toast_label = Label.new()
	_toast_label.add_theme_font_size_override("font_size", 26)
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_label.position = Vector2(-300, 120)
	_toast_label.size = Vector2(600, 40)
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.visible = false
	add_child(_toast_label)


func _build_pause() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pause_panel.position = Vector2(-260, -170)
	_pause_panel.size = Vector2(520, 340)
	_pause_panel.visible = false
	add_child(_pause_panel)
	var label := Label.new()
	label.text = "Paused\n\nEsc — resume\nC — Mission / Chill Mode\nF5 — save    F9 — load\nV — FPP / VR toggle"
	label.add_theme_font_size_override("font_size", 26)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_pause_panel.add_child(label)


func _connect_signals() -> void:
	GameState.mode_changed.connect(_on_mode_changed)
	DialogueManager.line_changed.connect(_on_dialogue_line)
	DialogueManager.dialogue_ended.connect(_on_dialogue_ended)
	QuestManager.quest_started.connect(func(id: String) -> void:
		show_toast("Quest: " + QuestManager.get_title(id)))
	QuestManager.quest_completed.connect(func(id: String) -> void:
		show_toast("Quest complete: " + QuestManager.get_title(id)))
	SaveSystem.game_saved.connect(func() -> void: show_toast("Game saved"))
	SaveSystem.game_loaded.connect(func() -> void: show_toast("Game loaded"))
	# Player and boss may not exist yet on the first frame; defer wiring.
	call_deferred("_connect_world_signals")


func _connect_world_signals() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player != null:
		var combat: Node = player.get_node_or_null("XROrigin3D/XRCamera3D/Combat")
		if combat != null:
			combat.hp_changed.connect(func(current: float, maximum: float) -> void:
				_hp_bar.max_value = maximum
				_hp_bar.value = current)
			combat.stamina_changed.connect(func(current: float, maximum: float) -> void:
				_stamina_bar.max_value = maximum
				_stamina_bar.value = current)
			_hp_bar.value = combat.hp
			_stamina_bar.value = combat.stamina
		var interactor: Node = player.get_node_or_null("XROrigin3D/XRCamera3D/Interactor")
		if interactor != null:
			interactor.prompt_changed.connect(func(prompt: String) -> void:
				_prompt_label.text = ("[E] " + prompt) if prompt != "" else "")
	var boss := get_tree().get_first_node_in_group("boss")
	if boss != null:
		boss.boss_started.connect(func() -> void: _boss_panel.visible = true)
		boss.boss_hp_changed.connect(func(current: float, maximum: float) -> void:
			_boss_bar.max_value = maximum
			_boss_bar.value = current)
		boss.boss_defeated.connect(func() -> void:
			_boss_panel.visible = false
			show_toast("The Demon King has fallen!"))


func _on_mode_changed(new_mode: int) -> void:
	_mode_label.text = "Chill Mode" if new_mode == GameState.PlayMode.CHILL else "Mission Mode"
	show_toast(GameState.mode_name())


func _on_dialogue_line(speaker: String, line: String, _index: int, _total: int) -> void:
	_dialogue_panel.visible = true
	_dialogue_speaker.text = speaker
	_dialogue_line.text = line


func _on_dialogue_ended() -> void:
	_dialogue_panel.visible = false
