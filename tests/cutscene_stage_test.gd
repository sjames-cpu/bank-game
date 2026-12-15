extends "res://tests/support/shared/room_suite.gd"

## Stage scenes in the shared cutscene player (Cutscenes, CutsceneScene,
## CutsceneStage, CutsceneActor, CutsceneProp): the check reports every
## stage problem with the file and step; a stage scene plays in-world over
## the paused game, starting on black; actors walk (several at once),
## stop exactly on their points, go in and come out of the door, breathe on
## the player's own clock and follow the cast; props change state; the room
## stays untouched; the slot is held and released on every ending. Stepped
## by hand (Cutscenes.manual) so every check is exact.

const STAGE := "res://tests/data/cutscenes/test_stage.tscn"
const ACTORS := "[{\"id\": \"a\", \"look\": \"staff_10\", \"at\": \"start\"}, {\"id\": \"b\", \"look\": \"player\", \"at\": \"right\"}]"
## How long a real-time check may wait (a cap, never a fixed delay).
const REAL_TIME_LIMIT_MSEC: int = 5000

func after_test() -> void:
	Cutscenes.stop()
	Cutscenes.manual = false
	await super.after_test()

## A stage scene's JSON with these steps (and actors).
func stage_json(steps: String, actors: String = ACTORS, extra: String = "") -> String:
	return "{\"stage\": \"%s\", %s\"actors\": %s, \"steps\": [%s]}" % [STAGE, extra, actors, steps]

func error_of(text: String) -> String:
	var scene := CutsceneScene.parse(text, "x.json")
	assert_int(scene.errors.size()).override_failure_message("expected one error, got: %s" % ", ".join(scene.errors)).is_equal(1)
	return scene.errors[0] if not scene.errors.is_empty() else ""

## Starts a stage scene stepped by hand.
func start_stage(steps: String, options: Dictionary = {}, actors: String = ACTORS) -> void:
	var scene := CutsceneScene.parse(stage_json(steps, actors), "x.json")
	assert_array(Array(scene.errors)).is_empty()
	Cutscenes.manual = true
	assert_bool(Cutscenes.start(scene, options)).is_true()

## Steps the player by hand until the step on screen is `index` (or the
## scene ends, for -1).
func step_until(index: int, delta: float = 0.05) -> void:
	for i in 5000:
		if Cutscenes.current_index() == index:
			return
		Cutscenes.step_time(delta)
	fail("never reached step %d (on %d)" % [index, Cutscenes.current_index()])

func point(point_name: String) -> Vector2:
	return Cutscenes.stage.point(point_name)

func actor(actor_id: String) -> CutsceneActor:
	return Cutscenes.actors[actor_id]

## Every character in the room, by path: where it stands.
func room_positions() -> Dictionary:
	var positions := {}
	for node in room.find_children("*", "CharacterBody2D", true, false):
		var body := node as CharacterBody2D
		positions[str(room.get_path_to(body))] = body.global_position
	return positions

func snapshot() -> Dictionary:
	var save_text := ""
	if FileAccess.file_exists(TEST_SAVE_PATH):
		save_text = FileAccess.get_file_as_string(TEST_SAVE_PATH)
	return {
		"positions": room_positions(),
		"score": ScoreManager.total_score,
		"reputation": ReputationManager.reputation,
		"xp": XPManager.total_xp,
		"day": GameClock.day,
		"minutes": GameClock.minutes,
		"slot": DayFlow.current_slot().id,
		"waiting": room.customer_queue.queue.size(),
		"save": save_text,
	}

# --- the check -----------------------------------------------------------------------

func test_a_good_stage_scene_reads_as_written() -> void:
	var scene := CutsceneScene.parse(stage_json("{\"walk\": \"a\", \"to\": \"left\", \"wait\": false}, {\"wait_for\": \"everyone\"}"), "x.json")
	assert_array(Array(scene.errors)).is_empty()
	assert_bool(scene.has_stage()).is_true()
	assert_str(scene.stage_path).is_equal(STAGE)
	assert_float(scene.walk_speed).is_equal(CutsceneScene.DEFAULT_WALK_SPEED)
	assert_array(Array(scene.actor_ids())).is_equal(["a", "b"])
	assert_str(str(scene.steps[0]["type"])).is_equal("walk")
	assert_array(scene.steps[0]["to"]).is_equal(["left"])
	assert_bool(scene.steps[0]["wait"]).is_false()
	var fast := CutsceneScene.parse(stage_json("{\"wait\": 1}", ACTORS, "\"walk_speed\": 120, "), "x.json")
	assert_float(fast.walk_speed).is_equal(120.0)

func test_still_picture_scenes_have_no_stage() -> void:
	var scene := CutsceneScene.load_file("res://tests/data/cutscenes/dummy.json")
	assert_bool(scene.is_valid()).is_true()
	assert_bool(scene.has_stage()).is_false()

func test_stage_problems_name_the_file() -> void:
	var actors_only := "[{\"id\": \"a\", \"look\": \"staff_10\", \"at\": \"start\"}]"
	assert_str(error_of("{\"stage\": \"res://nope.tscn\", \"actors\": %s, \"steps\": [{\"wait\": 1}]}" % actors_only)) \
		.is_equal("x.json: the stage \"res://nope.tscn\" doesn't exist")
	assert_str(error_of("{\"stage\": \"res://scenes/characters/staff_npc.tscn\", \"actors\": %s, \"steps\": [{\"wait\": 1}]}" % actors_only)) \
		.is_equal("x.json: the stage \"res://scenes/characters/staff_npc.tscn\" must use CutsceneStage (scripts/core/cutscene_stage.gd)")
	assert_str(error_of("{\"stage\": \"%s\", \"steps\": [{\"wait\": 1}]}" % STAGE)).starts_with("x.json: a stage scene needs \"actors\"")
	assert_str(error_of(stage_json("{\"wait\": 1}", "[{\"id\": \"a\", \"look\": \"staff_99\", \"at\": \"start\"}]"))) \
		.starts_with("x.json: the actor \"a\" has an unknown look \"staff_99\"")
	assert_str(error_of(stage_json("{\"wait\": 1}", "[{\"id\": \"a\", \"look\": \"staff_10\", \"at\": \"moon\"}]"))) \
		.is_equal("x.json: the actor \"a\" starts at an unknown point \"moon\"; the stage's points are start, left, right, up, door")
	assert_str(error_of(stage_json("{\"wait\": 1}", "[{\"id\": \"a\", \"look\": \"staff_10\", \"at\": \"start\"}, {\"id\": \"a\", \"look\": \"player\", \"at\": \"left\"}]"))) \
		.is_equal("x.json: the actor \"a\" is listed twice")
	assert_str(error_of(stage_json("{\"wait\": 1}", ACTORS, "\"walk_speed\": 0, "))) \
		.is_equal("x.json: \"walk_speed\" must be a number above 0 (stage pixels a second)")

func test_stage_step_problems_name_the_step() -> void:
	assert_str(error_of(stage_json("{\"walk\": \"a\", \"to\": \"nowhere\"}"))) \
		.is_equal("x.json: step 1: unknown point \"nowhere\"; the stage's points are start, left, right, up, door")
	assert_str(error_of(stage_json("{\"walk\": \"z\", \"to\": \"left\"}"))) \
		.is_equal("x.json: step 1: unknown actor \"z\"; the scene's actors are a, b")
	assert_str(error_of(stage_json("{\"go_in\": \"a\"}, {\"walk\": \"a\", \"to\": \"left\"}"))) \
		.is_equal("x.json: step 2: \"a\" has gone in, so can't \"walk\" (use \"come_out\" first)")
	assert_str(error_of(stage_json("{\"come_out\": \"a\", \"to\": \"left\"}"))) \
		.is_equal("x.json: step 1: \"a\" hasn't gone in, so can't come out")
	assert_str(error_of(stage_json("{\"prop\": \"sign\", \"state\": \"on\"}"))) \
		.is_equal("x.json: step 1: unknown prop \"sign\"; the stage's props are lamp")
	assert_str(error_of(stage_json("{\"prop\": \"lamp\", \"state\": \"dim\"}"))) \
		.is_equal("x.json: step 1: the prop \"lamp\" has no state \"dim\"; its states are off, on")
	assert_str(error_of(stage_json("{\"walk\": \"a\", \"to\": \"left\", \"wait\": \"no\"}"))) \
		.is_equal("x.json: step 1: has more than one step type (wait, walk); use one per step")
	assert_str(error_of(stage_json("{\"wait_for\": []}"))) \
		.is_equal("x.json: step 1: \"wait_for\" needs a list of actors, or \"everyone\"")
	assert_str(error_of(stage_json("{\"walk\": \"a\", \"to\": []}"))) \
		.is_equal("x.json: step 1: \"to\" needs at least one point")
	assert_str(error_of(stage_json("{\"show\": \"player\", \"side\": \"left\"}"))) \
		.is_equal("x.json: step 1: \"show\" isn't used in a stage scene: put characters on the stage with \"actors\"")
	assert_str(error_of(stage_json("{\"dance\": 1}"))) \
		.is_equal("x.json: step 1: unknown step type (keys: dance); use one of say, show, hide, fade, wait, choice, walk, go_in, come_out, wait_for, prop")

func test_stage_steps_need_a_stage() -> void:
	assert_str(error_of("{\"steps\": [{\"walk\": \"a\", \"to\": \"left\"}]}")) \
		.is_equal("x.json: step 1: \"walk\" only works in a scene with a \"stage\"")
	assert_str(error_of("{\"actors\": [], \"steps\": [{\"wait\": 1}]}")) \
		.is_equal("x.json: \"actors\" only works in a scene with a \"stage\"")

# --- playing -------------------------------------------------------------------------

func test_a_stage_scene_starts_on_black_with_everyone_at_their_points() -> void:
	start_stage("{\"fade\": \"in\", \"seconds\": 1.0}")
	assert_bool(get_tree().paused).is_true()
	assert_bool(DayFlow.is_held()).is_true()
	assert_object(Cutscenes.view.stage).is_same(Cutscenes.stage)
	assert_float(Cutscenes.view.fade_alpha()).is_equal(1.0)
	assert_vector(actor("a").position).is_equal(point("start"))
	assert_vector(actor("b").position).is_equal(point("right"))
	assert_object(Cutscenes.stage.get_node_or_null(CutsceneStage.CAMERA_NODE)).is_not_null()
	Cutscenes.step_time(0.5)
	assert_float(Cutscenes.view.fade_alpha()).is_equal_approx(0.5, 0.001)

func test_a_still_picture_scene_makes_no_stage() -> void:
	assert_bool(Cutscenes.start(CutsceneScene.load_file("res://tests/data/cutscenes/dummy.json"))).is_true()
	assert_object(Cutscenes.view.stage_viewport).is_null()
	assert_object(Cutscenes.stage).is_null()
	assert_float(Cutscenes.view.fade_alpha()).is_equal(0.0)

func test_the_stage_fills_the_window() -> void:
	start_stage("{\"wait\": 1}")
	await get_tree().process_frame
	var container := Cutscenes.view.stage_viewport.get_parent() as SubViewportContainer
	assert_vector(container.get_global_rect().size).is_equal(get_viewport().get_visible_rect().size)
	assert_vector(Vector2(Cutscenes.view.stage_viewport.size)).is_equal(get_viewport().get_visible_rect().size / CutsceneView.STAGE_SCALE)

func test_the_stage_lines_up_with_the_design_height() -> void:
	start_stage("{\"say\": \"Hello.\"}")
	await get_tree().process_frame
	var window := get_viewport().get_visible_rect().size
	var design_height: float = ProjectSettings.get_setting("display/window/size/viewport_height", 648)
	var camera := Cutscenes.stage.get_node(CutsceneStage.CAMERA_NODE) as Camera2D
	assert_float(camera.offset.y).is_equal((window.y - minf(window.y, design_height)) / 2.0 / CutsceneView.STAGE_SCALE)
	# The stage's (0, 0) is drawn at the centre of the design height.
	var on_screen := Cutscenes.view.stage_viewport.get_canvas_transform() * Vector2.ZERO * float(CutsceneView.STAGE_SCALE)
	assert_vector(on_screen).is_equal_approx(Vector2(window.x / 2.0, minf(window.y, design_height) / 2.0), Vector2(1, 1))

func test_a_walk_stops_exactly_on_its_points_and_the_scene_waits_for_it() -> void:
	# start -> right (walking right), then back past start to left (walking left).
	start_stage("{\"walk\": \"a\", \"to\": [\"right\", \"left\"]}, {\"wait\": 1}")
	assert_str(Cutscenes.current_type()).is_equal("walk")
	Cutscenes.step_time(0.1)
	assert_str(actor("a").sprite.animation).is_equal("walk_side")
	assert_bool(actor("a").sprite.flip_h).is_false()
	step_until(1, 0.3)
	assert_vector(actor("a").position).is_equal(point("left"))
	assert_str(actor("a").sprite.animation).is_equal("idle_side")
	assert_bool(actor("a").sprite.flip_h).is_true()

func test_several_walk_at_once_and_wait_for_waits_for_the_last() -> void:
	start_stage("{\"walk\": \"a\", \"to\": \"left\", \"wait\": false}, {\"walk\": \"b\", \"to\": \"up\", \"wait\": false}, {\"wait_for\": [\"a\", \"b\"]}, {\"wait\": 1}")
	assert_int(Cutscenes.current_index()).is_equal(2)
	assert_bool(actor("a").is_walking()).is_true()
	assert_bool(actor("b").is_walking()).is_true()
	# a has 40 px to go, b about 134: a arrives first and the scene still waits.
	for i in 20:
		Cutscenes.step_time(0.05)
	assert_bool(actor("a").is_walking()).is_false()
	assert_bool(actor("b").is_walking()).is_true()
	assert_int(Cutscenes.current_index()).is_equal(2)
	step_until(3)
	assert_vector(actor("a").position).is_equal(point("left"))
	assert_vector(actor("b").position).is_equal(point("up"))

func test_actors_keep_walking_while_a_line_shows() -> void:
	start_stage("{\"walk\": \"a\", \"to\": \"left\", \"wait\": false}, {\"say\": \"Hello.\", \"speaker\": \"A\"}")
	assert_str(Cutscenes.current_type()).is_equal("say")
	var from := actor("a").position
	Cutscenes.step_time(0.1)
	assert_vector(actor("a").position).is_not_equal(from)
	assert_str(Cutscenes.view.line_label.text).is_equal("Hello.")

func test_going_in_and_coming_out_of_the_door() -> void:
	start_stage("{\"go_in\": \"a\", \"via\": [\"up\"]}, {\"wait\": 1}, {\"come_out\": \"a\", \"to\": \"right\"}, {\"wait\": 1}")
	step_until(1)
	assert_bool(actor("a").gone).is_true()
	assert_bool(actor("a").visible).is_false()
	assert_vector(actor("a").position).is_equal(point("door"))
	step_until(2)
	assert_bool(actor("a").gone).is_false()
	assert_bool(actor("a").visible).is_true()
	step_until(3)
	assert_vector(actor("a").position).is_equal(point("right"))

func test_a_prop_changes_state() -> void:
	start_stage("{\"prop\": \"Lamp\", \"state\": \"ON\"}, {\"wait\": 1}")
	var lamp := Cutscenes.stage.get_prop("lamp")
	assert_str(lamp.state).is_equal("on")
	assert_bool((lamp.get_node("On") as CanvasItem).visible).is_true()
	assert_bool((lamp.get_node("Off") as CanvasItem).visible).is_false()

func test_the_walk_animation_follows_each_direction() -> void:
	var character := CutsceneActor.make("t", CutsceneScene.frames_for("staff_10"), Vector2.ZERO)
	add_child(character)
	var cases := [
		[Vector2(0, -50), "walk_up", false],
		[Vector2(0, 50), "walk_down", false],
		[Vector2(50, 0), "walk_side", false],
		[Vector2(-50, 0), "walk_side", true],
		[Vector2(40, -10), "walk_side", false],
		[Vector2(-10, 40), "walk_down", false],
	]
	for case: Array in cases:
		character.position = Vector2.ZERO
		var route: Array[Vector2] = [case[0]]
		character.walk_route(route)
		character.step(0.05, 0.0, false)
		assert_str(character.sprite.animation).is_equal(case[1])
		assert_bool(character.sprite.flip_h).is_equal(case[2])
	character.free()

func test_an_actor_stops_exactly_with_any_step_size() -> void:
	for delta: float in [0.001, 0.016, 0.05, 0.3, 5.0]:
		var character := CutsceneActor.make("t", CutsceneScene.frames_for("player"), Vector2(3, 7))
		add_child(character)
		var target := Vector2(-41.5, 66.25)
		var route: Array[Vector2] = [target]
		character.walk_route(route)
		for i in 100000:
			if not character.is_walking():
				break
			character.step(delta, 0.0, false)
			assert_float(character.position.distance_to(target)).is_less_equal(Vector2(3, 7).distance_to(target) + 0.001)
		assert_vector(character.position).is_equal(target)
		assert_str(character.sprite.animation).is_equal("idle_down")
		character.free()

func test_actors_breathe_on_the_players_clock_while_paused() -> void:
	use_test_settings(true)
	start_stage("{\"wait\": 10}")
	var a := actor("a")
	assert_float(a.phase).is_equal(0.0)
	Cutscenes.step_time(CharacterMotion.BREATH_STEP_SECONDS - 0.1)
	assert_int(a.offset_y).is_equal(0)
	Cutscenes.step_time(0.2)
	assert_bool(get_tree().paused).is_true()
	assert_int(a.offset_y).is_equal(-1)
	assert_vector(a.sprite.position).is_equal(Vector2(0, -1))
	Cutscenes.step_time(CharacterMotion.BREATH_STEP_SECONDS)
	assert_int(a.offset_y).is_equal(0)
	# Spread out: the second actor's phase isn't the first's.
	assert_float(actor("b").phase).is_not_equal(0.0)

func test_a_settle_dip_after_walking_and_still_while_walking() -> void:
	use_test_settings(true)
	start_stage("{\"walk\": \"a\", \"to\": \"left\"}, {\"wait\": 10}")
	Cutscenes.step_time(0.1)
	assert_int(actor("a").offset_y).is_equal(0)
	step_until(1, 0.05)
	assert_int(actor("a").offset_y).is_equal(1)
	# The dip lasts SETTLE_SECONDS (counted at the start of each tick).
	Cutscenes.step_time(CharacterMotion.SETTLE_SECONDS)
	Cutscenes.step_time(CharacterMotion.SETTLE_SECONDS)
	assert_int(actor("a").offset_y).is_not_equal(1)

func test_no_breathing_with_effects_off() -> void:
	use_test_settings(false)
	start_stage("{\"wait\": 10}")
	for i in 60:
		Cutscenes.step_time(0.1)
		assert_int(actor("a").offset_y).is_equal(0)

func test_the_cast_changes_a_look_or_leaves_someone_out() -> void:
	start_stage("{\"walk\": \"b\", \"to\": \"left\"}, {\"wait_for\": \"everyone\"}, {\"wait\": 1}", {"cast": {"a": "staff_03", "b": ""}})
	assert_object(actor("a").sprite.sprite_frames).is_same(CutsceneScene.frames_for("staff_03"))
	assert_bool(Cutscenes.actors.has("b")).is_false()
	# b's walk and the wait for everyone are passed straight over.
	assert_int(Cutscenes.current_index()).is_equal(2)

func test_an_unknown_cast_look_keeps_the_scenes_own() -> void:
	start_stage("{\"wait\": 1}", {"cast": {"a": "staff_99"}})
	assert_object(actor("a").sprite.sprite_frames).is_same(CutsceneScene.frames_for("staff_10"))

func test_the_room_is_unchanged_and_everything_released_at_the_end() -> void:
	var at_start := snapshot()
	start_stage("{\"fade\": \"in\", \"seconds\": 1.0}, {\"walk\": \"a\", \"to\": \"left\"}, {\"go_in\": \"b\"}, {\"prop\": \"lamp\", \"state\": \"on\"}, {\"fade\": \"out\", \"seconds\": 1.0}")
	var frozen := room_positions()
	step_until(2)
	assert_dict(room_positions()).is_equal(frozen)
	step_until(-1)
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(get_tree().paused).is_false()
	assert_object(Cutscenes.stage).is_null()
	assert_bool(Cutscenes.actors.is_empty()).is_true()
	assert_dict(snapshot()).is_equal(at_start)

func test_escape_yes_ends_it_and_releases_everything() -> void:
	start_stage("{\"walk\": \"a\", \"to\": \"left\"}")
	Cutscenes.request_skip()
	Cutscenes.view.yes_button.pressed.emit()
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_bool(Cutscenes.last_result["skipped"]).is_true()
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(get_tree().paused).is_false()
	assert_object(Cutscenes.stage).is_null()

func test_escape_no_carries_on_and_nothing_moves_while_asking() -> void:
	start_stage("{\"walk\": \"a\", \"to\": \"left\"}")
	Cutscenes.step_time(0.1)
	var where := actor("a").position
	Cutscenes.request_skip()
	Cutscenes.step_time(1.0)
	assert_vector(actor("a").position).is_equal(where)
	Cutscenes.answer_skip(false)
	Cutscenes.step_time(0.1)
	assert_vector(actor("a").position).is_not_equal(where)
	assert_bool(DayFlow.is_held()).is_true()

func test_stop_releases_everything() -> void:
	start_stage("{\"walk\": \"a\", \"to\": \"left\"}")
	Cutscenes.stop()
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(get_tree().paused).is_false()
	assert_object(Cutscenes.stage).is_null()

func test_it_walks_and_animates_on_real_frames_while_paused() -> void:
	var scene := CutsceneScene.parse(stage_json("{\"walk\": \"a\", \"to\": [\"left\", \"up\", \"right\"]}, {\"wait\": 10}"), "x.json")
	assert_bool(Cutscenes.start(scene)).is_true()
	var a := actor("a")
	var where := a.position
	var frame := a.sprite.frame
	var started := Time.get_ticks_msec()
	var moved := false
	var animated := false
	while not (moved and animated) and Time.get_ticks_msec() - started < REAL_TIME_LIMIT_MSEC:
		await get_tree().process_frame
		if not Cutscenes.is_playing():
			break
		moved = moved or a.position != where
		animated = animated or a.sprite.frame != frame
	assert_bool(moved).is_true()
	assert_bool(animated).is_true()
