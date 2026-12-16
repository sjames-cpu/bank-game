extends "res://tests/support/loan/loan_suite.gd"

## Loan servicing and the days the player works as something else: a day
## recorded as another role (a Teller's, a Branch Manager's) does not use up a
## servicing case's act-by window. LoanServicing.effective_resolve_day() pushes
## the settling day back by one for each such day inside the window (a pure
## function of the booked dates and LoanRole.role_days; `resolve_day` itself
## never moves and no BookedLoan field was added), and LoanBookManager.close_day()
## settles a player's loan on that day. LoanRole keeps only the other roles' days
## a case can use when no file or closing is open, so a career that never works
## another role saves what it always did (loan_edge_test checks the file).
##
## Every scenario is a booked HARDSHIP default whose dates are set by hand:
## the late notice on day 3 and the settling on day 7, so the window is days
## 4, 5 and 6 (SERVICING_FIRST_DAY_AFTER_NOTICE and ..._LAST_DAYS_BEFORE_SETTLED
## are 1). The day helpers record the day's role as the room does at a work
## slot's start (LoanRole.note_role()).

const SEED := 20260602
const AMOUNT := 20000.0
const LATE_DAY := 3
const RESOLVE_DAY := 7
const LOAN := PlayerShift.Role.LOAN_OFFICER
const TELLER := PlayerShift.Role.TELLER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const HARDSHIP := LoanServicing.Cause.HARDSHIP
const PLAN := LoanServicing.Action.PAYMENT_PLAN
const CONTACT := LoanServicing.Action.CONTACT

func before_test() -> void:
	await super()
	LoanDeskManager.career_seed = SEED
	LoanConfig.servicing_enabled = true
	PlayerShift.role_today = LOAN

# --- helpers -------------------------------------------------------------------

func reset_scenario() -> void:
	CareerReset.reset_all()
	LoanDeskManager.career_seed = SEED
	BusinessDay.stats_day = 1
	GameClock.day = 1
	LoanConfig.servicing_enabled = true
	PlayerShift.role_today = LOAN
	# No Loan Portfolio Report in these scenarios (one comes every 20 days).
	LoanBookManager.period_first_day = 100000

func fake_loan(id: int) -> BookedLoan:
	var loan := BookedLoan.new()
	loan.loan_id = id
	loan.borrower = "Borrower %d" % id
	loan.purpose = "Auto"
	loan.amount = AMOUNT
	loan.risk_tier = LoanApplication.RiskTier.HIGH
	loan.documents_ok = true
	loan.made_by = LoanBookManager.PLAYER_MAKER
	loan.by_player = true
	loan.made_day = 1
	return loan

func hardship_id() -> int:
	var id := 1
	while id < 6000:
		if LoanServicing.cause_of(fake_loan(id)) == HARDSHIP:
			return id
		id += 1
	fail("no hardship loan number found")
	return 0

func book_with_id(id: int, made_by: String = LoanBookManager.PLAYER_MAKER) -> BookedLoan:
	LoanBookManager.next_loan_id = id
	return LoanBookManager.book_loan("Borrower %d" % id, "Auto", AMOUNT, LoanApplication.RiskTier.HIGH, true, made_by == LoanBookManager.PLAYER_MAKER, made_by, LoanApplication.Collateral.VEHICLE, 18000.0)

## A fresh career with one player's hardship loan whose late notice is on `late`
## and whose settling is on `resolve`.
func window_loan(late: int = LATE_DAY, resolve: int = RESOLVE_DAY) -> BookedLoan:
	reset_scenario()
	var loan := book_with_id(hardship_id())
	loan.late_day = late
	loan.resolve_day = resolve
	return loan

## The day as the room records it (the role at the work slots' start), then its
## End of Day.
func spend_day(day: int, role: PlayerShift.Role) -> void:
	GameClock.day = day
	BusinessDay.stats_day = day
	LoanRole.note_role(day, role)
	PlayerShift.role_today = role
	LoanBookManager.close_day(day)

## Records the role of `day` without closing it (the day is still going on).
func start_day(day: int, role: PlayerShift.Role) -> void:
	GameClock.day = day
	BusinessDay.stats_day = day
	LoanRole.note_role(day, role)
	PlayerShift.role_today = role

## Loan Officer days 1 to `last`.
func loan_days_to(last: int) -> void:
	for day in range(1, last + 1):
		spend_day(day, LOAN)

func through_json(data: Dictionary) -> Dictionary:
	var parsed: Variant = JSON.parse_string(JSON.stringify(data, "", false, true))
	return parsed

func in_book(loan: BookedLoan) -> bool:
	return LoanBookManager.book.has(loan)

func player_stat(key: String) -> float:
	var stats: Dictionary = LoanBookManager.period_stats[LoanBookManager.PLAYER]
	return LoanBookManager.stat(stats, key)

# --- the rule ------------------------------------------------------------------

func test_with_no_other_role_day_the_window_and_the_settling_are_what_they_were() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	assert_int(loan.stage).is_equal(BookedLoan.Stage.LATE_REPORTED)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY)
	assert_int(LoanServicing.first_day(loan)).is_equal(4)
	assert_int(LoanServicing.last_day(loan)).is_equal(6)
	assert_int(LoanServicing.window_length(loan)).is_equal(3)
	for day in range(4, RESOLVE_DAY):
		spend_day(day, LOAN)
		assert_bool(in_book(loan)).override_failure_message("day %d" % day).is_true()
	spend_day(RESOLVE_DAY, LOAN)
	assert_bool(in_book(loan)).is_false()
	# Loan Officer days are never kept: only the other roles' days are, and
	# there were none.
	assert_dict(LoanRole.role_days).is_empty()

func test_one_teller_day_in_the_window_pushes_the_end_back_by_one_day() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(4, LOAN)
	spend_day(5, TELLER)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 1)
	assert_int(LoanServicing.last_day(loan)).is_equal(7)
	assert_int(LoanServicing.window_length(loan)).is_equal(4)
	# The booked date never moves.
	assert_int(loan.resolve_day).is_equal(RESOLVE_DAY)
	spend_day(6, LOAN)
	spend_day(RESOLVE_DAY, LOAN)
	assert_bool(in_book(loan)).is_true()
	spend_day(RESOLVE_DAY + 1, LOAN)
	assert_bool(in_book(loan)).is_false()

func test_several_teller_days_push_it_back_by_as_many() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(4, TELLER)
	spend_day(5, TELLER)
	spend_day(6, TELLER)
	# Each pushes the end back a day, so the day the window would have ended on
	# is itself a Teller day that counts for nothing: 7, 8 and 9 follow.
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 3)
	assert_int(LoanServicing.window_length(loan)).is_equal(6)
	spend_day(7, LOAN)
	spend_day(8, TELLER)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 4)
	assert_bool(in_book(loan)).is_true()
	spend_day(9, LOAN)
	spend_day(10, LOAN)
	assert_bool(in_book(loan)).is_true()
	spend_day(11, LOAN)
	assert_bool(in_book(loan)).is_false()

func test_the_player_cannot_act_on_the_teller_day_but_can_on_the_day_it_gave_back() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(4, LOAN)
	start_day(5, TELLER)
	assert_int(LoanRole.servicing.refusal(loan, PLAN, 5)).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
	LoanBookManager.close_day(5)
	spend_day(6, LOAN)
	# Day 7 was the day after the original last day: before the fix it was too late.
	start_day(7, LOAN)
	assert_int(LoanServicing.last_day(loan)).is_equal(7)
	assert_int(LoanRole.servicing.refusal(loan, PLAN, 7)).is_equal(LoanServicing.Refusal.NONE)
	assert_object(LoanRole.servicing.act(loan, PLAN, 7)).is_not_null()
	var start_score := ScoreManager.total_score
	LoanBookManager.close_day(7)
	assert_int(ScoreManager.total_score - start_score).is_equal(8)
	assert_int(loan.outcome).is_equal(BookedLoan.Outcome.LATE)
	spend_day(8, LOAN)
	assert_bool(in_book(loan)).is_false()
	assert_float(player_stat("late")).is_equal(1.0)

func test_a_teller_day_on_exactly_late_day_plus_one_is_kept_and_extends_the_window() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	start_day(LATE_DAY + 1, TELLER)
	assert_bool(LoanRole.role_days.has(LATE_DAY + 1)).is_true()
	assert_int(LoanServicing.first_day(loan)).is_equal(LATE_DAY + 1)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 1)
	assert_int(LoanServicing.window_length(loan)).is_equal(4)
	# The prune keeps the other roles' days a case can use, and only those:
	# the Loan Officer day after it is not kept.
	LoanBookManager.close_day(LATE_DAY + 1)
	start_day(LATE_DAY + 2, LOAN)
	assert_bool(LoanRole.role_days.has(LATE_DAY + 1)).is_true()
	assert_bool(LoanRole.role_days.has(LATE_DAY + 2)).is_false()
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 1)

func test_a_teller_day_before_late_day_is_pruned_and_changes_nothing() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	# The late notice is the evening of LATE_DAY: the day before it, and that
	# day itself, are not in the window.
	LoanRole.role_days.clear()
	LoanRole.note_role(LATE_DAY - 1, TELLER)
	assert_bool(LoanRole.role_days.has(LATE_DAY - 1)).is_false()
	LoanRole.note_role(LATE_DAY, TELLER)
	assert_bool(LoanRole.role_days.has(LATE_DAY)).is_false()
	assert_dict(LoanRole.role_days).is_empty()
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY)
	# Even a record that is still there (set by hand) is not counted: the walk
	# starts the day after the late notice.
	LoanRole.role_days[LATE_DAY] = TELLER
	LoanRole.role_days[LATE_DAY - 1] = TELLER
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY)
	assert_int(LoanServicing.window_length(loan)).is_equal(3)

func test_a_teller_day_on_or_after_the_settling_day_changes_nothing() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	LoanRole.note_role(RESOLVE_DAY, TELLER)
	LoanRole.note_role(RESOLVE_DAY + 1, TELLER)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY)
	for day in range(4, RESOLVE_DAY):
		spend_day(day, LOAN)
	spend_day(RESOLVE_DAY, TELLER)
	assert_bool(in_book(loan)).is_false()

func test_a_branch_manager_day_counts_the_same_as_a_teller_day() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	assert_bool(LoanServicing.is_other_role_day(5)).is_false()
	LoanRole.note_role(5, BRANCH_MANAGER)
	assert_bool(LoanServicing.is_other_role_day(5)).is_true()
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 1)
	assert_bool(LoanRole.role_days.has(5)).is_true()
	# Any recorded role that is not the Loan Officer's, and no role at all is not one.
	assert_bool(LoanServicing.is_other_role_day(6)).is_false()
	LoanRole.role_days[6] = TELLER
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 2)

func test_a_teller_day_neither_settles_the_case_early_nor_scores() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(4, LOAN)
	var start_score := ScoreManager.total_score
	var start_xp := XPManager.total_xp
	spend_day(5, TELLER)
	spend_day(6, TELLER)
	assert_bool(in_book(loan)).is_true()
	assert_int(ScoreManager.total_score).is_equal(start_score)
	assert_int(XPManager.total_xp).is_equal(start_xp)
	assert_int(LoanBookManager.summary_lines(true).size()).is_equal(0)
	# The day it would have settled on, a Teller day or not, it is still there
	# (days 5, 6 and 7 were all the Teller's: it settles on day 10).
	spend_day(RESOLVE_DAY, TELLER)
	assert_bool(in_book(loan)).is_true()
	assert_float(player_stat("settled_amount")).is_equal(0.0)
	# Left alone, it settles untouched on the effective day, as the booked outcome.
	spend_day(8, LOAN)
	spend_day(9, LOAN)
	assert_bool(in_book(loan)).is_true()
	spend_day(10, LOAN)
	assert_bool(in_book(loan)).is_false()
	assert_float(player_stat("defaulted")).is_equal(1.0)

func test_the_other_roles_days_survive_a_save_and_a_reload() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(4, LOAN)
	spend_day(5, TELLER)
	var loan_id := loan.loan_id
	var expected := LoanServicing.effective_resolve_day(loan)
	assert_int(expected).is_equal(RESOLVE_DAY + 1)
	var saved_role := through_json(LoanRole.save_data())
	var saved_book := through_json(LoanBookManager.save_data())
	assert_bool(saved_role.has(LoanRole.ROLES_KEY)).is_true()
	var saved_days: Dictionary = saved_role[LoanRole.ROLES_KEY]
	assert_array(saved_days.keys()).contains_exactly(["5"])
	CareerReset.reset_all()
	LoanConfig.servicing_enabled = true
	LoanRole.load_data(saved_role)
	LoanBookManager.load_data(saved_book)
	var reloaded := LoanServicing.loan_for(loan_id)
	assert_object(reloaded).is_not_null()
	assert_int(LoanServicing.effective_resolve_day(reloaded)).is_equal(expected)
	assert_int(LoanRole.role_days[5]).is_equal(TELLER)

func test_a_career_that_never_works_another_role_saves_no_role_days_with_a_case_open() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(4, LOAN)
	assert_bool(LoanServicing.is_case(loan)).is_true()
	# Not even once the player has acted on it.
	start_day(5, LOAN)
	assert_object(LoanRole.servicing.act(loan, CONTACT, 5)).is_not_null()
	var saved := LoanRole.save_data()
	assert_bool(saved.has(LoanRole.ROLES_KEY)).is_false()
	assert_bool(saved.has(LoanRole.SERVICING_KEY)).is_true()
	assert_dict(LoanRole.role_days).is_empty()
	# And with nothing done, the role section is exactly what it always was.
	LoanRole.servicing.clear()
	assert_dict(LoanRole.save_data()).is_empty()

func test_replaying_an_end_of_day_never_extends_the_window_twice() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(4, LOAN)
	spend_day(5, TELLER)
	var once := LoanServicing.effective_resolve_day(loan)
	LoanBookManager.close_day(5)
	LoanBookManager.close_day(5)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(once)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(once)
	assert_int(loan.resolve_day).is_equal(RESOLVE_DAY)
	# Noting the same day's role again changes nothing either.
	LoanRole.note_role(5, TELLER)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(once)

func test_a_staff_loan_and_a_loan_that_is_never_late_are_not_affected() -> void:
	reset_scenario()
	var staff := book_with_id(hardship_id(), "Walter Higgins")
	staff.late_day = LATE_DAY
	staff.resolve_day = RESOLVE_DAY
	var on_time := book_with_id(hardship_id() + 1)
	on_time.outcome = BookedLoan.Outcome.ON_TIME
	on_time.late_day = 0
	on_time.resolve_day = 21
	loan_days_to(LATE_DAY)
	LoanRole.note_role(5, TELLER)
	assert_int(LoanServicing.effective_resolve_day(staff)).is_equal(RESOLVE_DAY)
	assert_int(LoanServicing.effective_resolve_day(on_time)).is_equal(21)
	# Nothing needs the Teller day, so nothing keeps or saves it.
	assert_dict(LoanRole.role_days).is_empty()
	assert_bool(LoanRole.save_data().has(LoanRole.ROLES_KEY)).is_false()
	spend_day(RESOLVE_DAY, TELLER)
	assert_bool(in_book(staff)).is_false()

func test_switching_servicing_off_gives_the_booked_days_back() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(5, TELLER)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 1)
	LoanConfig.servicing_enabled = false
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY)
	assert_int(LoanServicing.oldest_window_day()).is_equal(-1)

func test_promotion_and_demotion_start_clean_and_a_branch_manager_has_no_window() -> void:
	var loan := window_loan()
	loan_days_to(LATE_DAY)
	spend_day(5, TELLER)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY + 1)
	LoanRole._on_promoted()
	assert_dict(LoanRole.role_days).is_empty()
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY)
	# A Branch Manager's own days are neither kept nor counted.
	XPManager.is_branch_manager_unlocked = true
	LoanRole.note_role(6, BRANCH_MANAGER)
	assert_dict(LoanRole.role_days).is_empty()
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY)
	assert_bool(LoanRole.save_data().has(LoanRole.ROLES_KEY)).is_false()
	XPManager.is_branch_manager_unlocked = false
	LoanRole._on_demoted()
	assert_dict(LoanRole.role_days).is_empty()
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(RESOLVE_DAY)

# --- settling past the booked period, and the Loan Portfolio Report ----------------------------

func test_a_settling_pushed_past_twenty_days_still_settles_on_its_effective_day() -> void:
	# A default settles at most SETTLE_DAYS after it is made; a Teller day in its
	# window can push it past that, never past the days the player did not work.
	var loan := window_loan(12, 1 + LoanBookManager.SETTLE_DAYS)
	loan_days_to(12)
	spend_day(13, LOAN)
	spend_day(14, TELLER)
	spend_day(15, TELLER)
	var effective := LoanServicing.effective_resolve_day(loan)
	assert_int(effective).is_equal(loan.resolve_day + 2)
	assert_int(effective).is_greater(loan.made_day + LoanBookManager.SETTLE_DAYS)
	for day in range(16, effective):
		spend_day(day, LOAN)
		assert_bool(in_book(loan)).override_failure_message("day %d" % day).is_true()
	spend_day(effective, LOAN)
	assert_bool(in_book(loan)).is_false()
	assert_float(player_stat("defaulted")).is_equal(1.0)

func test_a_loan_pushed_over_a_report_boundary_counts_in_the_next_report_period() -> void:
	var loan := window_loan(15, 20)
	LoanBookManager.period_first_day = 1
	assert_int(LoanBookManager.period_last_day()).is_equal(20)
	for day in range(1, 17):
		spend_day(day, LOAN)
	spend_day(17, TELLER)
	assert_int(LoanServicing.effective_resolve_day(loan)).is_equal(21)
	spend_day(18, LOAN)
	spend_day(19, LOAN)
	# The first period ends on day 20 with the loan still open: its report does
	# not count it, the next period starts on day 21.
	spend_day(20, LOAN)
	assert_int(LoanBookManager.period_first_day).is_equal(21)
	assert_bool(in_book(loan)).is_true()
	assert_float(player_stat("settled_amount")).is_equal(0.0)
	spend_day(21, LOAN)
	assert_bool(in_book(loan)).is_false()
	assert_float(player_stat("settled_amount")).is_equal(AMOUNT)
	assert_float(player_stat("defaulted")).is_equal(1.0)
