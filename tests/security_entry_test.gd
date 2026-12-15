extends "res://tests/support/teller/teller_suite.gd"

## The Teller's security-entry cutscenes and their F5 debug preview
## (SecurityEntryScenes, SecurityEntryPreview): F5 plays the next scene
## (the full normal entry, then the short one, then round again), only in
## debug builds and only while nothing has the game paused; the scene holds
## the slot while it plays and releases it at the end; and the preview
## changes nothing about the day, the slot, customers, Score or saves. The
## scenes are stage scenes on the outdoor stage, with today's staff cast
## into the lot.

## The scene's clock is stepped by hand (Cutscenes.manual) in steps of this.
const STEP_SECONDS: float = 0.05

func before_test() -> void:
	await super.before_test()
	room.debug_cheats_enabled = true
	Cutscenes.manual = true

func after_test() -> void:
	Cutscenes.stop()
	Cutscenes.manual = false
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

func load_scene(scene: StringName) -> CutsceneScene:
	var loaded := CutsceneScene.load_file(SecurityEntryScenes.path_of(scene))
	assert_array(loaded.errors).is_empty()
	return loaded

## Every line of `scene`, in order.
func lines_of(scene: CutsceneScene) -> Array[String]:
	var lines: Array[String] = []
	for step in scene.steps:
		if step["type"] == "say":
			lines.append(str(step["say"]))
	return lines

## Steps the scene on screen by hand until its step is of `type`.
func step_until(type: String) -> void:
	for i in 5000:
		if Cutscenes.current_type() == type:
			return
		if not Cutscenes.is_playing():
			break
		if Cutscenes.current_type() == "say":
			Cutscenes.advance()
		else:
			Cutscenes.step_time(STEP_SECONDS)
	fail("the scene never reached a \"%s\" step (on \"%s\")" % [type, Cutscenes.current_type()])

## Plays the scene on screen to its end the way a player would: Next on
## every line, the default on every choice, through walks, fades and waits.
func play_to_the_end() -> void:
	for i in 10000:
		if not Cutscenes.is_playing():
			await get_tree().process_frame
			return
		match Cutscenes.current_type():
			"say":
				Cutscenes.advance()
			_:
				Cutscenes.step_time(STEP_SECONDS)
	fail("the scene never ended (on \"%s\")" % Cutscenes.current_type())

## The look an actor on the stage now wears (its frames' file).
func look_of(actor_id: String) -> String:
	var actor: CutsceneActor = Cutscenes.actors[actor_id]
	return actor.sprite.sprite_frames.resource_path.get_file().trim_suffix("_frames.tres")

## Today's staff looks as the lot should show them on a Teller day: the
## desks in order (the cover teller isn't in the room on a Teller day).
func expected_staff_looks() -> Array[String]:
	var looks: Array[String] = []
	for slot: Dictionary in ScheduleManager.get_desk_slots():
		var member := ScheduleManager.get_assigned(str(slot["name"]))
		if member != null:
			looks.append(member.look)
	return looks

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

func test_both_scenes_are_stage_scenes_on_the_bank_front() -> void:
	for scene_name in SecurityEntryScenes.ALL:
		var scene := load_scene(scene_name)
		assert_bool(scene.has_stage()).is_true()
		assert_str(scene.stage_path).is_equal("res://scenes/cutscenes/teller/stages/bank_front.tscn")
		assert_array(Array(scene.actor_ids())).is_equal(["maria", "player", "staff_1", "staff_2", "staff_3", "staff_4", "staff_5", "staff_6"])

func test_f5_plays_the_normal_scene() -> void:
	var expected := load_scene(SecurityEntryScenes.NORMAL)
	press_f5()
	await get_tree().process_frame
	assert_bool(Cutscenes.is_playing()).is_true()
	assert_str(preview().playing).is_equal(SecurityEntryScenes.NORMAL)
	assert_object(Cutscenes.stage).is_not_null()
	step_until("say")
	assert_str(Cutscenes.view.speaker_label.text).is_equal("Maria")
	assert_str(Cutscenes.view.line_label.text).is_equal(lines_of(expected)[0])
	await play_to_the_end()
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_str(preview().playing).is_equal("")
	assert_bool(get_tree().paused).is_false()

func test_the_normal_scene_has_marias_three_lines_and_no_choice() -> void:
	var scene := load_scene(SecurityEntryScenes.NORMAL)
	for step in scene.steps:
		if step["type"] == "choice":
			fail("the normal scene has no choice")
	assert_array(lines_of(scene)).is_equal([
		"Morning. Before we open, we check the building. I go in first. You all wait here by the lot.",
		"When it's safe, I'll raise the blind in the front window. No blind, you don't come in. You call for help.",
		"All clear. Come on in.",
	])

func test_the_short_scene_has_one_line_and_no_choice() -> void:
	var scene := load_scene(SecurityEntryScenes.NORMAL_SHORT)
	for step in scene.steps:
		if step["type"] == "choice":
			fail("the short scene has no choice")
	assert_array(lines_of(scene)).is_equal(["All clear. Let's open up."])

func test_in_the_normal_scene_maria_checks_first_then_everyone_goes_in() -> void:
	var last_step := load_scene(SecurityEntryScenes.NORMAL).steps.size() - 1
	assert_bool(preview().play_next()).is_true()
	step_until("wait") # Maria is inside checking; the blind isn't up yet
	var stage := Cutscenes.stage
	assert_str(stage.get_prop("blind").state).is_equal("down")
	assert_bool(Cutscenes.actors["maria"].gone).is_true()
	for actor_id: String in Cutscenes.actors:
		if actor_id != "maria":
			assert_bool(Cutscenes.actors[actor_id].gone).is_false()
	step_until("come_out")
	assert_str(stage.get_prop("blind").state).is_equal("up")
	step_until("say")
	assert_str(Cutscenes.view.line_label.text).is_equal("All clear. Come on in.")
	assert_bool(Cutscenes.actors["maria"].gone).is_false()
	Cutscenes.advance()
	# Everyone goes in before the fade out.
	for i in 5000:
		if Cutscenes.current_index() == last_step:
			break
		Cutscenes.step_time(STEP_SECONDS)
	assert_str(Cutscenes.current_type()).is_equal("fade")
	for actor_id: String in Cutscenes.actors:
		assert_bool(Cutscenes.actors[actor_id].gone).override_failure_message("%s never went in" % actor_id).is_true()
	await play_to_the_end()

func test_in_the_short_scene_only_maria_moves() -> void:
	preview().next_index = SecurityEntryScenes.ALL.find(SecurityEntryScenes.NORMAL_SHORT)
	assert_bool(preview().play_next()).is_true()
	assert_str(preview().playing).is_equal(SecurityEntryScenes.NORMAL_SHORT)
	var stage := Cutscenes.stage
	assert_vector(Cutscenes.actors["maria"].position).is_equal(stage.point("door_front"))
	var where := {}
	for actor_id: String in Cutscenes.actors:
		where[actor_id] = Cutscenes.actors[actor_id].position
	step_until("say")
	assert_str(stage.get_prop("blind").state).is_equal("up")
	assert_str(Cutscenes.view.speaker_label.text).is_equal("Maria")
	assert_vector(Cutscenes.actors["maria"].position).is_equal(stage.point("door_front"))
	for actor_id: String in Cutscenes.actors:
		assert_bool(Cutscenes.actors[actor_id].gone).is_false()
		if actor_id != "maria":
			assert_vector(Cutscenes.actors[actor_id].position).is_equal(where[actor_id])
	await play_to_the_end()

func test_todays_staff_stand_in_the_lot() -> void:
	var looks := expected_staff_looks()
	assert_int(looks.size()).is_equal(5)
	assert_bool(SecurityEntryScenes.cast().values().has(ScheduleManager.cover_teller().look)).is_false()
	assert_bool(preview().play_next()).is_true()
	assert_str(look_of("maria")).is_equal("staff_10")
	assert_str(look_of("player")).is_equal("player")
	for i in looks.size():
		assert_str(look_of(SecurityEntryScenes.STAFF_ACTORS[i])).is_equal(looks[i])
	assert_bool(Cutscenes.actors.has("staff_6")).is_false()
	assert_int(Cutscenes.actors.size()).is_equal(7)
	await play_to_the_end()

func test_a_vacant_desk_means_one_fewer_person_outside() -> void:
	var gone_member := ScheduleManager.get_assigned(ScheduleManager.SLOT_LOAN_DESK_3)
	ScheduleManager.dismiss_staff(gone_member.staff_name)
	var cast := SecurityEntryScenes.cast()
	assert_str(str(cast["staff_5"])).is_equal("")
	assert_str(str(cast["staff_6"])).is_equal("")
	assert_bool(cast.values().has(gone_member.look)).is_false()
	assert_bool(preview().play_next()).is_true()
	assert_bool(Cutscenes.actors.has("staff_5")).is_false()
	assert_bool(Cutscenes.actors.has("staff_6")).is_false()
	assert_int(Cutscenes.actors.size()).is_equal(6) # Maria, the player and 4 staff
	await play_to_the_end()
	assert_bool(Cutscenes.is_playing()).is_false()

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

func test_f5_plays_normal_then_short_then_round_again() -> void:
	assert_array(SecurityEntryScenes.ALL).is_equal([SecurityEntryScenes.NORMAL, SecurityEntryScenes.NORMAL_SHORT])
	var played: Array[StringName] = []
	for i in SecurityEntryScenes.ALL.size() + 1:
		assert_bool(preview().play_next()).is_true()
		played.append(preview().playing)
		await play_to_the_end()
	var expected: Array[StringName] = SecurityEntryScenes.ALL.duplicate()
	expected.append(SecurityEntryScenes.ALL[0])
	assert_array(played).is_equal(expected)

func test_the_slot_is_held_while_the_scene_plays_and_released_after() -> void:
	for scene_name in SecurityEntryScenes.ALL:
		assert_bool(DayFlow.is_running()).is_true()
		assert_bool(DayFlow.is_held()).is_false()
		assert_bool(preview().play_next()).is_true()
		assert_str(preview().playing).is_equal(scene_name)
		assert_bool(DayFlow.is_held()).is_true()
		await play_to_the_end()
		assert_bool(DayFlow.is_held()).is_false()

func test_skipping_the_scene_releases_the_slot() -> void:
	for scene_name in SecurityEntryScenes.ALL:
		assert_bool(preview().play_next()).is_true()
		step_until("wait")
		Cutscenes.request_skip()
		Cutscenes.answer_skip(true)
		await get_tree().process_frame
		assert_bool(Cutscenes.is_playing()).is_false()
		assert_bool(DayFlow.is_held()).is_false()
		assert_str(preview().playing).is_equal("")
		assert_bool(get_tree().paused).is_false()
		assert_object(Cutscenes.stage).is_null()

func test_the_preview_changes_nothing_at_opening() -> void:
	var at_start := snapshot()
	for scene_name in SecurityEntryScenes.ALL:
		assert_bool(preview().play_next()).is_true()
		await play_to_the_end()
	assert_dict(snapshot()).is_equal(at_start)

func test_the_preview_changes_nothing_in_a_work_slot_on_shift() -> void:
	clock_in()
	open_work_slot()
	var at_start := snapshot()
	for scene_name in SecurityEntryScenes.ALL:
		assert_bool(preview().play_next()).is_true()
		await play_to_the_end()
	assert_dict(snapshot()).is_equal(at_start)
