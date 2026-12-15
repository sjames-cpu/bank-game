extends Node
class_name WalkProof

## PROOF (Teller Step 1a, approach B): can characters walk on a stage while
## the game is paused? F6 (DebugKeys.TELLER_2, debug builds only) pauses the
## game, holds the slot and shows ProofStage over the room. Then:
##   fade in -> Maria walks up to the door, stops and idles -> walks back
##   down -> the player's stand-in walks right, then left -> fade out
## and the stage goes, the hold is released and the game unpauses. Nothing
## in the room changes: it stays paused throughout (so the player can't
## move, and customers' patience and the staff stand still).
##
## Esc (Cutscenes.SKIP_ACTION) asks "Skip this scene?": Yes ends it at once,
## cleanly, No carries on where it was.
##
## Added by TellerDeskController.setup(), like the F5 preview. One clock:
## _process() calls advance(delta), which steps the sequence and the
## walking; tests set `manual` and step it themselves.
##
## TEMPORARY: the "Skip this scene?" box is borrowed from the shared
## cutscene screen (a CutsceneView of our own, only its Yes/No box shown),
## with no change to shared code. In step 2 all of this moves into the
## shared Cutscenes player and this borrowing goes.

signal proof_finished(skipped: bool)

const HOLD_REASON: StringName = &"walk_proof"
const MARIA_LOOK: String = "staff_10"
const STAND_IN_FRAMES: String = "res://assets/sprites/player_frames.tres"
const MARIA_START := Vector2(40, 100)
const STAND_IN_START := Vector2(-40, 100)
## The stand-in's sideways steps: right, then left past where they began.
const STAND_IN_STEPS: Array[Vector2] = [Vector2(20, 100), Vector2(-80, 100)]
## How long Maria stands at the door before walking back.
const IDLE_AT_DOOR_SECONDS: float = 1.0

var room: TellerRoom
## Tests step the proof by hand (advance()) instead of _process().
var manual: bool = false
var stage: ProofStage = null
var maria: StageActor = null
var stand_in: StageActor = null
## TEMPORARY: the borrowed shared cutscene screen, for its skip box only.
var skip_view: CutsceneView = null
## The steps, built at start(); `step_index` is the one running.
var steps: Array[Dictionary] = []
var step_index: int = -1

var _elapsed: float = 0.0
var _confirming: bool = false
var _paused_by_self: bool = false
var _holding: bool = false

func _ready() -> void:
	# The proof runs while the game is paused, so this node keeps
	# processing then; F6 checks for a paused game itself.
	process_mode = Node.PROCESS_MODE_ALWAYS

func _exit_tree() -> void:
	if is_playing():
		_finish(true)

func is_playing() -> bool:
	return stage != null

func is_confirming_skip() -> bool:
	return _confirming

func _unhandled_input(event: InputEvent) -> void:
	if not room.debug_cheats_enabled:
		return
	if event.is_action_pressed(DebugKeys.TELLER_2) and not event.is_echo():
		if start():
			get_viewport().set_input_as_handled()

## Esc while it plays: ask, or answer No if already asking (like Cutscenes).
func _input(event: InputEvent) -> void:
	if not is_playing():
		return
	if event.is_action_pressed(Cutscenes.SKIP_ACTION) and not event.is_echo():
		if _confirming:
			answer_skip(false)
		else:
			request_skip()
		get_viewport().set_input_as_handled()

## Starts the proof. False (and nothing happens) while the game is paused,
## a cutscene is playing or the proof already is.
func start() -> bool:
	if is_playing() or Cutscenes.is_playing() or get_tree().paused:
		return false
	_paused_by_self = true
	get_tree().paused = true
	_holding = DayFlow.is_running() and DayFlow.hold(HOLD_REASON)
	stage = ProofStage.new()
	stage.name = "WalkProofStage"
	add_child(stage)
	maria = StageActor.make(StaffLooks.frames_for(MARIA_LOOK), MARIA_START)
	maria.name = "Maria"
	stage.add_actor(maria)
	stand_in = StageActor.make(load(STAND_IN_FRAMES) as SpriteFrames, STAND_IN_START)
	stand_in.name = "StandIn"
	stage.add_actor(stand_in)
	skip_view = CutsceneView.new()
	skip_view.name = "SkipBox"
	add_child(skip_view)
	skip_view.skip_answered.connect(answer_skip)
	steps = [
		{"type": "fade", "to": 0.0, "seconds": TellerConfig.SCENE_FADE_IN_SECONDS},
		{"type": "walk", "actor": maria, "points": [ProofStage.DOOR_SPOT]},
		{"type": "wait", "seconds": IDLE_AT_DOOR_SECONDS},
		{"type": "walk", "actor": maria, "points": [MARIA_START]},
		{"type": "walk", "actor": stand_in, "points": STAND_IN_STEPS},
		{"type": "fade", "to": 1.0, "seconds": TellerConfig.SCENE_FADE_OUT_SECONDS},
	]
	_confirming = false
	step_index = -1
	_next_step()
	return true

func current_type() -> String:
	if not is_playing() or step_index < 0 or step_index >= steps.size():
		return ""
	return str(steps[step_index]["type"])

func _process(delta: float) -> void:
	if not manual:
		advance(delta)

## Steps the proof `delta` seconds (nothing while asking about a skip).
func advance(delta: float) -> void:
	if not is_playing() or _confirming:
		return
	var step := steps[step_index]
	match str(step["type"]):
		"fade":
			_elapsed += delta
			var seconds: float = step["seconds"]
			var done := 1.0 if seconds <= 0.0 else clampf(_elapsed / seconds, 0.0, 1.0)
			var target: float = step["to"]
			stage.set_fade(lerpf(1.0 - target, target, done))
			if done >= 1.0:
				_next_step()
		"walk":
			var actor: StageActor = step["actor"]
			actor.advance(delta)
			if not actor.is_walking():
				_next_step()
		"wait":
			_elapsed += delta
			var wait_seconds: float = step["seconds"]
			if _elapsed >= wait_seconds:
				_next_step()

func _next_step() -> void:
	step_index += 1
	_elapsed = 0.0
	if step_index >= steps.size():
		_finish(false)
		return
	var step := steps[step_index]
	if str(step["type"]) == "walk":
		var actor: StageActor = step["actor"]
		var points: Array[Vector2] = []
		for point: Vector2 in step["points"]:
			points.append(point)
		actor.walk_route(points)

## Esc: asks "Skip this scene?" (the proof waits meanwhile).
func request_skip() -> void:
	if is_playing() and not _confirming:
		_confirming = true
		skip_view.show_skip_confirm(Cutscenes.SKIP_CONFIRM_TEXT)

## Yes ends the proof at once; No carries on where it was.
func answer_skip(yes: bool) -> void:
	if not is_playing() or not _confirming:
		return
	_confirming = false
	skip_view.hide_skip_confirm()
	if yes:
		_finish(true)

## The one way out, whatever ended it: the stage and the borrowed box go, the
## hold is released and the game unpaused.
func _finish(skipped: bool) -> void:
	if is_instance_valid(stage):
		stage.queue_free()
	if is_instance_valid(skip_view):
		skip_view.queue_free()
	stage = null
	skip_view = null
	maria = null
	stand_in = null
	steps = []
	step_index = -1
	_confirming = false
	if _holding:
		_holding = false
		if DayFlow.is_running():
			DayFlow.release(HOLD_REASON)
	if _paused_by_self:
		_paused_by_self = false
		if is_inside_tree():
			get_tree().paused = false
	proof_finished.emit(skipped)
