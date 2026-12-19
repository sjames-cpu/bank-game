extends Node
class_name SecurityEntryDay

## The security entry into a Teller day (Teller Step 1a, step 3): a
## security-entry scene outside (SecurityEntryScenes), then the room fades in
## with the player just inside the door, free to move and clock in, while
## today's desk staff (the same people as in the lot) walk in from the door
## to their desks (StaffWalkIn). Skipping the scene (Esc) still leads into
## the fade and the walk-in.
##
## **At the start of every Teller day** (Role Selection session 3, Teller
## Step 1a step 4): SlotDayController.day_started(role), connected by
## SlotWiring, calls start_for_day(), which plays the scene
## SecurityEntryPicker picks for the career day and then the walk-in, before
## the player can clock in. The picker (option A) is a pure function of the
## career day: the full normal scene on days 1 to 3, the short one from
## TellerConfig.SECURITY_SHORT_FROM_DAY (4); no roll and nothing saved (the
## unusual scenes of session 4 slot in there). Only for the Teller (a Loan
## Officer or Branch Manager day, and a day with no role, play nothing), once
## per business day, and only while `enabled` (true in the game; room_suite.gd
## turns it off for every room test, like the role select, and
## security_entry_start_test.gd turns it back on).
## It starts in the same call as the pick or the next-day button, so the
## opaque outdoor stage is on top from the first frame and the room is never
## seen between them; if another scene is still playing (a first-day scene) it
## waits for it. The scene holds the slot (Cutscenes) and the day's Opening
## still waits for the clock-in afterwards. Nothing is saved or scored.
##
## F6 (DebugKeys.TELLER_2, debug builds only) plays it for testing, each press
## the next scene in SecurityEntryScenes.ALL (normal, short, round again),
## like F5's preview; refused while the game is paused, a cutscene plays, or
## a walk-in from it is still going. Unlike F5 it does move people: the
## player to the door and the staff to their desks.
##
## Made by TellerDeskController.setup(). A pausable node, so F6 isn't heard
## while something has the game paused.

## A sequence's scene has ended and its walk-in has begun.
signal sequence_started_walk_in(scene: StringName, result: Dictionary)

## Whether a Teller day's start plays it (the game: true; room tests: false
## unless a test is about it). F6 doesn't read it.
static var enabled: bool = true

var room: TellerRoom
## The business day it last played for (-1: none), so a day plays it once.
var _played_day: int = -1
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

## The day has started with `role` as today's (SlotDayController.day_started).
## Plays the entry on a Teller day, once. Starts at once (no frame between the
## pick and the cutscene) unless another scene is playing, which it waits for.
func start_for_day(role: PlayerShift.Role) -> void:
	if not enabled or role != PlayerShift.Role.TELLER or _played_day == GameClock.day or is_running():
		return
	_played_day = GameClock.day
	var scene := SecurityEntryPicker.scene_for_day(GameClock.day)
	playing = scene
	_play_after_others(scene)

func _play_after_others(scene: StringName) -> void:
	while Cutscenes.is_playing():
		await Cutscenes.finished
	await _play(scene)

func _play(scene: StringName) -> void:
	var result: Dictionary = await SecurityEntryScenes.play(scene)
	playing = &""
	if not is_inside_tree():
		return
	walk_in = StaffWalkIn.start(room, SecurityEntryScenes.desk_staff_slots())
	sequence_started_walk_in.emit(scene, result)
