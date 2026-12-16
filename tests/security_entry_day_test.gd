extends "res://tests/support/teller/teller_suite.gd"

## The security entry into a Teller day (SecurityEntryDay) and its F6 debug
## key: the scene outside, then the room fading in with the player just
## inside the door and today's desk staff walking in (StaffWalkIn). F6 plays
## the next scene of the normal -> short cycle, only in debug builds and
## only while nothing has the game paused, no cutscene plays and no walk-in
## from it is under way. A skip still leads into the walk-in.

const STEP_SECONDS: float = 0.05

func before_test() -> void:
	await super.before_test()
	room.debug_cheats_enabled = true
	Cutscenes.manual = true

func after_test() -> void:
	Cutscenes.stop()
	Cutscenes.manual = false
	await super.after_test()

func entry() -> SecurityEntryDay:
	return room.teller_desk_controller.security_entry_day

func press_f6() -> void:
	var press := InputEventAction.new()
	press.action = DebugKeys.TELLER_2
	press.pressed = true
	get_tree().root.push_input(press)
	var release := InputEventAction.new()
	release.action = DebugKeys.TELLER_2
	get_tree().root.push_input(release)

## Plays the scene on screen to its end: Next on every line, through walks,
## fades and waits. The walk-in starts the moment the scene ends; it's then
## stepped by hand too.
func play_scene_to_the_end() -> void:
	for i in 10000:
		if not Cutscenes.is_playing():
			if entry().walk_in != null:
				entry().walk_in.manual = true
			return
		if Cutscenes.current_type() == "say":
			Cutscenes.advance()
		else:
			Cutscenes.step_time(STEP_SECONDS)
	fail("the scene never ended (on \"%s\")" % Cutscenes.current_type())

## Ends the walk-in under way: everyone set off and seated, the fade done.
func finish_walk_in() -> void:
	var walk_in := entry().walk_in
	walk_in.manual = true
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS * 10)
	for npc: StaffNPC in walk_in.walking.duplicate():
		npc.finish_route()
	walk_in.advance(StaffWalkIn.FADE_IN_SECONDS)
	await get_tree().process_frame

func look_of_staff_at(slot_name: String) -> String:
	return room.staff_at(slot_name).staff.look

func test_it_is_made_by_the_teller_desk_controller() -> void:
	assert_object(entry()).is_not_null()
	assert_object(entry().get_parent()).is_same(room.teller_desk_controller)
	assert_object(entry().room).is_same(room)

func test_f6_plays_the_scene_then_the_walk_in() -> void:
	room.player.global_position = Vector2(560, 500)
	press_f6()
	await get_tree().process_frame
	assert_bool(Cutscenes.is_playing()).is_true()
	assert_str(entry().playing).is_equal(SecurityEntryScenes.NORMAL)
	assert_object(entry().walk_in).is_null()
	play_scene_to_the_end()
	assert_str(entry().playing).is_equal("")
	assert_bool(get_tree().paused).is_false()
	var walk_in := entry().walk_in
	assert_object(walk_in).is_not_null()
	assert_vector(room.player.global_position).is_equal(TellerRoom.PLAYER_START)
	assert_float(walk_in.fade_alpha()).is_equal(1.0)
	assert_bool(entry().is_running()).is_true()
	await finish_walk_in()
	assert_bool(entry().is_running()).is_false()

func test_the_walkers_are_the_people_in_the_lot() -> void:
	var slots := SecurityEntryScenes.desk_staff_slots()
	var cast := SecurityEntryScenes.cast()
	for i in slots.size():
		assert_str(str(cast[SecurityEntryScenes.STAFF_ACTORS[i]])).is_equal(look_of_staff_at(slots[i]))
	assert_bool(entry().play_next()).is_true()
	play_scene_to_the_end()
	var walkers: Array[String] = []
	for npc: StaffNPC in entry().walk_in.desk_of:
		walkers.append(entry().walk_in.desk_of[npc])
	assert_array(walkers).is_equal(slots)

func test_f6_follows_the_normal_then_short_cycle() -> void:
	var played: Array[StringName] = []
	for i in SecurityEntryScenes.ALL.size() + 1:
		assert_bool(entry().play_next()).is_true()
		played.append(entry().playing)
		play_scene_to_the_end()
		assert_object(entry().walk_in).is_not_null()
		await finish_walk_in()
	var expected: Array[StringName] = SecurityEntryScenes.ALL.duplicate()
	expected.append(SecurityEntryScenes.ALL[0])
	assert_array(played).is_equal(expected)

func test_skipping_the_scene_still_leads_into_the_walk_in() -> void:
	for scene_name in SecurityEntryScenes.ALL:
		room.player.global_position = Vector2(560, 500)
		assert_bool(entry().play_next()).is_true()
		assert_str(entry().playing).is_equal(scene_name)
		Cutscenes.step_time(STEP_SECONDS)
		Cutscenes.request_skip()
		Cutscenes.answer_skip(true)
		assert_bool(Cutscenes.is_playing()).is_false()
		entry().walk_in.manual = true
		assert_object(entry().walk_in).is_not_null()
		assert_vector(room.player.global_position).is_equal(TellerRoom.PLAYER_START)
		assert_float(entry().walk_in.fade_alpha()).is_equal(1.0)
		await finish_walk_in()

func test_f6_does_nothing_outside_debug_builds() -> void:
	room.debug_cheats_enabled = false
	press_f6()
	await get_tree().process_frame
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_int(entry().next_index).is_equal(0)

func test_f6_does_nothing_while_the_game_is_paused() -> void:
	get_tree().paused = true
	press_f6()
	await get_tree().process_frame
	assert_bool(entry().play_next()).is_false()
	assert_bool(Cutscenes.is_playing()).is_false()
	get_tree().paused = false

func test_f6_does_nothing_while_a_scene_plays() -> void:
	assert_bool(room.teller_desk_controller.security_entry_preview.play_next()).is_true()
	assert_bool(entry().play_next()).is_false()
	assert_int(entry().next_index).is_equal(0)
	Cutscenes.stop()

func test_f6_does_nothing_while_its_walk_in_is_under_way() -> void:
	assert_bool(entry().play_next()).is_true()
	play_scene_to_the_end()
	assert_bool(entry().is_running()).is_true()
	assert_bool(entry().play_next()).is_false()
	assert_int(entry().next_index).is_equal(1)

func test_the_player_can_move_and_clock_in_while_staff_walk_in() -> void:
	assert_bool(entry().play_next()).is_true()
	play_scene_to_the_end()
	entry().walk_in.manual = true
	Input.action_press(&"move_up")
	for i in 10:
		await get_tree().physics_frame
	Input.action_release(&"move_up")
	assert_float(room.player.global_position.y).is_less(TellerRoom.PLAYER_START.y)
	clock_in()
	assert_bool(PlayerShift.is_on_shift()).is_true()
	assert_bool(entry().walk_in.is_walking()).is_true()

func test_the_slot_is_held_only_while_the_scene_plays() -> void:
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(entry().play_next()).is_true()
	assert_bool(DayFlow.is_held()).is_true()
	play_scene_to_the_end()
	assert_bool(DayFlow.is_held()).is_false()
	assert_bool(entry().is_running()).is_true()

func test_the_sequence_changes_no_score_reputation_xp_day_or_save() -> void:
	var save_before := FileAccess.get_file_as_string(TEST_SAVE_PATH) if FileAccess.file_exists(TEST_SAVE_PATH) else ""
	var at_start := [ScoreManager.total_score, ReputationManager.reputation, XPManager.total_xp, GameClock.day, DayFlow.current_slot().id]
	assert_bool(entry().play_next()).is_true()
	play_scene_to_the_end()
	await finish_walk_in()
	assert_array([ScoreManager.total_score, ReputationManager.reputation, XPManager.total_xp, GameClock.day, DayFlow.current_slot().id]).is_equal(at_start)
	var save_after := FileAccess.get_file_as_string(TEST_SAVE_PATH) if FileAccess.file_exists(TEST_SAVE_PATH) else ""
	assert_str(save_after).is_equal(save_before)
