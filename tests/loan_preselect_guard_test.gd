extends "res://tests/support/teller/teller_suite.gd"

## ROLE-PRESELECT GUARD. Characterization tests: how the Loan Officer's day
## works TODAY, where the day's role is chosen by the first clock-in at a desk
## (PlayerShift.report_clock_in()). They pin the behaviour so that the planned
## role preselect (the player choosing the day's role before clocking in)
## cannot change what the Loan Officer sees unnoticed.
##
## A failure here is not necessarily a bug: it means something these tests
## describe changed. If the change is intentional, Loan (James) and Liam must
## update the test together. Every failure message starts with
## "ROLE-PRESELECT GUARD:" and says so.
##
## What is pinned, by test group:
## 1 the clock-in chooses today's role; LoanSlotAdapter needs role_today AND on_shift
## 2 LoanRole.note_role() records the day's role at each work slot start
## 3 LoanServicing.refusal()'s role check and its NOT_YET / TOO_LATE rows
## 4 Loan Desk 1's clock-in: its staff to the break room, the cover teller to the window
## 5 the room's Loan desk gates (unlock, promotion) and the unlock hint
## 6 LoanDeskController.update_walk_in() only while clocked in
## 7 ShiftSlotAdapter ends Opening on a clock-in at any desk
## 8 a Teller day then a Loan day: files, closings and servicing cases
## 9 a day with no clock-in records no role

const GUARD_PREFIX := "ROLE-PRESELECT GUARD: "
const GUARD_SUFFIX := " If this change is intentional, Loan and Liam must update this test together."

const LOAN := PlayerShift.Role.LOAN_OFFICER
const TELLER := PlayerShift.Role.TELLER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const NO_ROLE := PlayerShift.Role.NONE
const PAY_STUB := LoanRequirements.Item.PAY_STUB

var lo: LoanOfficerScreen

# The scenario test 8 leaves behind after a real Teller day.
var open_file: LoanFile
var open_closing: LoanClosing
var late_case_loan: BookedLoan
var case_refusal_on_teller_day: int = -1

func before_test() -> void:
	await super()
	lo = room.loan_officer_screen
	LoanConfig.closings_enabled = false
	LoanConfig.servicing_enabled = true
	XPManager.is_loan_officer_unlocked = true

func after_test() -> void:
	LoanConfig.closings_enabled = LoanConfig.CLOSINGS_ENABLED_DEFAULT
	LoanConfig.servicing_enabled = LoanConfig.SERVICING_ENABLED_DEFAULT
	await super()

# --- helpers -------------------------------------------------------------------

func guard(what: String) -> String:
	return GUARD_PREFIX + what + GUARD_SUFFIX

func loan_adapter() -> LoanSlotAdapter:
	return room.get_node("LoanSlotAdapter")

## Clocks in at Loan Desk 1 the way a player does: the desk's E, the clock-in
## button, then the screen closed.
func loan_clock_in() -> void:
	XPManager.is_loan_officer_unlocked = true
	room._on_loan_officer_desk_interacted()
	lo.clock_in_button.pressed.emit()
	lo.hide_screen()

## An open file waiting for documents, so LoanRole keeps every recorded role.
func open_a_file() -> LoanFile:
	var application := LoanDeskManager.generate_application()
	application.applicant_name = "Guard File"
	var items: Array[int] = [PAY_STUB]
	var file := LoanRole.request_documents(application, items)
	assert_object(file).is_not_null()
	file.timing = LoanFile.Timing.ON_TIME
	file.return_day = GameClock.day + 1
	file.quality = LoanFile.Quality.COMPLETE
	file.short_item = -1
	file.wrong_item = -1
	return file

## An approved application, for a closing.
func approved(applicant: String) -> LoanApplication:
	var application := LoanApplication.new()
	application.applicant_name = applicant
	application.loan_purpose = "Auto"
	application.requested_amount = 20000.0
	application.annual_income = 72000.0
	application.monthly_housing_payment = 1200.0
	application.monthly_debt_payments = 300.0
	application.existing_debt = 9000.0
	application.credit_score = 720
	application.employment_months = 60
	application.decision = LoanApplication.DecisionType.APPROVE
	application.decision_amount = application.requested_amount
	application.risk_assessment = application.calculate_risk_assessment()
	return application

## The player's late loan: a servicing case whose notice was given on
## `late_day` and that settles on `resolve_day`.
func late_case(late_day: int, resolve_day: int) -> BookedLoan:
	LoanBookManager.next_loan_id = 500
	var loan := LoanBookManager.book_loan("Guard Borrower", "Auto", 20000.0, LoanApplication.RiskTier.HIGH, true, true, LoanBookManager.PLAYER_MAKER, LoanApplication.Collateral.VEHICLE, 18000.0)
	loan.outcome = BookedLoan.Outcome.DEFAULT
	loan.late_day = late_day
	loan.resolve_day = resolve_day
	loan.stage = BookedLoan.Stage.LATE_REPORTED
	return loan

func opening_is_waiting() -> bool:
	return DayFlow.is_running() and not DayFlow.is_between_slots() and DayFlow.current_slot().id == DaySchedule.OPENING

# --- 1. the clock-in chooses today's role ---------------------------------------

func test_clocking_in_at_the_loan_desk_chooses_loan_officer_as_todays_role() -> void:
	start_slots_day()
	assert_int(PlayerShift.role_today).override_failure_message(guard("a new day starts with no role chosen")).is_equal(NO_ROLE)
	assert_int(PlayerShift.on_shift).override_failure_message(guard("a new day starts off shift")).is_equal(NO_ROLE)
	loan_clock_in()
	assert_int(PlayerShift.role_today).override_failure_message(guard("clocking in at Loan Desk 1 sets today's role to Loan Officer")).is_equal(LOAN)
	assert_int(PlayerShift.on_shift).override_failure_message(guard("clocking in at Loan Desk 1 puts the player on shift as Loan Officer")).is_equal(LOAN)

func test_only_the_first_clock_in_of_the_day_chooses_the_role() -> void:
	start_slots_day()
	loan_clock_in()
	PlayerShift.report_clock_in(TELLER)
	assert_int(PlayerShift.role_today).override_failure_message(guard("a later clock-in at another desk must not change the role the day started with")).is_equal(LOAN)
	assert_int(PlayerShift.on_shift).override_failure_message(guard("on_shift follows the latest clock-in")).is_equal(TELLER)

func test_the_loan_adapter_needs_both_role_today_and_on_shift_to_be_loan_officer() -> void:
	var adapter := loan_adapter()
	var cases: Array[Array] = [
		[LOAN, LOAN, true],
		[LOAN, NO_ROLE, false],
		[NO_ROLE, LOAN, false],
		[TELLER, LOAN, false],
		[LOAN, TELLER, false],
		[BRANCH_MANAGER, BRANCH_MANAGER, false],
	]
	for row: Array in cases:
		var role: PlayerShift.Role = row[0]
		var shift: PlayerShift.Role = row[1]
		var expected: bool = row[2]
		PlayerShift.role_today = role
		PlayerShift.on_shift = shift
		assert_bool(adapter.is_loan_officer_working()).override_failure_message(guard("LoanSlotAdapter.is_loan_officer_working() needs role_today %d and on_shift %d to be %s" % [role, shift, "both Loan Officer" if expected else "not both Loan Officer"])).is_equal(expected)

# --- 2. the day's role is recorded when a work slot starts -----------------------------

func test_a_loan_day_is_recorded_when_the_first_work_slot_starts_and_not_at_opening() -> void:
	open_a_file()
	start_slots_day()
	loan_clock_in()
	assert_bool(LoanRole.role_days.has(GameClock.day)).override_failure_message(guard("the role is not recorded at Opening, even after the clock-in")).is_false()
	continue_to_slot(DaySchedule.SLOT_9AM)
	assert_bool(LoanRole.role_days.has(GameClock.day)).override_failure_message(guard("LoanSlotAdapter records the day's role when a work slot starts")).is_true()
	assert_int(LoanRole.role_days[GameClock.day]).override_failure_message(guard("a Loan Officer day is recorded as Loan Officer")).is_equal(LOAN)

func test_a_teller_day_is_recorded_as_teller_when_the_first_work_slot_starts() -> void:
	open_a_file()
	start_slots_day()
	clock_in()
	assert_int(PlayerShift.role_today).override_failure_message(guard("clocking in at the Player Teller Window chooses Teller")).is_equal(TELLER)
	continue_to_slot(DaySchedule.SLOT_9AM)
	assert_bool(LoanRole.role_days.has(GameClock.day)).override_failure_message(guard("the Loan adapter records the day's role on a Teller day too")).is_true()
	assert_int(LoanRole.role_days[GameClock.day]).override_failure_message(guard("a Teller day is recorded as Teller")).is_equal(TELLER)

func test_the_role_is_recorded_at_every_work_slot_start() -> void:
	open_a_file()
	start_slots_day()
	loan_clock_in()
	continue_to_slot(DaySchedule.SLOT_9AM)
	LoanRole.role_days.clear()
	skip_to_slot(DaySchedule.SLOT_11AM)
	assert_int(LoanRole.role_days.get(GameClock.day, NO_ROLE)).override_failure_message(guard("each later work slot start records the role again")).is_equal(LOAN)

# --- 3. servicing refuses anyone who is not a Loan Officer today -------------------------

func test_servicing_refuses_unless_todays_role_is_loan_officer_and_the_player_is_not_promoted() -> void:
	var loan := late_case(3, 7)
	var servicing := LoanRole.servicing
	PlayerShift.role_today = LOAN
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 5)).override_failure_message(guard("a Loan Officer day inside the window is not refused")).is_equal(LoanServicing.Refusal.NONE)
	for other: PlayerShift.Role in [TELLER, BRANCH_MANAGER, NO_ROLE]:
		PlayerShift.role_today = other
		assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 5)).override_failure_message(guard("role %d today must be refused as NOT_LOAN_OFFICER" % other)).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
		assert_object(servicing.act(loan, LoanServicing.Action.CONTACT, 5)).override_failure_message(guard("act() takes no action on role %d" % other)).is_null()
	PlayerShift.role_today = LOAN
	XPManager.is_branch_manager_unlocked = true
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 5)).override_failure_message(guard("a promoted player is refused even on a Loan Officer role")).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
	XPManager.is_branch_manager_unlocked = false

func test_servicing_not_yet_and_too_late_are_unchanged_and_come_after_the_role_check() -> void:
	var loan := late_case(3, 7)
	var servicing := LoanRole.servicing
	PlayerShift.role_today = LOAN
	assert_int(LoanServicing.first_day(loan)).override_failure_message(guard("the window starts the day after the late notice")).is_equal(4)
	assert_int(LoanServicing.last_day(loan)).override_failure_message(guard("the window ends the day before the settling")).is_equal(6)
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 3)).override_failure_message(guard("the day of the notice is NOT_YET")).is_equal(LoanServicing.Refusal.NOT_YET)
	for day: int in [4, 5, 6]:
		assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, day)).override_failure_message(guard("day %d is inside the window" % day)).is_equal(LoanServicing.Refusal.NONE)
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 7)).override_failure_message(guard("the settling day is TOO_LATE")).is_equal(LoanServicing.Refusal.TOO_LATE)
	# The role is checked first: a Teller day is NOT_LOAN_OFFICER whatever the day.
	PlayerShift.role_today = TELLER
	for day: int in [3, 5, 7]:
		assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, day)).override_failure_message(guard("a Teller day is refused for its role before its date (day %d)" % day)).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)

# --- 4. Loan Desk 1's clock-in moves its staff and brings the cover teller ---------------

func test_clocking_in_at_loan_desk_1_sends_its_staff_to_the_break_room_and_brings_the_cover_teller() -> void:
	start_slots_day()
	var staff := room.staff_at(ScheduleManager.SLOT_LOAN_DESK_1)
	assert_object(staff).is_not_null()
	assert_int(staff.state).override_failure_message(guard("before the clock-in Loan Desk 1's staff member is at the desk")).is_equal(StaffNPC.State.AT_DESK)
	assert_bool(room.loan_desk_worker.active).override_failure_message(guard("before the clock-in Loan Desk 1's worker decides applications")).is_true()
	assert_object(room.cover_npc).override_failure_message(guard("no cover teller before the clock-in")).is_null()
	loan_clock_in()
	assert_bool(room.loan_desk_worker.active).override_failure_message(guard("the Loan Desk 1 clock-in stops its staff worker")).is_false()
	assert_int(staff.state).override_failure_message(guard("the Loan Desk 1 clock-in sends its staff member walking to the break room")).is_equal(StaffNPC.State.WALKING)
	staff.finish_route()
	assert_int(staff.state).override_failure_message(guard("and they end up on break")).is_equal(StaffNPC.State.ON_BREAK)
	assert_object(room.cover_npc).override_failure_message(guard("the Loan Desk 1 clock-in brings the cover teller out")).is_not_null()
	assert_bool(room.is_window_covered()).override_failure_message(guard("the Player Teller Window is covered while the player works Loan Desk 1")).is_true()
	room.cover_npc.finish_route()
	assert_int(room.cover_npc.state).override_failure_message(guard("the cover teller ends up at the window")).is_equal(StaffNPC.State.AT_DESK)

func test_clocking_in_at_the_teller_window_does_not_move_loan_staff_or_bring_a_cover_teller() -> void:
	start_slots_day()
	var staff := room.staff_at(ScheduleManager.SLOT_LOAN_DESK_1)
	clock_in()
	assert_object(room.cover_npc).override_failure_message(guard("a Teller clock-in brings no cover teller")).is_null()
	assert_bool(room.is_window_covered()).override_failure_message(guard("the player's own window is not covered on a Teller day")).is_false()
	assert_bool(room.loan_desk_worker.active).override_failure_message(guard("Loan Desk 1's worker keeps deciding on a Teller day")).is_true()
	assert_int(staff.state).override_failure_message(guard("Loan Desk 1's staff member stays at the desk on a Teller day")).is_equal(StaffNPC.State.AT_DESK)

# --- 5. the room's Loan desk gates ------------------------------------------------------

func test_the_loan_desk_opens_nothing_before_the_loan_officer_unlock() -> void:
	XPManager.is_loan_officer_unlocked = false
	room._on_loan_officer_desk_interacted()
	assert_bool(lo.visible).override_failure_message(guard("Loan Desk 1 does not open before the Loan Officer unlock")).is_false()
	room.loan_desk.open_desk()
	assert_bool(lo.visible).override_failure_message(guard("LoanDeskController.open_desk() does nothing before the unlock")).is_false()
	var prompt := room.loan_desk.prompt_text("E")
	assert_bool(prompt.begins_with("%s — unlocks at" % ScheduleManager.SLOT_LOAN_DESK_1)).override_failure_message(guard("the prompt says what unlocks the desk, got: %s" % prompt)).is_true()

func test_a_branch_manager_gets_the_staffed_desk_notice_and_no_loan_screen() -> void:
	XPManager.is_branch_manager_unlocked = true
	room._on_loan_officer_desk_interacted()
	assert_bool(lo.visible).override_failure_message(guard("a promoted player cannot open Loan Desk 1")).is_false()
	assert_bool(room.desk_notice.visible).override_failure_message(guard("a promoted player gets the staffed-desk notice")).is_true()
	var worker := ScheduleManager.get_assigned(ScheduleManager.SLOT_LOAN_DESK_1)
	assert_bool(room.desk_notice_label.text.contains(worker.staff_name)).override_failure_message(guard("the notice names who works the desk, got: %s" % room.desk_notice_label.text)).is_true()
	XPManager.is_branch_manager_unlocked = false

func test_loan_desk_1_refuses_when_todays_role_is_not_loan_officer_and_opens_with_no_role_or_loan_officer() -> void:
	# Changed by desk refusal (Role Selection session 2, approved wording): a
	# desk only starts work for today's role. With no role for today yet (the
	# tests-only fallback) or the Loan Officer's, it opens; a Teller's or a
	# Branch Manager's day is refused with the notice and no screen.
	var refusal := PlayerShift.WRONG_ROLE_TEXT
	for role: PlayerShift.Role in [TELLER, BRANCH_MANAGER]:
		PlayerShift.role_today = role
		room.desk_notice.visible = false
		room._on_loan_officer_desk_interacted()
		assert_bool(lo.visible).override_failure_message(guard("Loan Desk 1 refuses when today's role is not the Loan Officer's (role %d)" % role)).is_false()
		assert_bool(room.desk_notice.visible).override_failure_message(guard("the refusal is shown as a notice (role %d)" % role)).is_true()
		assert_str(room.desk_notice_label.text).override_failure_message(guard("the notice names today's role (role %d)" % role)).is_equal(refusal % PlayerShift.role_title(role))
	for role: PlayerShift.Role in [NO_ROLE, LOAN]:
		PlayerShift.role_today = role
		room._on_loan_officer_desk_interacted()
		assert_bool(lo.visible).override_failure_message(guard("Loan Desk 1 opens with no role chosen, or on a Loan Officer day (role %d)" % role)).is_true()
		lo.hide_screen()

func test_the_loan_officer_unlock_hint_comes_once_when_the_unlock_happens() -> void:
	var hint := HintManager.Hint.LOAN_OFFICER_UNLOCKED
	assert_bool(HintManager.has_shown(hint)).override_failure_message(guard("the unlock hint has not been seen at the start of a career")).is_false()
	XPManager.loan_officer_unlocked.emit()
	assert_bool(HintManager.has_shown(hint)).override_failure_message(guard("the Loan Officer unlock shows its hint through LoanDeskController")).is_true()
	assert_bool(room.hud.show_hint_once(hint)).override_failure_message(guard("the hint is shown once per career")).is_false()

# --- 6. the walk-in runs only while the Loan screen is clocked in ---------------------

func test_the_players_applicant_walks_in_only_while_clocked_in_with_an_application_left() -> void:
	var seat := room.loan_desk.player_seat()
	assert_bool(seat.is_empty()).is_true()
	# Not clocked in: even with an application allowed, nobody walks in.
	lo.applications_per_shift = 1
	room.loan_desk.update_walk_in()
	assert_bool(seat.is_empty()).override_failure_message(guard("update_walk_in() seats nobody while the Loan screen is not clocked in")).is_true()
	lo.applications_per_shift = 0
	start_slots_day()
	loan_clock_in()
	assert_bool(lo.is_clocked_in()).is_true()
	room.loan_desk.update_walk_in()
	assert_bool(seat.is_empty()).override_failure_message(guard("clocked in at Opening there is no application yet, so nobody walks in")).is_true()
	continue_to_slot(DaySchedule.SLOT_9AM)
	assert_int(lo.applications_left()).override_failure_message(guard("the 9 AM slot brings one application")).is_equal(1)
	room.loan_desk.update_walk_in()
	assert_bool(seat.is_empty()).override_failure_message(guard("clocked in with an application left, the pile's next applicant walks in")).is_false()

# --- 7. ShiftSlotAdapter ends Opening on a clock-in at any desk --------------------------

func test_opening_ends_on_a_teller_clock_in() -> void:
	start_slots_day()
	assert_bool(opening_is_waiting()).override_failure_message(guard("Opening waits for the player's clock-in")).is_true()
	clock_in()
	assert_bool(DayFlow.is_between_slots()).override_failure_message(guard("a Teller clock-in ends Opening")).is_true()

func test_opening_ends_on_a_loan_officer_clock_in() -> void:
	start_slots_day()
	assert_bool(opening_is_waiting()).override_failure_message(guard("Opening waits for the player's clock-in")).is_true()
	loan_clock_in()
	assert_bool(DayFlow.is_between_slots()).override_failure_message(guard("a Loan Desk clock-in ends Opening")).is_true()

func test_opening_ends_on_a_branch_manager_clock_in() -> void:
	start_slots_day()
	assert_bool(opening_is_waiting()).override_failure_message(guard("Opening waits for the player's clock-in")).is_true()
	PlayerShift.report_clock_in(BRANCH_MANAGER)
	assert_bool(DayFlow.is_between_slots()).override_failure_message(guard("a Branch Manager clock-in ends Opening")).is_true()

# --- 8. a Teller day, then a Loan day ----------------------------------------------------

## Day 8 with a returned file (back on day 5, two Loan Officer days since: 6 and
## 7), a closing due on day 6, and a late loan whose window is days 8 to 10;
## then a real Teller day (clock in, the 9 AM slot starts, clock out, End of
## Day) and the start of day 9.
func teller_day_with_open_loan_work() -> void:
	GameClock.day = 4
	open_file = open_a_file()
	open_file.return_day = 5
	GameClock.day = 8
	BusinessDay.stats_day = 8
	LoanRole.note_role(6, LOAN)
	LoanRole.note_role(7, LOAN)
	open_closing = LoanRole.closings.open(approved("Guard Closing"), 5, LoanDeskManager.career_seed)
	late_case_loan = late_case(7, 11)
	start_slots_day()
	clock_in()
	continue_to_slot(DaySchedule.SLOT_9AM)
	case_refusal_on_teller_day = LoanRole.servicing.refusal(late_case_loan, LoanServicing.Action.CONTACT, 8)
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()

func test_a_teller_day_is_recorded_and_the_days_after_it_start_from_day_9() -> void:
	await teller_day_with_open_loan_work()
	assert_int(GameClock.day).override_failure_message(guard("the Teller day ended and the next business day started")).is_equal(9)
	assert_int(LoanRole.role_days.get(8, NO_ROLE)).override_failure_message(guard("the Teller day stays recorded as Teller while loan work is open")).is_equal(TELLER)
	assert_int(LoanRole.role_days.get(7, NO_ROLE)).override_failure_message(guard("earlier Loan Officer days stay recorded while a file is open")).is_equal(LOAN)

func test_a_teller_day_leaves_a_returned_file_open_and_its_clock_does_not_tick() -> void:
	await teller_day_with_open_loan_work()
	assert_bool(LoanRole.pipeline.files.has(open_file)).override_failure_message(guard("the file survives a Teller day (not withdrawn at the next Opening)")).is_true()
	assert_int(open_file.loan_officer_days_since_return(9, LoanRole.role_days)).override_failure_message(guard("only the two Loan Officer days (6 and 7) count; the Teller day (8) does not")).is_equal(2)
	assert_bool(open_file.is_overdue(9, LoanRole.role_days)).override_failure_message(guard("the file is not overdue after a Teller day")).is_false()

func test_a_teller_day_leaves_a_closing_open_and_its_lapse_clock_does_not_tick() -> void:
	await teller_day_with_open_loan_work()
	assert_bool(LoanRole.closings.closings.has(open_closing)).override_failure_message(guard("the closing survives a Teller day (not lapsed at the next Opening)")).is_true()
	assert_int(open_closing.loan_officer_days_since_due(9, LoanRole.role_days)).override_failure_message(guard("only the Loan Officer day 7 counts after the due day 6; the Teller day (8) does not")).is_equal(1)
	assert_bool(open_closing.is_overdue(9, LoanRole.role_days)).override_failure_message(guard("the closing is not overdue after a Teller day")).is_false()

func test_a_teller_day_does_not_use_up_a_servicing_window_and_the_loan_day_after_can_act() -> void:
	await teller_day_with_open_loan_work()
	assert_int(case_refusal_on_teller_day).override_failure_message(guard("acting on the Teller day itself is refused as NOT_LOAN_OFFICER")).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
	assert_bool(LoanBookManager.book.has(late_case_loan)).override_failure_message(guard("the case is still in the book after the Teller day's End of Day")).is_true()
	assert_int(LoanServicing.effective_resolve_day(late_case_loan)).override_failure_message(guard("the Teller day pushed the settling day back by one (11 to 12)")).is_equal(12)
	assert_int(LoanServicing.last_day(late_case_loan)).override_failure_message(guard("the window now ends on day 11")).is_equal(11)
	# Back as a Loan Officer on day 9: the case can be acted on.
	loan_clock_in()
	continue_to_slot(DaySchedule.SLOT_9AM)
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_int(LoanRole.role_days.get(9, NO_ROLE)).override_failure_message(guard("the Loan Officer day after a Teller day is recorded as Loan Officer")).is_equal(LOAN)
	assert_int(LoanRole.servicing.refusal(late_case_loan, LoanServicing.Action.CONTACT, 9)).override_failure_message(guard("on the Loan Officer day after, the case can be acted on")).is_equal(LoanServicing.Refusal.NONE)

# --- 9. a day with no clock-in records no role ----------------------------------------------

func test_a_day_the_player_never_clocks_in_records_no_role() -> void:
	open_a_file()
	# Nobody clocks in: Opening is skipped and the test holds the 9 AM slot open
	# (without a hold the empty work slots would pass at once).
	open_work_slot()
	assert_str(String(DayFlow.current_slot().id)).is_equal(String(DaySchedule.SLOT_9AM))
	assert_int(PlayerShift.role_today).override_failure_message(guard("with no clock-in the day has no role")).is_equal(NO_ROLE)
	assert_bool(LoanRole.role_days.has(GameClock.day)).override_failure_message(guard("a work slot starting with no role chosen records nothing")).is_false()
	assert_bool(loan_adapter().is_claimed()).override_failure_message(guard("the Loan adapter claims no slot on a day nobody clocked in")).is_false()
	assert_bool(LoanRole.role_days.is_empty()).override_failure_message(guard("no role at all is recorded for the day")).is_true()
