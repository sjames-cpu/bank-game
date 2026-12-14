extends Node
class_name SecurityEntryPreview

## The F5 debug preview (DebugKeys.TELLER_1, debug builds only): each press
## plays the next security-entry scene (SecurityEntryScenes.ALL, in order,
## then round again). Preview only: it changes nothing about the day, the
## slot, customers, Score or saves. The scene holds and releases the slot
## the way every cutscene does (Cutscenes).
##
## Added by TellerDeskController.setup(), so the room's own code is
## unchanged. A pausable node: while a screen, letter, card or cutscene has
## the game paused, F5 isn't heard.

## A preview scene has ended.
signal preview_finished(scene: StringName, result: Dictionary)

var room: TellerRoom
## The scene the next F5 plays (an index into SecurityEntryScenes.ALL).
var next_index: int = 0
## The scene playing now (empty when none).
var playing: StringName = &""

func _unhandled_input(event: InputEvent) -> void:
	if not room.debug_cheats_enabled:
		return
	if event.is_action_pressed(DebugKeys.TELLER_1) and not event.is_echo():
		get_viewport().set_input_as_handled()
		play_next()

## Starts the next scene in the cycle. False (and nothing happens) when the
## game is paused or a cutscene is already playing.
func play_next() -> bool:
	if playing != &"" or Cutscenes.is_playing() or get_tree().paused:
		return false
	var scene: StringName = SecurityEntryScenes.ALL[next_index]
	next_index = (next_index + 1) % SecurityEntryScenes.ALL.size()
	playing = scene
	_play(scene)
	return true

func _play(scene: StringName) -> void:
	var result: Dictionary = await SecurityEntryScenes.play(scene)
	playing = &""
	preview_finished.emit(scene, result)
