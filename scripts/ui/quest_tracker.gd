class_name QuestTracker
extends PanelContainer
## QuestTracker — shows the active quest; hidden entirely in Chill Mode.

var _title_label: Label
var _objective_label: Label


func _ready() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)
	var vbox := VBoxContainer.new()
	margin.add_child(vbox)
	_title_label = Label.new()
	_title_label.add_theme_font_size_override("font_size", 22)
	vbox.add_child(_title_label)
	_objective_label = Label.new()
	_objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_objective_label)
	QuestManager.quest_started.connect(_on_quest_changed)
	QuestManager.quest_completed.connect(_on_quest_changed)
	QuestManager.objective_changed.connect(_on_objective_changed)
	QuestManager.tracked_changed.connect(_on_quest_changed)
	QuestManager.progress_changed.connect(func(_id: String, _p: int, _t: int) -> void:
		_refresh())
	GameState.mode_changed.connect(_on_mode_changed)
	_refresh()


func _on_quest_changed(_quest_id: String) -> void:
	_refresh()


func _on_objective_changed(_quest_id: String, _objective: String) -> void:
	_refresh()


func _on_mode_changed(_new_mode: int) -> void:
	_refresh()


func _refresh() -> void:
	var quest_id := QuestManager.tracked_quest_id
	# The Chill Mode promise: no quest UI at all.
	visible = not GameState.is_chill() and quest_id != "" and QuestManager.is_active(quest_id)
	if quest_id == "":
		return
	_title_label.text = QuestManager.get_title(quest_id)
	_objective_label.text = QuestManager.get_objective(quest_id)
