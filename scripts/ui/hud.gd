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
var _gold_label: Label
var _board_panel: PanelContainer
var _board_rows: VBoxContainer
var _toast_timer: float = 0.0
var _name_label: Label
var _clock_label: Label
var _fps_label: Label
var _fps_timer: float = 0.0
var _settings_menu: SettingsMenu
var _shop_menu: ShopMenu
var _adventure_menu: AdventureMenu
var _compass_label: Label
var _level_label: Label
var _xp_bar: ProgressBar
var _status_label: Label
var _vignette: ColorRect
var _vignette_alpha: float = 0.0
var _world_map: CanvasLayer
var _credits_panel: PanelContainer
var _zone_label: Label
var _zone_displayed_id: String = ""
var _zone_pending_id: String = ""
var _zone_pending_count: int = 0
var _boss_active: bool = false


func _ready() -> void:
	layer = 10
	add_to_group("hud")
	_build_bars()
	_build_mode_label()
	_build_quest_tracker()
	_build_prompt()
	_build_dialogue()
	_build_boss_bar()
	_build_toast()
	_build_pause()
	_build_gold_label()
	_build_nameplate()
	_build_clock_and_fps()
	_build_compass_and_level()
	_build_mission_board()
	_shop_menu = ShopMenu.new()
	_shop_menu.name = "ShopMenu"
	add_child(_shop_menu)
	_adventure_menu = AdventureMenu.new()
	_adventure_menu.name = "AdventureMenu"
	add_child(_adventure_menu)
	_world_map = WorldMap.new()
	_world_map.name = "WorldMap"
	add_child(_world_map)
	_build_vignette()
	_settings_menu = SettingsMenu.new()
	_settings_menu.name = "SettingsMenu"
	add_child(_settings_menu)
	_settings_menu.replay_intro_requested.connect(func() -> void:
		var main := get_parent()
		if main != null and main.has_method("replay_intro"):
			main.replay_intro())
	_connect_signals()
	_on_mode_changed(GameState.play_mode)


func _build_vignette() -> void:
	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform float alpha : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec2 uv = UV - vec2(0.5);
	float dist = length(uv * vec2(1.15, 1.45));
	float edge = smoothstep(0.32, 0.72, dist);
	COLOR = vec4(0.72, 0.05, 0.05, edge * alpha);
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	_vignette.material = material
	add_child(_vignette)
	move_child(_vignette, 0)


func flash_damage_vignette(strength: float = 0.55) -> void:
	_vignette_alpha = maxf(_vignette_alpha, strength)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("open_map"):
		if _world_map != null and _world_map.has_method("open"):
			if _world_map.is_open():
				_world_map.close()
			else:
				_world_map.open()
		return
	if event.is_action_pressed("toggle_missions"):
		if _board_panel.visible:
			close_mission_board()
		else:
			open_mission_board()
		return
	if event.is_action_pressed("pause") and not _board_panel.visible:
		if _settings_menu != null and _settings_menu.is_open():
			_settings_menu.close()
			return
		_set_paused(not get_tree().paused)


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_toast_label.visible = false
	_fps_timer -= delta
	if _fps_timer <= 0.0:
		_fps_timer = 0.5
		_fps_label.visible = true # v0.4.5: always-on FPS readout
		if true:
			_fps_label.text = "FPS %d" % Engine.get_frames_per_second()
		var cycle := get_tree().get_first_node_in_group("day_night")
		if cycle != null and cycle.has_method("clock_text"):
			_clock_label.text = cycle.clock_text()
		_update_compass_and_status()
		_update_boss_bar_visibility()
	if _vignette_alpha > 0.0:
		_vignette_alpha = maxf(0.0, _vignette_alpha - delta * 1.7)
		(_vignette.material as ShaderMaterial).set_shader_parameter(
			"alpha", _vignette_alpha)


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
	bar.custom_minimum_size = Vector2(260, 15)
	bar.show_percentage = false
	# Ornate stone/iron frame with gold trim (v0.3.5).
	var frame := StyleBoxFlat.new()
	frame.bg_color = Color(0.05, 0.05, 0.08, 0.72)
	frame.border_color = Color(0.78, 0.62, 0.34, 0.9)
	frame.set_border_width_all(2)
	frame.set_corner_radius_all(3)
	frame.content_margin_left = 3
	frame.content_margin_right = 3
	frame.content_margin_top = 2
	frame.content_margin_bottom = 2
	bar.add_theme_stylebox_override("background", frame)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(2)
	bar.add_theme_stylebox_override("fill", fill)
	return bar


func _build_bars() -> void:
	var vbox := VBoxContainer.new()
	vbox.position = Vector2(20, 20)
	vbox.add_theme_constant_override("separation", 5)
	add_child(vbox)
	_hp_bar = _bar(Color(0.72, 0.2, 0.2))
	vbox.add_child(_hp_bar)
	_stamina_bar = _bar(Color(0.3, 0.62, 0.34))
	vbox.add_child(_stamina_bar)


func _build_mode_label() -> void:
	_mode_label = Label.new()
	_mode_label.visible = false # declutter: CHILL button + toast say it
	_mode_label.add_theme_font_size_override("font_size", 20)
	_mode_label.position = Vector2(20, 66)
	add_child(_mode_label)


func _build_quest_tracker() -> void:
	var tracker := QuestTracker.new()
	tracker.position = Vector2(20, 204)
	tracker.custom_minimum_size = Vector2(300, 0)
	add_child(tracker)


func _build_prompt() -> void:
	_prompt_label = Label.new()
	_prompt_label.add_theme_font_size_override("font_size", 20)
	_prompt_label.add_theme_color_override("font_shadow_color",
		Color(0, 0, 0, 0.85))
	_prompt_label.add_theme_constant_override("shadow_offset_x", 1)
	_prompt_label.add_theme_constant_override("shadow_offset_y", 1)
	_prompt_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt_label.position = Vector2(-220, -196)
	_prompt_label.size = Vector2(440, 32)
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
	hint.text = "Tap USE — next" if TouchControls.is_touch_platform() \
		else "E / Space — next"
	hint.modulate = Color(1, 1, 1, 0.6)
	vbox.add_child(hint)


func _build_boss_bar() -> void:
	_boss_panel = VBoxContainer.new()
	_boss_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_boss_panel.position = Vector2(-280, 176)
	_boss_panel.size = Vector2(560, 56)
	_boss_panel.visible = false
	add_child(_boss_panel)
	var label := Label.new()
	label.text = "DEMON KING"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 28)
	_boss_panel.add_child(label)
	_boss_bar = _bar(Color(0.75, 0.1, 0.35))
	_boss_bar.custom_minimum_size = Vector2(560, 22)
	_boss_panel.add_child(_boss_bar)


func _build_toast() -> void:
	_toast_label = Label.new()
	_toast_label.add_theme_font_size_override("font_size", 20)
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_label.position = Vector2(-380, 248)
	_toast_label.size = Vector2(760, 56)
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.visible = false
	add_child(_toast_label)


func _build_pause() -> void:
	_pause_panel = PanelContainer.new()
	_pause_panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pause_panel.position = Vector2(-280, -356)
	_pause_panel.size = Vector2(560, 712)
	_pause_panel.visible = false
	add_child(_pause_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_pause_panel.add_child(vbox)
	vbox.add_child(MenuStyle.make_title_label("Paused", 44))
	var resume := MenuStyle.make_button("Resume", 26, 62)
	resume.pressed.connect(func() -> void: _set_paused(false))
	vbox.add_child(resume)
	var settings_button := MenuStyle.make_button("Settings", 26, 62)
	settings_button.pressed.connect(func() -> void: _settings_menu.open())
	vbox.add_child(settings_button)
	var bag := MenuStyle.make_button("Bag · Powers · Travel", 26, 62)
	bag.pressed.connect(func() -> void:
		_set_paused(false)
		_adventure_menu.open())
	vbox.add_child(bag)
	var board := MenuStyle.make_button("Mission Board", 26, 62)
	board.pressed.connect(func() -> void:
		_set_paused(false)
		open_mission_board())
	vbox.add_child(board)
	var save_button := MenuStyle.make_button("Save Game", 26, 62)
	save_button.pressed.connect(func() -> void: SaveSystem.save_game())
	vbox.add_child(save_button)
	var load_button := MenuStyle.make_button("Load Game", 26, 62)
	load_button.pressed.connect(func() -> void:
		SaveSystem.load_game()
		_set_paused(false))
	vbox.add_child(load_button)
	var credits_button := MenuStyle.make_button("Credits", 26, 62)
	credits_button.pressed.connect(func() -> void:
		_build_credits()
		_credits_panel.visible = true)
	vbox.add_child(credits_button)
	var hint := MenuStyle.make_label(
		"Tap CHILL / CAM / QUEST / BAG / MAP above" \
			if TouchControls.is_touch_platform() else
		"C — Mission/Chill · T — FPP/TPP · M — missions · I — bag\nQ — potion · G / 1-6 — powers · F5 save · F9 load",
		19, Color(1, 1, 1, 0.65))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hint)


## Credits panel (v0.4.0): CC-BY attributions for the imported
## 3D models, read from assets/models/CREDITS_AND_LICENSES.txt
## with an embedded fallback so the text survives any packaging.
func _build_credits() -> void:
	if _credits_panel != null:
		return
	_credits_panel = PanelContainer.new()
	_credits_panel.add_theme_stylebox_override("panel", MenuStyle.panel())
	_credits_panel.set_anchors_preset(Control.PRESET_CENTER)
	_credits_panel.position = Vector2(-440, -330)
	_credits_panel.size = Vector2(880, 660)
	_credits_panel.visible = false
	add_child(_credits_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_credits_panel.add_child(vbox)
	vbox.add_child(MenuStyle.make_title_label("Credits", 42))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(820, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	var label := MenuStyle.make_label(credits_text(), 23,
		MenuStyle.PARCHMENT)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(label)
	var close_button := MenuStyle.make_button("Close", 26, 58)
	close_button.pressed.connect(func() -> void:
		_credits_panel.visible = false)
	vbox.add_child(close_button)


static func credits_text() -> String:
	var path := "res://assets/models/CREDITS_AND_LICENSES.txt"
	if FileAccess.file_exists(path):
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null:
			var text := file.get_as_text()
			file.close()
			if text.strip_edges() != "":
				return text
	return "KNIGHTBOUND 3D MODELS — CREDITS & LICENSES\n\n" \
		+ "- Ultimate Monsters (Quaternius) — CC0 Public Domain\n" \
		+ "- Medieval Castle / Manor (unForastero, OpenGameArt) — CC0\n" \
		+ "- Low-poly Retro PSX Skeleton (LonesomeDucky, OpenGameArt) — CC-BY 4.0\n" \
		+ "- Bone Golem (Mophs, OpenGameArt) — CC-BY 3.0\n" \
		+ "- Undead Male (TiZiana, OpenGameArt) — CC-BY 3.0\n" \
		+ "- Wolf Mutant 3D (Prjsj8guge, OpenGameArt) — CC-BY\n" \
		+ "- Low-poly Swords (Lamoot, OpenGameArt) — CC-BY\n" \
		+ "- Low-Poly Mushrooms (Clint Bellanger, OpenGameArt) — CC-BY"


func _set_paused(paused: bool) -> void:
	get_tree().paused = paused
	set_pause_visible(paused)
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if paused \
			else Input.MOUSE_MODE_CAPTURED


func _build_nameplate() -> void:
	_name_label = MenuStyle.make_label("", 22, MenuStyle.GOLD)
	_name_label.position = Vector2(20, 94)
	add_child(_name_label)
	_refresh_nameplate()
	GameState.player_name_changed.connect(func(_n: String) -> void:
		_refresh_nameplate())


func _refresh_nameplate() -> void:
	_name_label.text = "" + GameState.player_name


func _build_clock_and_fps() -> void:
	_clock_label = MenuStyle.make_label("", 20)
	_clock_label.position = Vector2(150, 122)
	_clock_label.size = Vector2(150, 30)
	add_child(_clock_label)
	_fps_label = MenuStyle.make_label("", 18, Color(0.6, 1.0, 0.6))
	_fps_label.position = Vector2(20, 58) # clear of HP/stamina bars
	_fps_label.visible = false
	add_child(_fps_label)


func _connect_signals() -> void:
	GameState.mode_changed.connect(_on_mode_changed)
	DialogueManager.line_changed.connect(_on_dialogue_line)
	DialogueManager.dialogue_ended.connect(_on_dialogue_ended)
	QuestManager.quest_started.connect(func(id: String) -> void:
		show_toast("Quest: " + QuestManager.get_title(id)))
	QuestManager.quest_completed.connect(func(id: String) -> void:
		var reward := QuestManager.get_reward_gold(id)
		show_toast("Quest complete: " + QuestManager.get_title(id)
			+ ("  +%d gold" % reward if reward > 0 else ""))
		if _board_panel.visible:
			_refresh_board())
	QuestManager.quest_started.connect(func(_id: String) -> void:
		if _board_panel.visible:
			_refresh_board())
	QuestManager.gold_changed.connect(func(gold: int) -> void:
		_gold_label.text = "Gold: %d" % gold)
	SaveSystem.game_saved.connect(func() -> void: show_toast("Game saved"))
	SaveSystem.game_loaded.connect(func() -> void: show_toast("Game loaded"))
	ProgressManager.toast_requested.connect(show_toast)
	ProgressManager.level_changed.connect(func(_l: int, _x: int, _n: int) -> void:
		_refresh_level())
	_refresh_level()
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
			combat.damaged.connect(func(amount: float, blocked: bool) -> void:
				flash_damage_vignette(0.22 if blocked
					else clampf(0.3 + amount * 0.012, 0.35, 0.75)))
		var interactor: Node = player.get_node_or_null("XROrigin3D/XRCamera3D/Interactor")
		if interactor != null:
			interactor.prompt_changed.connect(func(prompt: String) -> void:
				if prompt == "":
					_prompt_label.text = ""
				elif TouchControls.is_touch_platform():
					# Phone: no keyboard hints anywhere, even if an
					# interactable baked "[E]"/"(G)"/"× DRAW" into
					# its prompt string.
					var clean := prompt
					for hint in ["[E] ", "[E]", "(G) ", "(G)", "(R) ",
							"(R)", "× DRAW", "×DRAW"]:
						clean = clean.replace(hint, "")
					_prompt_label.text = "Tap USE · " + clean.strip_edges()
				else:
					_prompt_label.text = "[E] " + prompt)
	var boss := get_tree().get_first_node_in_group("boss")
	if boss != null:
		boss.boss_started.connect(func() -> void:
			_boss_active = true
			_boss_bar.value = _boss_bar.max_value
			_boss_panel.visible = true)
		boss.boss_hp_changed.connect(func(current: float, maximum: float) -> void:
			_boss_bar.max_value = maximum
			_boss_bar.value = current)
		boss.boss_defeated.connect(func() -> void:
			_boss_active = false
			_boss_panel.visible = false
			show_toast("The Demon King has fallen!"))


func _on_mode_changed(new_mode: int) -> void:
	_mode_label.text = "Chill Mode" if new_mode == GameState.PlayMode.CHILL else "Mission Mode"
	_gold_label.visible = new_mode != GameState.PlayMode.CHILL
	show_toast(GameState.mode_name())


func _on_dialogue_line(speaker: String, line: String, _index: int, _total: int) -> void:
	AudioManager.play_sfx("dialogue_blip", -9.0)
	_dialogue_panel.visible = true
	_prompt_label.visible = false
	_status_label.visible = false
	_dialogue_speaker.text = speaker
	_dialogue_line.text = line


func _on_dialogue_ended() -> void:
	_dialogue_panel.visible = false
	_prompt_label.visible = true
	_status_label.visible = true


func _build_gold_label() -> void:
	_gold_label = Label.new()
	_gold_label.add_theme_font_size_override("font_size", 20)
	_gold_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	_gold_label.position = Vector2(20, 122)
	_gold_label.size = Vector2(130, 30)
	_gold_label.text = "Gold: %d" % QuestManager.gold
	add_child(_gold_label)


## Mission board: main quest + optional side missions with
## Accept / Track buttons. Opening pauses the world; closing
## resumes. Nothing here is ever forced — Chill Mode stays free.
func _build_mission_board() -> void:
	_board_panel = PanelContainer.new()
	_board_panel.set_anchors_preset(Control.PRESET_CENTER)
	_board_panel.position = Vector2(-380, -300)
	_board_panel.size = Vector2(760, 600)
	_board_panel.visible = false
	add_child(_board_panel)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 22)
	_board_panel.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	margin.add_child(vbox)
	var title := Label.new()
	title.text = "Mission Board  —  do missions, or just chill"
	title.add_theme_font_size_override("font_size", 28)
	vbox.add_child(title)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(700, 430)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)
	_board_rows = VBoxContainer.new()
	_board_rows.add_theme_constant_override("separation", 8)
	_board_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_board_rows)
	var close_button := Button.new()
	close_button.text = "Close" if TouchControls.is_touch_platform() \
		else "Close  (M)"
	close_button.custom_minimum_size = Vector2(0, 56)
	close_button.add_theme_font_size_override("font_size", 24)
	close_button.pressed.connect(close_mission_board)
	vbox.add_child(close_button)


func open_mission_board() -> void:
	AudioManager.play_sfx("board_open", -7.0)
	_refresh_board()
	_board_panel.visible = true
	get_tree().paused = true
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close_mission_board() -> void:
	_board_panel.visible = false
	get_tree().paused = false
	if not TouchControls.is_touch_platform():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func is_board_open() -> bool:
	return _board_panel.visible


func _refresh_board() -> void:
	for child in _board_rows.get_children():
		_board_rows.remove_child(child)
		child.queue_free()
	_add_board_row(QuestManager.active_quest_id, true)
	for quest_id in QuestManager.side_mission_ids():
		_add_board_row(quest_id, false)


func _add_board_row(quest_id: String, is_main: bool) -> void:
	if quest_id == "":
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_board_rows.add_child(row)
	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(text_box)
	var title := Label.new()
	title.text = ("★ " if is_main else "") + QuestManager.get_title(quest_id) \
		+ "   (+%d gold)" % QuestManager.get_reward_gold(quest_id)
	title.add_theme_font_size_override("font_size", 23)
	text_box.add_child(title)
	var objective := Label.new()
	objective.text = QuestManager.get_objective(quest_id)
	objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective.modulate = Color(1, 1, 1, 0.75)
	text_box.add_child(objective)
	var button := Button.new()
	button.custom_minimum_size = Vector2(150, 58)
	button.add_theme_font_size_override("font_size", 22)
	if QuestManager.is_completed(quest_id):
		button.text = "Done ✓"
		button.disabled = true
	elif QuestManager.is_active(quest_id):
		if QuestManager.tracked_quest_id == quest_id:
			button.text = "Tracking"
			button.disabled = true
		else:
			button.text = "Track"
			button.pressed.connect(func() -> void:
				QuestManager.track_quest(quest_id)
				_refresh_board())
	else:
		button.text = "Accept"
		button.pressed.connect(func() -> void:
			QuestManager.accept_mission(quest_id)
			_refresh_board())
	row.add_child(button)


func _build_compass_and_level() -> void:
	_compass_label = MenuStyle.make_label("", 21, Color(1, 0.94, 0.8))
	_compass_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_compass_label.position = Vector2(-300, 112)
	_compass_label.size = Vector2(600, 32)
	_compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_compass_label)
	_level_label = MenuStyle.make_label("", 19, MenuStyle.GOLD)
	_level_label.position = Vector2(20, 150)
	add_child(_level_label)
	_xp_bar = _bar(Color(0.62, 0.42, 0.95))
	_xp_bar.position = Vector2(20, 176)
	_xp_bar.custom_minimum_size = Vector2(240, 10)
	_xp_bar.size = Vector2(240, 10)
	add_child(_xp_bar)
	_status_label = MenuStyle.make_label("", 15)
	_status_label.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_status_label.position = Vector2(-140, -42)
	_status_label.size = Vector2(280, 24)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_status_label)
	_zone_label = MenuStyle.make_label("", 18, Color(0.75, 1.0, 0.8))
	_zone_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_zone_label.position = Vector2(-300, 148)
	_zone_label.size = Vector2(600, 28)
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_zone_label)


func _refresh_level() -> void:
	if _level_label == null:
		return
	_level_label.text = "Level %d" % ProgressManager.level
	_xp_bar.max_value = ProgressManager.xp_for_next_level()
	_xp_bar.value = ProgressManager.xp


## Compass strip + objective direction/distance. Hidden objective
## part in Chill Mode (no mission UI while chilling).
func _update_compass_and_status() -> void:
	var player := get_tree().get_first_node_in_group("player")
	if player == null:
		return
	var yaw: float = player.rotation.y
	if player.has_method("is_tpp") and player.is_tpp():
		yaw = player.get("_cam_yaw")
	# Facing -Z is north (toward capital/fortress).
	var heading := fposmod(rad_to_deg(-yaw), 360.0)
	var points := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	var point: String = points[int(round(heading / 45.0)) % 8]
	var text := "◆ %s" % point
	var quest_id := QuestManager.tracked_quest_id
	if not GameState.is_chill() and quest_id != "" \
			and QuestManager.is_active(quest_id):
		var target := QuestManager.get_marker_position(quest_id)
		if target != Vector3.ZERO:
			var to_target: Vector3 = target - player.global_position
			to_target.y = 0.0
			var distance := to_target.length()
			var bearing := fposmod(rad_to_deg(atan2(to_target.x, -to_target.z)), 360.0)
			var relative := fposmod(bearing - heading + 540.0, 360.0) - 180.0
			var arrow := "⬆"
			if relative > 22.5 and relative <= 67.5:
				arrow = "⬈"
			elif relative > 67.5 and relative <= 112.5:
				arrow = "➡"
			elif relative > 112.5:
				arrow = "⬇"
			elif relative < -22.5 and relative >= -67.5:
				arrow = "⬉"
			elif relative < -67.5 and relative >= -112.5:
				arrow = "⬅"
			elif relative < -112.5:
				arrow = "⬇"
			text += "    %s %s · %dm" % [arrow,
				QuestManager.get_title(quest_id), int(round(distance))]
	_compass_label.text = text
	var zone := ProgressManager.safe_zone_at(player.global_position)
	var zone_id := String(zone.get("id", "wilds")) \
		if not zone.is_empty() else "wilds"
	# Hysteresis: boundary flicker at a gate must not flip the
	# label every check; require 2 agreeing checks (~1 s).
	if _zone_displayed_id == "" or zone_id == _zone_displayed_id:
		_zone_displayed_id = zone_id
		_zone_pending_count = 0
	elif zone_id == _zone_pending_id:
		_zone_pending_count += 1
		if _zone_pending_count >= 2:
			_zone_displayed_id = zone_id
			_zone_pending_count = 0
	else:
		_zone_pending_id = zone_id
		_zone_pending_count = 1
	if _zone_displayed_id == "wilds":
		_zone_label.visible = false # banner toast covers danger
	else:
		_zone_label.visible = true
		for z in ProgressManager.SAFE_ZONES:
			if String(z["id"]) == _zone_displayed_id:
				_zone_label.text = "" + String(z["name"])
	var power_id := String(player.get("selected_power"))
	var power_text := "No power yet — level up / explore"
	if ProgressManager.is_power_unlocked(power_id):
		var cooldown: float = player.power_cooldown_left(power_id)
		power_text = "%s %s%s" % [ProgressManager.POWERS[power_id]["icon"],
			ProgressManager.POWERS[power_id]["name"],
			"" if cooldown <= 0.0 else " (%ds)" % int(ceil(cooldown))]
	# v0.3.5 declutter: potion/power live on their touch buttons;
	# bottom status is just the equipped weapon, small and clean.
	_status_label.text = String(ProgressManager.weapon()["name"])


## Boss bar only while actually in the arena (bug fix): leaving or
## respawning in the village hides/reset it.
func _update_boss_bar_visibility() -> void:
	var boss := get_tree().get_first_node_in_group("boss")
	var player := get_tree().get_first_node_in_group("player")
	if boss == null or player == null or boss.get("is_defeated"):
		_boss_active = false
		_boss_panel.visible = false
		return
	var dist: float = player.global_position.distance_to(
		boss.global_position)
	if dist > 38.0:
		# Leaving the arena hides AND resets the bar; walking
		# back in (fight still active) shows it again.
		if _boss_panel.visible:
			_boss_panel.visible = false
			_boss_bar.value = _boss_bar.max_value
	elif _boss_active and dist <= 34.0:
		_boss_panel.visible = true
