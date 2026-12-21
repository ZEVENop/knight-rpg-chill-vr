extends Node
## DialogueManager — line-by-line dialogue with signals for the HUD.
## While dialogue runs, GameState locks the Mission/Chill toggle.

signal dialogue_started(speaker: String)
signal line_changed(speaker: String, line: String, index: int, total: int)
signal dialogue_ended

var _lines: Array[String] = []
var _speaker: String = ""
var _index: int = 0
var is_active: bool = false


func start_dialogue(speaker: String, lines: Array) -> void:
	if is_active or lines.is_empty():
		return
	_speaker = GameState.format_text(speaker)
	_lines.clear()
	for line in lines:
		_lines.append(GameState.format_text(String(line)))
	_index = 0
	is_active = true
	GameState.dialogue_active = true
	dialogue_started.emit(_speaker)
	line_changed.emit(_speaker, _lines[0], 0, _lines.size())


## Advance to the next line, or end the dialogue after the last one.
func advance() -> void:
	if not is_active:
		return
	_index += 1
	if _index >= _lines.size():
		end_dialogue()
	else:
		line_changed.emit(_speaker, _lines[_index], _index, _lines.size())


func end_dialogue() -> void:
	if not is_active:
		return
	is_active = false
	GameState.dialogue_active = false
	dialogue_ended.emit()
