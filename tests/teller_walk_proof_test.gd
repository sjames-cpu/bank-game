extends "res://tests/support/teller/teller_suite.gd"

## PROOF (Teller Step 1a, approach B): characters walk on a stage while the
## game is paused (WalkProof, ProofStage, StageActor). F6 starts it only in
## debug builds and only while nothing has the game paused; the actors move
## and animate (the right walk for up, down and side, left mirrored), stop
## exactly on their targets and idle; the room stays frozen and nothing in
## it changes; the slot is held and released at the end and after a skip.

## How long a real-time check may wait (headless frames are fast; this is
## a generous cap, never a fixed delay).
const REAL_TIME_LIMIT_MSEC: int = 5000

func before_test() -> void:
	await super.before_test()
	room.debug_cheats_enabled = true

func proof() -> WalkProof:
	return room.teller_desk_controller.walk_proof

func press_f6() -> void:
	var press := InputEventAction.new()
	press.action = DebugKeys.TELLER_2
	press.pressed = true
	get_tree().root.push_input(press)
	var release := InputEventAction.new()
	release.action = DebugKeys.TELLER_2
	get_tree().root.push_input(release)

func press_escape() -> void:
	var press := InputEventAction.new()
	press.action = Cutscenes.SKIP_ACTION
	press.pressed = true
	get_tree().root.push_input(press)
	var release := InputEventAction.new()
	release.action = Cutscenes.SKIP_ACTION
	get_tree().root.push_input(release)

## Starts the proof stepped by hand.
func start_manual() -> void:
	proof().manual = true
	assert_bool(proof().start()).is_true()

## Steps the proof by hand until its step is of `type` (or it ends, for "").
func step_until(type: String, delta: float = 0.05) -> void:
	for i in 2000:
		if proof().current_type() == type:
			return
		proof().advance(delta)
	fail("the proof never reached a \"%s\" step (on \"%s\")" % [type, proof().current_type()])

## Steps the proof by hand until step `index` runs.
func step_until_index(index: int, delta: float = 0.05) -> void:
	for i in 2000:
		if proof().step_index == index:
			return
		proof().advance(delta)
	fail("the proof never reached step %d (on %d)" % [index, proof().step_index])

## Every character in the room, by path: where it stands.
func room_positions() -> Dictionary:
	var positions := {}
	for node in room.find_children("*", "CharacterBody2D", true, false):
		var body := node as CharacterBody2D
		positions[str(room.get_path_to(body))] = body.global_position
	return positions

## Everything the proof must leave alone.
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
		"between": DayFlow.is_between_slots(),
		"waiting": room.customer_queue.queue.size(),
		"to_spawn": room.customer_queue.get_customers_left_to_spawn(),
		"served": BusinessDay.customers_served_by_player,
		"on_shift": PlayerShift.on_shift,
		"save_exists": FileAccess.file_exists(TEST_SAVE_PATH),
		"save": save_text,
	}

func test_f6_starts_it_over_the_paused_room() -> void:
	assert_bool(DayFlow.is_held()).is_false()
	# Stepped by hand, so no real frame moves the fade on before the check.
	proof().manual = true
	press_f6()
	await get_tree().process_frame
	assert_bool(proof().is_playing()).is_true()
	assert_bool(get_tree().paused).is_true()
	assert_bool(DayFlow.is_held()).is_true()
	assert_object(proof().stage).is_not_null()
	assert_bool(proof().stage.visible).is_true()
	assert_int(proof().stage.layer).is_equal(ProofStage.STAGE_LAYER)
	# It starts black and fades in.
	assert_float(proof().stage.fade_alpha()).is_equal(1.0)
	proof().advance(TellerConfig.SCENE_FADE_IN_SECONDS / 2.0)
	assert_float(proof().stage.fade_alpha()).is_equal_approx(0.5, 0.001)

func test_the_room_player_cannot_move_while_it_plays() -> void:
	start_manual()
	var where := room.player.global_position
	Input.action_press(&"move_right")
	for i in 10:
		await get_tree().physics_frame
	Input.action_release(&"move_right")
	assert_vector(room.player.global_position).is_equal(where)

func test_maria_walks_up_to_the_door_then_back_down_while_the_room_is_paused() -> void:
	start_manual()
	var frozen := room_positions()
	step_until("walk")
	var maria := proof().maria
	proof().advance(0.1)
	assert_bool(get_tree().paused).is_true()
	assert_vector(maria.position).is_not_equal(WalkProof.MARIA_START)
	assert_str(maria.sprite.animation).is_equal("walk_up")
	assert_bool(maria.sprite.is_playing()).is_true()
	step_until("wait")
	assert_vector(maria.position).is_equal(ProofStage.DOOR_SPOT)
	assert_str(maria.sprite.animation).is_equal("idle_up")
	step_until("walk")
	proof().advance(0.1)
	assert_str(maria.sprite.animation).is_equal("walk_down")
	assert_dict(room_positions()).is_equal(frozen)

func test_the_stand_in_walks_right_then_left_mirrored() -> void:
	start_manual()
	step_until_index(4) # Maria is back; the stand-in's walk
	assert_object(proof().steps[proof().step_index]["actor"]).is_same(proof().stand_in)
	var stand_in := proof().stand_in
	proof().advance(0.1)
	assert_str(stand_in.sprite.animation).is_equal("walk_side")
	assert_bool(stand_in.sprite.flip_h).is_false()
	for i in 2000:
		if stand_in.position.x >= WalkProof.STAND_IN_STEPS[0].x:
			break
		proof().advance(0.05)
	proof().advance(0.1)
	assert_str(stand_in.sprite.animation).is_equal("walk_side")
	assert_bool(stand_in.sprite.flip_h).is_true()
	step_until("fade")
	assert_vector(stand_in.position).is_equal(WalkProof.STAND_IN_STEPS[1])
	assert_str(stand_in.sprite.animation).is_equal("idle_side")
	assert_bool(stand_in.sprite.flip_h).is_true()

func test_an_actor_stops_exactly_on_its_target_with_any_step_size() -> void:
	for delta: float in [0.001, 0.016, 0.05, 0.3, 5.0]:
		var actor := StageActor.make(StaffLooks.frames_for(WalkProof.MARIA_LOOK), Vector2(3, 7))
		add_child(actor)
		var target := Vector2(-41.5, 66.25)
		var route: Array[Vector2] = [target]
		actor.walk_route(route)
		var arrived := [false]
		actor.arrived.connect(func() -> void: arrived[0] = true)
		for i in 100000:
			if not actor.is_walking():
				break
			actor.advance(delta)
			# Never past the target on the way.
			assert_float(actor.position.distance_to(target)).is_less_equal(Vector2(3, 7).distance_to(target) + 0.001)
		assert_vector(actor.position).is_equal(target)
		assert_bool(arrived[0]).is_true()
		assert_str(actor.sprite.animation).is_equal("idle_down")
		actor.free()

func test_the_walk_animation_follows_each_direction() -> void:
	var actor := StageActor.make(StaffLooks.frames_for(WalkProof.MARIA_LOOK), Vector2.ZERO)
	add_child(actor)
	var cases := [
		[Vector2(0, -50), "walk_up", false],
		[Vector2(0, 50), "walk_down", false],
		[Vector2(50, 0), "walk_side", false],
		[Vector2(-50, 0), "walk_side", true],
		[Vector2(40, -10), "walk_side", false],
		[Vector2(-10, 40), "walk_down", false],
	]
	for case: Array in cases:
		actor.position = Vector2.ZERO
		var route: Array[Vector2] = [case[0]]
		actor.walk_route(route)
		actor.advance(0.05)
		assert_str(actor.sprite.animation).is_equal(case[1])
		assert_bool(actor.sprite.flip_h).is_equal(case[2])
	actor.free()

func test_it_walks_and_animates_on_real_frames_while_paused() -> void:
	assert_bool(proof().start()).is_true()
	var started := Time.get_ticks_msec()
	# Wait (on real frames, with the game paused) until Maria is walking.
	while proof().current_type() != "walk" and Time.get_ticks_msec() - started < REAL_TIME_LIMIT_MSEC:
		await get_tree().process_frame
	assert_str(proof().current_type()).is_equal("walk")
	var maria := proof().maria
	var where := maria.position
	var frame := maria.sprite.frame
	var moved := false
	var animated := false
	while not (moved and animated) and Time.get_ticks_msec() - started < REAL_TIME_LIMIT_MSEC:
		await get_tree().process_frame
		moved = moved or maria.position != where
		animated = animated or maria.sprite.frame != frame
	assert_bool(get_tree().paused).is_true()
	assert_bool(moved).is_true()
	assert_bool(animated).is_true()

func test_the_room_is_unchanged_and_released_at_the_end() -> void:
	var at_start := snapshot()
	start_manual()
	step_until("")
	assert_bool(proof().is_playing()).is_false()
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(get_tree().paused).is_false()
	assert_object(proof().stage).is_null()
	await get_tree().process_frame
	assert_int(room.find_children("WalkProofStage", "", true, false).size()).is_equal(0)
	assert_dict(snapshot()).is_equal(at_start)

func test_the_room_is_unchanged_in_a_work_slot_on_shift() -> void:
	clock_in()
	open_work_slot()
	var at_start := snapshot()
	start_manual()
	step_until("")
	assert_dict(snapshot()).is_equal(at_start)

func test_escape_then_yes_ends_it_cleanly() -> void:
	start_manual()
	step_until("walk")
	press_escape()
	await get_tree().process_frame
	assert_bool(proof().is_confirming_skip()).is_true()
	assert_bool(proof().skip_view.confirm_panel.visible).is_true()
	assert_str(proof().skip_view.confirm_label.text).is_equal(Cutscenes.SKIP_CONFIRM_TEXT)
	var finished := []
	proof().proof_finished.connect(func(skipped: bool) -> void: finished.append(skipped))
	proof().skip_view.yes_button.pressed.emit()
	assert_array(finished).is_equal([true])
	assert_bool(proof().is_playing()).is_false()
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(get_tree().paused).is_false()

func test_escape_then_no_carries_on_where_it_was() -> void:
	start_manual()
	step_until("walk")
	proof().advance(0.1)
	var where := proof().maria.position
	proof().request_skip()
	proof().advance(1.0) # nothing moves while asking
	assert_vector(proof().maria.position).is_equal(where)
	press_escape() # Esc again answers No
	await get_tree().process_frame
	assert_bool(proof().is_confirming_skip()).is_false()
	assert_bool(proof().skip_view.confirm_panel.visible).is_false()
	proof().advance(0.1)
	assert_vector(proof().maria.position).is_not_equal(where)
	assert_bool(DayFlow.is_held()).is_true()

func test_freeing_the_room_mid_proof_still_releases_everything() -> void:
	start_manual()
	step_until("walk")
	var walk_proof := proof()
	walk_proof.get_parent().remove_child(walk_proof)
	assert_bool(walk_proof.is_playing()).is_false()
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(get_tree().paused).is_false()
	walk_proof.free()

func test_f6_does_nothing_outside_debug_builds() -> void:
	room.debug_cheats_enabled = false
	press_f6()
	await get_tree().process_frame
	assert_bool(proof().is_playing()).is_false()
	assert_bool(get_tree().paused).is_false()

func test_f6_does_nothing_while_the_game_is_paused() -> void:
	get_tree().paused = true
	press_f6()
	await get_tree().process_frame
	assert_bool(proof().is_playing()).is_false()
	assert_bool(DayFlow.is_held()).is_false()
	get_tree().paused = false

func test_f6_does_nothing_while_it_plays_or_a_cutscene_plays() -> void:
	start_manual()
	assert_bool(proof().start()).is_false()
	step_until("")
	assert_bool(room.teller_desk_controller.security_entry_preview.play_next()).is_true()
	assert_bool(proof().start()).is_false()
	Cutscenes.stop()
