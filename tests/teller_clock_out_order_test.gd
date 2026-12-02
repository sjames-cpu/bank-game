extends "res://tests/support/teller/teller_suite.gd"

## What happens when a teller shift ends, in order (a characterization test,
## written before the desk-code extraction moves the Teller wiring out of
## teller_room.gd; DESK_CODE_MAP.md, risk 1).
##
## The teller screen's shift_clocked_out reaches, in this order: the player's
## line ends its shift, TellerDeskController (the room's until the desk-code
## move) forgets the customer being served, XPManager
## grants a Branch Manager promotion held during the shift, InterviewManager
## counts a probation shift, and the room saves the career, last of the
## room's own five. SlotWiring's PlayerShift.report_clock_out comes after
## them all.
##
## On a time-slot day that save is refused (SlotSavePolicy, decision 8: the
## clock-out is at Closing, before the day has ended), and End of Day's save
## is the one that keeps the clock-out's promotion and probation shift. The
## behaviour tests check exactly that, through a real clock-out.

var letters: DisciplineLetterScreen

func before_test() -> void:
	await super()
	letters = room.letter_screen
	for hint: int in HintManager.Hint.values():
		HintManager.mark_shown(hint)

func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

## [object, method] for each listener of the teller screen's clock-out, in
## the order they're called.
func clock_out_listeners() -> Array:
	var listeners: Array = []
	for connection: Dictionary in ts.shift_clocked_out.get_connections():
		var callable: Callable = connection["callable"]
		listeners.append([callable.get_object(), callable.get_method()])
	return listeners

func acknowledge_letters() -> void:
	while letters.visible:
		letters.action_button.pressed.emit()

func empty_lobby() -> void:
	for line: CustomerQueue in [cq, room.window1_npc_line, room.window2_line, room.window3_line]:
		line.clear_lobby()

## The End of Day summary up (after any letters), which saves the career.
func run_to_end_of_day() -> void:
	acknowledge_letters()
	empty_lobby()
	await frames(2)
	acknowledge_letters()
	await frames(2)
	assert_bool(room.end_of_day_screen.is_summary_shown()).is_true()

func saved_section(key: String) -> Dictionary:
	var saved := SaveGame.read()
	assert_int(saved.status).is_equal(SaveGame.Status.OK)
	return SaveGame.dict_of(saved.career, key)

# --- the order -------------------------------------------------------------------------------

func test_the_clock_out_listeners_are_in_order_with_the_save_last() -> void:
	var listeners := clock_out_listeners()
	assert_array(listeners).is_equal([
		[cq, &"end_shift"],
		[room.teller_desk_controller, &"_on_teller_shift_clocked_out"],
		[XPManager, &"end_player_shift"],
		[InterviewManager, &"end_teller_shift"],
		[room, &"_on_shift_completed"],
		[PlayerShift, &"report_clock_out"],
	])
	# XPManager hears which desk the shift was at.
	var xp_callable: Callable = ts.shift_clocked_out.get_connections()[2]["callable"]
	assert_array(xp_callable.get_bound_arguments()).is_equal([TellerRoom.PLAYER_TELLER_WINDOW])

# --- what a real clock-out saves -----------------------------------------------------------

func test_a_held_promotion_is_granted_at_the_clock_out_and_kept_by_the_end_of_day_save() -> void:
	XPManager.is_loan_officer_unlocked = true
	XPManager.total_xp = XPManager.XP_UNLOCK_THRESHOLD_BRANCH_MANAGER - 10
	ReputationManager.reputation = XPManager.REPUTATION_UNLOCK_FLOOR_BRANCH_MANAGER
	room.save_career() # the start of the day's save
	start_slots_day()
	clock_in()
	XPManager.add_shift_xp(5) # enough, but held while on shift
	assert_bool(XPManager.is_branch_manager_unlocked).is_false()
	DayFlow.go_home_early()
	var saved_before := SaveGame.read().career
	assert_bool(clock_out()).is_true()
	close_desk()
	assert_bool(XPManager.is_branch_manager_unlocked).is_true()
	# The clock-out's own save was refused (Closing, the day not yet ended).
	assert_dict(SaveGame.read().career).is_equal(saved_before)
	await run_to_end_of_day()
	var xp := saved_section("xp")
	assert_bool(SaveGame.bool_of(xp, "is_branch_manager_unlocked", false)).is_true()
	assert_int(SaveGame.int_of(xp, "total_xp", -1)).is_equal(XPManager.total_xp)

func test_a_probation_shift_is_counted_at_the_clock_out_and_kept_by_the_end_of_day_save() -> void:
	InterviewManager.is_on_probation = true
	InterviewManager.probation_clean_shifts = 0
	room.save_career() # the start of the day's save
	var before_day := saved_section("interview")
	assert_int(SaveGame.int_of(before_day, "probation_clean_shifts", -1)).is_equal(0)
	start_slots_day()
	clock_in()
	DayFlow.go_home_early()
	var saved_before := SaveGame.read().career
	assert_bool(clock_out()).is_true()
	close_desk()
	assert_int(InterviewManager.probation_clean_shifts).is_equal(1)
	# The clock-out's own save was refused (Closing, the day not yet ended).
	assert_dict(SaveGame.read().career).is_equal(saved_before)
	await run_to_end_of_day()
	var interview := saved_section("interview")
	assert_bool(SaveGame.bool_of(interview, "is_on_probation", false)).is_true()
	assert_int(SaveGame.int_of(interview, "probation_clean_shifts", -1)).is_equal(1)
