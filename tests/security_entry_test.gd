extends "res://tests/support/teller/teller_suite.gd"

## The Teller's security-entry cutscenes and their F5 debug preview
## (SecurityEntryScenes, SecurityEntryPreview): F5 plays the next scene,
## only in debug builds and only while nothing has the game paused; the
## scene holds the slot while it plays and releases it at the end; and the
## preview changes nothing about the day, the slot, customers, Score or
## saves.

func before_test() -> void:
	await super.before_test()
	room.debug_cheats_enabled = true

func after_test() -> void:
	Cutscenes.stop()
	await super.after_test()

func preview() -> SecurityEntryPreview:
	return room.teller_desk_controller.security_entry_preview

func press_f5() -> void:
	var press := InputEventAction.new()
	press.action = DebugKeys.TELLER_1
	press.pressed = true
	get_tree().root.push_input(press)
	var release := InputEventAction.new()
	release.action = DebugKeys.TELLER_1
	get_tree().root.push_input(release)

## Plays the scene on screen to its end the way a player would: Next on
## every line, the default on every choice, waiting through fades and waits.
func play_to_the_end() -> void:
	for i in 3000:
		if not Cutscenes.is_playing():
			return
		match Cutscenes.current_type():
			"say":
				Cutscenes.advance()
			_:
				await get_tree().process_frame
	fail("the scene never ended (on \"%s\")" % Cutscenes.current_type())

## Everything the preview must leave alone.
func snapshot() -> Dictionary:
	var save_text := ""
	if FileAccess.file_exists(TEST_SAVE_PATH):
		save_text = FileAccess.get_file_as_string(TEST_SAVE_PATH)
	return {
		"score": ScoreManager.total_score,
		"reputation": ReputationManager.reputation,
		"xp": XPManager.total_xp,
		"day": GameClock.day,
		"minutes": GameClock.minutes,
		"slot": DayFlow.current_slot().id,
		"between": DayFlow.is_between_slots(),
		"running": DayFlow.is_running(),
		"waiting": room.customer_queue.queue.size(),
		"to_spawn": room.customer_queue.get_customers_left_to_spawn(),
		"served": BusinessDay.customers_served_by_player,
		"on_shift": PlayerShift.on_shift,
		"teller_role": TellerRole.section.duplicate(true),
		"save_exists": FileAccess.file_exists(TEST_SAVE_PATH),
		"save": save_text,
	}

func test_the_preview_is_made_by_the_teller_desk_controller() -> void:
	assert_object(preview()).is_not_null()
	assert_object(preview().get_parent()).is_same(room.teller_desk_controller)
	assert_object(preview().room).is_same(room)

func test_f5_plays_the_normal_scene() -> void:
	var expected := CutsceneScene.load_file(SecurityEntryScenes.path_of(SecurityEntryScenes.NORMAL))
	assert_bool(expected.is_valid()).is_true()
	press_f5()
	await get_tree().process_frame
	assert_bool(Cutscenes.is_playing()).is_true()
	assert_str(preview().playing).is_equal(SecurityEntryScenes.NORMAL)
	assert_str(Cutscenes.view.speaker_label.text).is_equal("Maria")
	assert_str(Cutscenes.view.line_label.text).is_equal(str(expected.steps[2]["say"]))
	assert_array(Cutscenes.view.characters.keys()).contains_exactly_in_any_order(["staff_10", "player"])
	await play_to_the_end()
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_str(preview().playing).is_equal("")
	assert_bool(get_tree().paused).is_false()

func test_the_normal_scene_has_four_to_six_lines_and_no_choice() -> void:
	var scene := CutsceneScene.load_file(SecurityEntryScenes.path_of(SecurityEntryScenes.NORMAL))
	var lines := 0
	for step in scene.steps:
		if step["type"] == "say":
			lines += 1
		if step["type"] == "choice":
			fail("the normal scene has no choice")
	assert_int(lines).is_between(4, 6)

func test_f5_does_nothing_outside_debug_builds() -> void:
	room.debug_cheats_enabled = false
	press_f5()
	await get_tree().process_frame
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_int(preview().next_index).is_equal(0)

func test_f5_does_nothing_while_the_game_is_paused() -> void:
	get_tree().paused = true
	press_f5()
	await get_tree().process_frame
	assert_bool(preview().play_next()).is_false()
	assert_bool(Cutscenes.is_playing()).is_false()
	get_tree().paused = false

func test_f5_does_nothing_while_a_scene_plays() -> void:
	assert_bool(preview().play_next()).is_true()
	var index := preview().next_index
	assert_bool(preview().play_next()).is_false()
	assert_int(preview().next_index).is_equal(index)
	await play_to_the_end()

func test_the_cycle_comes_round_again() -> void:
	var played: Array[StringName] = []
	for i in SecurityEntryScenes.ALL.size() + 1:
		assert_bool(preview().play_next()).is_true()
		played.append(preview().playing)
		await play_to_the_end()
	var expected: Array[StringName] = SecurityEntryScenes.ALL.duplicate()
	expected.append(SecurityEntryScenes.ALL[0])
	assert_array(played).is_equal(expected)

func test_the_slot_is_held_while_the_scene_plays_and_released_after() -> void:
	assert_bool(DayFlow.is_running()).is_true()
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(preview().play_next()).is_true()
	assert_bool(DayFlow.is_held()).is_true()
	await play_to_the_end()
	assert_bool(DayFlow.is_held()).is_false()

func test_skipping_the_scene_releases_the_slot() -> void:
	assert_bool(preview().play_next()).is_true()
	Cutscenes.request_skip()
	Cutscenes.answer_skip(true)
	await get_tree().process_frame
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_bool(DayFlow.is_held()).is_false()
	assert_str(preview().playing).is_equal("")
	assert_bool(get_tree().paused).is_false()

func test_the_preview_changes_nothing_at_opening() -> void:
	var at_start := snapshot()
	assert_bool(preview().play_next()).is_true()
	await play_to_the_end()
	assert_dict(snapshot()).is_equal(at_start)

func test_the_preview_changes_nothing_in_a_work_slot_on_shift() -> void:
	clock_in()
	open_work_slot()
	var at_start := snapshot()
	assert_bool(preview().play_next()).is_true()
	await play_to_the_end()
	assert_dict(snapshot()).is_equal(at_start)
