extends Node
class_name SecurityEntryDay

## The security entry into a Teller day (Teller Step 1a, step 3): a
## security-entry scene outside (SecurityEntryScenes), then the room fades in
## with the player just inside the door, free to move and clock in, while
## today's desk staff (the same people as in the lot) walk in from the door
## to their desks (StaffWalkIn). Skipping the scene (Esc) still leads into
## the fade and the walk-in.
##
## Nothing plays it at the start of a day yet (step 4). F6 (DebugKeys.TELLER_2,
## debug builds only) plays it for testing, each press the next scene in
## SecurityEntryScenes.ALL (normal, short, round again), like F5's preview;
## refused while the game is paused, a cutscene plays, or a walk-in from it is
## still going. Unlike F5 it does move people: the player to the door and the
## staff to their desks.
##
## Made by TellerDeskController.setup(). A pausable node, so F6 isn't heard
## while something has the game paused.

## A sequence's scene has ended and its walk-in has begun.
signal sequence_started_walk_in(scene: StringName, result: Dictionary)

var room: TellerRoom
## The scene the next F6 plays (an index into SecurityEntryScenes.ALL).
var next_index: int = 0
## The scene playing now (empty when none).
var playing: StringName = &""
## The walk-in under way (null when none).
var walk_in: StaffWalkIn = null

func _unhandled_input(event: InputEvent) -> void:
	if not room.debug_cheats_enabled:
		return
	if event.is_action_pressed(DebugKeys.TELLER_2) and not event.is_echo():
		get_viewport().set_input_as_handled()
		play_next()

## Whether a sequence is under way (its scene or its walk-in).
func is_running() -> bool:
	return playing != &"" or is_instance_valid(walk_in)

## Plays the next scene in the cycle and its walk-in. False (and nothing
## happens) when the game is paused, a cutscene is playing or a sequence is
## already under way.
func play_next() -> bool:
	if is_running() or Cutscenes.is_playing() or get_tree().paused:
		return false
	var scene: StringName = SecurityEntryScenes.ALL[next_index]
	next_index = (next_index + 1) % SecurityEntryScenes.ALL.size()
	playing = scene
	_play(scene)
	return true

func _play(scene: StringName) -> void:
	var result: Dictionary = await SecurityEntryScenes.play(scene)
	playing = &""
	if not is_inside_tree():
		return
	walk_in = StaffWalkIn.start(room, SecurityEntryScenes.desk_staff_slots())
	sequence_started_walk_in.emit(scene, result)
