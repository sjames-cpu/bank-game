extends "res://tests/support/teller/teller_suite.gd"

## The Loan Officer's day on the REAL path of role selection (Role Selection
## session 2, commit 5): the role is a saved setting (PlayerShift.choose_role()),
## so today's role is known at Opening, before any clock-in. The older
## loan_preselect_guard_test.gd runs in the tests-only fallback (no saved role:
## the first clock-in decides) and still pins that; these tests pin what the
## Loan code does when the role is chosen first:
##
## 1 a saved Loan Officer: the role is today's at Opening, the Teller window
##   refuses, Opening waits for the Loan clock-in
## 2 a saved Loan Officer who skips Opening (F3) and never clocks in: the day is
##   recorded as Loan Officer, the Loan adapter claims nothing
## 3 a saved Teller: the Loan desk refuses, the day is recorded as Teller, a
##   servicing window is pushed back by it and the Loan day after can act
## 4 servicing is open from Opening for a saved Loan Officer (accepted
##   behaviour, pinned); refused for a saved Teller and a promoted player
## 5 the withdrawal at Opening with a saved Loan Officer role (the same result
##   as loan_return_test's "whatever role today turns out to be")
## 6 the board end to end: pick Loan Officer, finish the day, the next Opening
##   makes it today's role and the files' and closings' clocks tick on it
##
## Loan (James) owns this file.

const LOAN := PlayerShift.Role.LOAN_OFFICER
const TELLER := PlayerShift.Role.TELLER
const NO_ROLE := PlayerShift.Role.NONE
const PAY_STUB := LoanRequirements.Item.PAY_STUB

var lo: LoanOfficerScreen

func before_test() -> void:
	await super()
	lo = room.loan_officer_screen
	LoanConfig.closings_enabled = false
	LoanConfig.servicing_enabled = true
	XPManager.is_loan_officer_unlocked = true

func after_test() -> void:
	LoanConfig.closings_enabled = LoanConfig.CLOSINGS_ENABLED_DEFAULT
	LoanConfig.servicing_enabled = LoanConfig.SERVICING_ENABLED_DEFAULT
	RoleSelectScreen.enabled = false
	await super()

# --- helpers -------------------------------------------------------------------

func wrong_role_text(today: PlayerShift.Role) -> String:
	return PlayerShift.WRONG_ROLE_TEXT % PlayerShift.role_title(today)

## The real path: the role is chosen and the day's Opening makes it today's
## (the room's own first day began before the pick, so Opening applies it again).
func work_as(role: PlayerShift.Role) -> void:
	PlayerShift.choose_role(role)
	PlayerShift.new_day()
	room.desk_notice.visible = false

func opening_is_waiting() -> bool:
	return DayFlow.is_running() and not DayFlow.is_between_slots() and DayFlow.current_slot().id == DaySchedule.OPENING

func loan_adapter() -> LoanSlotAdapter:
	return room.get_node("LoanSlotAdapter")

func loan_clock_in() -> void:
	room._on_loan_officer_desk_interacted()
	lo.clock_in_button.pressed.emit()
	lo.hide_screen()

## An open file waiting for documents, so LoanRole keeps every recorded role.
func open_a_file() -> LoanFile:
	var application := LoanDeskManager.generate_application()
	application.applicant_name = "Saved Role File"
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
	var loan := LoanBookManager.book_loan("Saved Role Borrower", "Auto", 20000.0, LoanApplication.RiskTier.HIGH, true, true, LoanBookManager.PLAYER_MAKER, LoanApplication.Collateral.VEHICLE, 18000.0)
	loan.outcome = BookedLoan.Outcome.DEFAULT
	loan.late_day = late_day
	loan.resolve_day = resolve_day
	loan.stage = BookedLoan.Stage.LATE_REPORTED
	return loan

func set_day(day: int) -> void:
	GameClock.day = day
	BusinessDay.stats_day = day

# --- 1. a saved Loan Officer ----------------------------------------------------------------

func test_a_saved_loan_officer_is_one_at_opening_the_teller_window_refuses_and_opening_waits_for_the_loan_clock_in() -> void:
	work_as(LOAN)
	assert_bool(opening_is_waiting()).is_true()
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)
	# The Teller window refuses with the message and starts nothing.
	room._on_teller_desk_interacted()
	assert_bool(room.teller_screen.visible).is_false()
	assert_str(room.desk_notice_label.text).is_equal(wrong_role_text(LOAN))
	room.teller_screen.show_screen(null)
	room.teller_screen.clock_in_button.pressed.emit()
	assert_str(room.teller_screen.error_label.text).is_equal(wrong_role_text(LOAN))
	room.teller_screen.hide_screen()
	assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)
	# Opening is still waiting after the refused attempt.
	assert_bool(opening_is_waiting()).is_true()
	# The Loan clock-in ends it.
	loan_clock_in()
	assert_int(PlayerShift.on_shift).is_equal(LOAN)
	assert_bool(opening_is_waiting()).is_false()
	assert_bool(DayFlow.is_between_slots()).is_true()

# --- 2. Opening skipped with F3, nobody clocks in --------------------------------------------------

func test_a_saved_loan_officer_who_skips_opening_and_never_clocks_in_has_the_day_recorded_and_nothing_claimed() -> void:
	open_a_file()
	work_as(LOAN)
	assert_bool(opening_is_waiting()).is_true()
	# F3 (debug_skip_slot) skips Opening; the test then keeps the 9 AM slot open.
	assert_bool(slot_day().debug_skip_slot()).is_true()
	open_work_slot()
	assert_str(String(DayFlow.current_slot().id)).is_equal(String(DaySchedule.SLOT_9AM))
	assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)
	assert_int(LoanRole.role_days.get(GameClock.day, NO_ROLE)).is_equal(LOAN)
	assert_bool(loan_adapter().is_claimed()).is_false()

# --- 3. a saved Teller -----------------------------------------------------------------------------

func test_a_saved_teller_cannot_use_the_loan_desk_and_the_day_is_recorded_as_teller_and_the_loan_day_after_can_act() -> void:
	set_day(8)
	var loan := late_case(7, 11)
	work_as(TELLER)
	room._on_loan_officer_desk_interacted()
	assert_bool(lo.visible).is_false()
	assert_str(room.desk_notice_label.text).is_equal(wrong_role_text(TELLER))
	assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)
	clock_in()
	continue_to_slot(DaySchedule.SLOT_9AM)
	assert_int(LoanRole.role_days.get(8, NO_ROLE)).is_equal(TELLER)
	assert_int(LoanRole.servicing.refusal(loan, LoanServicing.Action.CONTACT, 8)).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
	# The player changes the role for tomorrow on the board's setting.
	PlayerShift.set_next_role(LOAN)
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()
	assert_int(GameClock.day).is_equal(9)
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	# The Teller day pushed the settling day back by one; the case is still there.
	assert_bool(LoanBookManager.book.has(loan)).is_true()
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(12)
	loan_clock_in()
	continue_to_slot(DaySchedule.SLOT_9AM)
	# A Loan Officer day needs no record for a servicing window (only other-role
	# days are kept), so it is not one of the days that push the window back.
	assert_bool(LoanServicing.is_other_role_day(9)).is_false()
	assert_int(LoanRole.servicing.refusal(loan, LoanServicing.Action.CONTACT, 9)).is_equal(LoanServicing.Refusal.NONE)

# --- 4. servicing from Opening -----------------------------------------------------------------------

func test_servicing_is_open_from_opening_for_a_saved_loan_officer_and_refused_for_a_saved_teller_and_a_promoted_player() -> void:
	set_day(5)
	var loan := late_case(3, 7)
	work_as(LOAN)
	assert_bool(opening_is_waiting()).is_true()
	assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)
	# Accepted behaviour: no clock-in is needed, the role is known at Opening.
	assert_int(LoanRole.servicing.refusal(loan, LoanServicing.Action.CONTACT, 5)).is_equal(LoanServicing.Refusal.NONE)
	room._on_loan_officer_desk_interacted()
	assert_bool(lo.servicing_button.visible).is_true()
	assert_str(lo.servicing_button.text).is_equal("Loans needing attention (1)")
	lo.hide_screen()
	# A saved Teller is refused.
	work_as(TELLER)
	assert_int(LoanRole.servicing.refusal(loan, LoanServicing.Action.CONTACT, 5)).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
	# So is a promoted player, whatever the day's role.
	work_as(LOAN)
	XPManager.is_branch_manager_unlocked = true
	assert_int(LoanRole.servicing.refusal(loan, LoanServicing.Action.CONTACT, 5)).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
	XPManager.is_branch_manager_unlocked = false

# --- 5. the withdrawal at Opening ----------------------------------------------------------------------

func test_the_withdrawal_at_opening_with_a_saved_loan_officer_does_not_count_today_and_changes_nothing() -> void:
	# loan_return_test's case, with the role chosen first: today's role is Loan
	# Officer at Opening but the day isn't recorded, so the three days before it
	# (back on day 5, Loan Officer days 6, 7 and 8) are what withdraws the file.
	set_day(5)
	var file := open_a_file()
	file.return_day = 5
	for day: int in [6, 7, 8]:
		LoanRole.note_role(day, LOAN)
	work_as(LOAN)
	var start := Vector2i(ScoreManager.total_score, ReputationManager.reputation)
	BusinessDay.stats_day = 8
	BusinessDay.start_next_day()
	assert_int(GameClock.day).is_equal(9)
	slot_day().start_day()
	assert_bool(DayFlow.is_running()).is_true()
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_bool(LoanRole.role_days.has(9)).is_false()
	var change := Vector2i(ScoreManager.total_score, ReputationManager.reputation) - start
	assert_vector(change).is_equal(Vector2i(LoanConfig.WITHDRAWN_SCORE, LoanConfig.WITHDRAWN_REPUTATION))
	assert_bool(LoanRole.pipeline.is_empty()).is_true()

# --- 6. the board end to end ----------------------------------------------------------------------------

func test_a_role_picked_on_the_board_is_todays_next_morning_and_the_loan_clocks_tick_on_it() -> void:
	RoleSelectScreen.enabled = true
	# The file was asked for on day 4 (LoanRole keeps the recorded roles from then).
	set_day(4)
	var file := open_a_file()
	file.return_day = 5
	set_day(8)
	LoanRole.note_role(6, LOAN)
	LoanRole.note_role(7, LOAN)
	var closing := LoanRole.closings.open(approved("Saved Role Closing"), 5, LoanDeskManager.career_seed)
	work_as(TELLER)
	# The board: pick Loan Officer for tomorrow.
	room.schedule_board.interacted.emit()
	room.schedule_board_screen.cards.button(LOAN).pressed.emit()
	room.schedule_board_screen.hide_screen()
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	assert_int(PlayerShift.next_role).is_equal(LOAN)
	clock_in()
	continue_to_slot(DaySchedule.SLOT_9AM)
	assert_int(LoanRole.role_days.get(8, NO_ROLE)).is_equal(TELLER)
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()
	# The next Opening: no role select (the role is saved), Loan Officer is today's.
	assert_int(GameClock.day).is_equal(9)
	assert_bool(slot_day().is_role_select_pending()).is_false()
	assert_bool(opening_is_waiting()).is_true()
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_int(PlayerShift.current_role).is_equal(LOAN)
	# The Teller day did not tick the clocks.
	assert_int(file.loan_officer_days_since_return(9, LoanRole.role_days)).is_equal(2)
	assert_int(closing.loan_officer_days_since_due(9, LoanRole.role_days)).is_equal(1)
	# The Loan day does, once its work slots start.
	loan_clock_in()
	continue_to_slot(DaySchedule.SLOT_9AM)
	assert_int(LoanRole.role_days.get(9, NO_ROLE)).is_equal(LOAN)
	# (A day counts once it is over: from day 10 on, as for any Loan Officer day.)
	assert_int(file.loan_officer_days_since_return(10, LoanRole.role_days)).is_equal(3)
	assert_int(closing.loan_officer_days_since_due(10, LoanRole.role_days)).is_equal(2)
