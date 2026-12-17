extends "res://tests/support/teller_room_suite.gd"

## The security entry at the start of a Teller day (Role Selection session 3,
## commit 3; SecurityEntryDay.start_for_day, connected to
## SlotDayController.day_started): on the real path (the role select on, a
## saved role) a Teller day plays the entry start the clock-in and a Loan
## Officer or Branch Manager day plays nothing. Cutscenes are stepped by hand.

const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const STEP_SECONDS: float = 0.05

func before_test() -> void:
	await super()
	SecurityEntryDay.enabled = true
	RoleSelectScreen.enabled = true
	Cutscenes.manual = true

func after_test() -> void:
	Cutscenes.stop()
	Cutscenes.manual = false
	get_tree().paused = false
	await super()

func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func select() -> RoleSelectScreen:
	return slot_day().role_select

func entry() -> SecurityEntryDay:
	return room.teller_desk_controller.security_entry_day

func load_room(day_gone: bool = true) -> void:
	room.free()
	Cutscenes.stop()
	get_tree().paused = false
	if day_gone:
		DayFlow.reset()
	var fresh := instantiate_room()
	get_tree().root.add_child(fresh)
	get_tree().current_scene = fresh
	adopt_room(fresh)
	await frames(2)

func pick(role: PlayerShift.Role) -> void:
	assert_bool(select().is_open()).is_true()
	select().cards.button(role).pressed.emit()

func start_next_day() -> void:
	var eod := room.end_of_day_screen
	eod.next_day_button.pressed.emit()
	if eod.is_closure_shown():
		eod.next_day_button.pressed.emit()

func opening_is_waiting() -> bool:
	return DayFlow.is_running() and not DayFlow.is_between_slots() and DayFlow.current_slot().id == DaySchedule.OPENING

## The scene on screen to its end (Next on every line, steps through the rest).
func play_scene_to_the_end() -> void:
	for i in 10000:
		if not Cutscenes.is_playing():
			return
		if Cutscenes.current_type() == "say":
			Cutscenes.advance()
		else:
			Cutscenes.step_time(STEP_SECONDS)
	fail("the scene never ended (on \"%s\")" % Cutscenes.current_type())

## The walk-in under way finished: everyone seated, the fade done.
func finish_walk_in() -> void:
	var walk_in := entry().walk_in
	assert_object(walk_in).is_not_null()
	walk_in.manual = true
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS * 10)
	for npc: StaffNPC in walk_in.walking.duplicate():
		npc.finish_route()
	walk_in.advance(StaffWalkIn.FADE_IN_SECONDS)
	await frames(1)

## A Teller morning played through and the walk-in finished.
func enter_the_bank() -> void:
	play_scene_to_the_end()
	await finish_walk_in()

func assert_nothing_played() -> void:
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_str(entry().playing).is_equal("")
	assert_object(entry().walk_in).is_null()
	assert_bool(get_tree().paused).is_false()
	assert_bool(opening_is_waiting()).is_true()

# --- a new career ---------------------------------------------------------------------------

func test_a_new_careers_teller_day_plays_the_full_entry_the_moment_the_role_is_picked() -> void:
	await load_room()
	assert_bool(select().is_open()).is_true()
	assert_bool(Cutscenes.is_playing()).is_false()
	pick(TELLER)
	# In the same call as the pick: the opaque stage is already on top, so the
	# room is never seen between the select and the scene.
	assert_bool(select().is_open()).is_false()
	assert_bool(Cutscenes.is_playing()).is_true()
	assert_str(entry().playing).is_equal(SecurityEntryScenes.NORMAL)
	assert_object(Cutscenes.view).is_not_null()
	assert_bool(Cutscenes.view.visible).is_true()
	assert_float(Cutscenes.view.fade_alpha()).is_equal(1.0)
	assert_bool(get_tree().paused).is_true()
	assert_bool(DayFlow.is_held()).is_true()
	assert_bool(opening_is_waiting()).is_true()

func test_the_entry_leads_into_the_walk_in_and_the_player_can_clock_in_after_it() -> void:
	await load_room()
	var start := totals()
	pick(TELLER)
	play_scene_to_the_end()
	assert_bool(get_tree().paused).is_false()
	assert_bool(DayFlow.is_held()).is_false()
	assert_object(entry().walk_in).is_not_null()
	assert_vector(room.player.global_position).is_equal(TellerRoom.PLAYER_START)
	await finish_walk_in()
	# Opening still waits for the clock-in, which works.
	assert_bool(opening_is_waiting()).is_true()
	clock_in()
	assert_int(PlayerShift.on_shift).is_equal(TELLER)
	assert_bool(opening_is_waiting()).is_false()
	assert_vector(totals()).is_equal(start)

func test_skipping_the_outdoor_part_still_leads_into_the_walk_in() -> void:
	await load_room()
	pick(TELLER)
	Cutscenes.request_skip()
	Cutscenes.answer_skip(true)
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_bool(get_tree().paused).is_false()
	assert_object(entry().walk_in).is_not_null()
	assert_bool(DayFlow.is_held()).is_false()

func test_it_plays_at_most_once_a_day() -> void:
	await load_room()
	pick(TELLER)
	await enter_the_bank()
	# Neither a second start of the day nor the signal again plays it.
	slot_day().start_day()
	entry().start_for_day(TELLER)
	slot_day().day_started.emit(TELLER)
	assert_bool(Cutscenes.is_playing()).is_false()
	assert_str(entry().playing).is_equal("")

# --- which scene ----------------------------------------------------------------------------

func test_the_full_scene_on_days_one_to_three_and_the_short_one_from_day_four() -> void:
	for day: int in [3, 4]:
		GameClock.day = day
		await load_room()
		pick(TELLER)
		var expected := SecurityEntryScenes.NORMAL if day < 4 else SecurityEntryScenes.NORMAL_SHORT
		assert_str(entry().playing).override_failure_message("day %d" % day).is_equal(expected)
		assert_bool(Cutscenes.is_playing()).is_true()

# --- later days and loads ---------------------------------------------------------------------

func test_a_normal_next_day_plays_it_again_with_no_select_and_never_twice() -> void:
	await load_room()
	pick(TELLER)
	await enter_the_bank()
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await run_end_of_day()
	start_next_day()
	assert_int(GameClock.day).is_equal(2)
	assert_bool(select().is_open()).is_false()
	assert_bool(Cutscenes.is_playing()).is_true()
	assert_str(entry().playing).is_equal(SecurityEntryScenes.NORMAL)
	assert_bool(get_tree().paused).is_true()
	await enter_the_bank()
	assert_bool(opening_is_waiting()).is_true()

func test_a_start_of_day_save_plays_it_after_the_pick() -> void:
	PlayerShift.choose_role(TELLER)
	PlayerShift.first_days_done.assign([TELLER])
	assert_bool(SaveGame.save()).is_true()
	var saved := SaveGame.read()
	assert_int(saved.status).is_equal(SaveGame.Status.OK)
	SaveGame.restore(saved.career)
	await load_room(false)
	assert_bool(select().is_open()).is_true()
	assert_bool(Cutscenes.is_playing()).is_false()
	pick(TELLER)
	assert_bool(Cutscenes.is_playing()).is_true()
	assert_bool(opening_is_waiting()).is_true()

func test_an_end_of_day_save_plays_it_after_start_day_and_the_pick() -> void:
	await load_room()
	pick(TELLER)
	await enter_the_bank()
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await run_end_of_day()
	# The End of Day wrote its own save: that is what a later load reads.
	var saved := SaveGame.read()
	assert_int(saved.status).is_equal(SaveGame.Status.OK)
	SaveGame.restore(saved.career)
	await load_room(false)
	assert_bool(room.end_of_day_screen.is_summary_shown()).is_true()
	assert_bool(Cutscenes.is_playing()).is_false()
	start_next_day()
	assert_bool(select().is_open()).is_true()
	assert_bool(Cutscenes.is_playing()).is_false()
	pick(TELLER)
	assert_bool(Cutscenes.is_playing()).is_true()
	assert_str(entry().playing).is_equal(SecurityEntryScenes.NORMAL)

# --- days that play nothing --------------------------------------------------------------------------

func test_a_saved_loan_officer_day_plays_nothing_and_changes_nothing() -> void:
	XPManager.is_loan_officer_unlocked = true
	PlayerShift.choose_role(LOAN)
	await load_room()
	var start := totals()
	pick(LOAN)
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_nothing_played()
	assert_vector(totals()).is_equal(start)
	await frames(3)
	assert_nothing_played()

func test_a_saved_branch_manager_day_plays_nothing_and_changes_nothing() -> void:
	XPManager.is_loan_officer_unlocked = true
	XPManager.is_branch_manager_unlocked = true
	PlayerShift.choose_role(BRANCH_MANAGER)
	await load_room()
	var start := totals()
	pick(BRANCH_MANAGER)
	assert_int(PlayerShift.role_today).is_equal(BRANCH_MANAGER)
	assert_nothing_played()
	assert_vector(totals()).is_equal(start)

func test_a_day_with_no_role_plays_nothing() -> void:
	# The tests-only fallback: no saved role and no select, so no role at Opening.
	RoleSelectScreen.enabled = false
	await load_room()
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.NONE)
	assert_nothing_played()

func test_the_switch_turns_it_off() -> void:
	SecurityEntryDay.enabled = false
	await load_room()
	pick(TELLER)
	assert_nothing_played()

# --- the debug keys --------------------------------------------------------------------------------------

func test_f6_is_refused_while_the_days_entry_plays_and_its_cycle_does_not_move() -> void:
	await load_room()
	pick(TELLER)
	var next := entry().next_index
	assert_bool(entry().play_next()).is_false()
	assert_int(entry().next_index).is_equal(next)
