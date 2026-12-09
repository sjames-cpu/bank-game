extends "res://tests/support/loan/loan_suite.gd"

## Part 2 of loan servicing: the player's actions take effect at End of Day, with
## the switch on (LoanConfig.servicing_enabled; the loan suite puts it back to off
## after every test). LoanBookManager.close_day() first applies the day's records
## (LoanServicing.apply_day()) to the loans' own fields, then settles as ever; the
## day's Score is applied once, and the End of Day lines say what happened.
## Covered: every cause and action row through the real close_day (outcome, loss,
## dates, statistics, Score, XP, lines), the books staying balanced, replays and
## reloads, nothing applied twice, the report and the Regional lending quality
## seeing the results, the End of Day through the room, going home early, a day
## with no servicing, promotion, and the switch off.

const SEED := 20260602
const AMOUNT := 20000.0
## A $20,000 auto loan with a $18,000 vehicle behind it loses 46% on a default.
const NATURAL_LOSS := 9200.0
const CONCESSION := 800.0
const RECOVERED_LOSS := 6900.0
const PLAN_ON_CANNOT_LOSS := 10000.0
const OLD_SAVES := "res://tests/data/old_saves/"
const MAIN_SECTIONS := "res://tests/data/loan/loan_sections_on_main.json"

const FORGOT := LoanServicing.Cause.FORGOT
const HARDSHIP := LoanServicing.Cause.HARDSHIP
const CANNOT := LoanServicing.Cause.CANNOT_PAY
const CONTACT := LoanServicing.Action.CONTACT
const REMINDER := LoanServicing.Action.REMINDER
const PLAN := LoanServicing.Action.PAYMENT_PLAN
const COLLECTIONS := LoanServicing.Action.COLLECTIONS
const LATE := BookedLoan.Outcome.LATE
const DEFAULT := BookedLoan.Outcome.DEFAULT

func before_test() -> void:
	await super()
	LoanDeskManager.career_seed = SEED
	LoanConfig.servicing_enabled = true
	PlayerShift.role_today = PlayerShift.Role.LOAN_OFFICER

# --- helpers -------------------------------------------------------------------

## A fresh career on day 1 with servicing on and this suite's seed.
func reset_scenario() -> void:
	CareerReset.reset_all()
	LoanDeskManager.career_seed = SEED
	BusinessDay.stats_day = 1
	GameClock.day = 1
	LoanConfig.servicing_enabled = true
	PlayerShift.role_today = PlayerShift.Role.LOAN_OFFICER
	# No Loan Portfolio Report in these scenarios (one comes every 20 days).
	LoanBookManager.period_first_day = 100000

func through_json(data: Dictionary) -> Dictionary:
	var parsed: Variant = JSON.parse_string(JSON.stringify(data, "", false, true))
	return parsed

## A loan object that is not in the book, made the way every loan here is.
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

func ids_with_cause(cause: LoanServicing.Cause, count: int) -> Array[int]:
	var found: Array[int] = []
	var id := 1
	while found.size() < count and id < 6000:
		if LoanServicing.cause_of(fake_loan(id)) == cause:
			found.append(id)
		id += 1
	assert_int(found.size()).is_equal(count)
	return found

## Books the player's loan under `id` (made on day 1).
func book_with_id(id: int, made_by: String = LoanBookManager.PLAYER_MAKER) -> BookedLoan:
	LoanBookManager.next_loan_id = id
	return LoanBookManager.book_loan("Borrower %d" % id, "Auto", AMOUNT, LoanApplication.RiskTier.HIGH, true, made_by == LoanBookManager.PLAYER_MAKER, made_by, LoanApplication.Collateral.VEHICLE, 18000.0)

## The only loan in the book, with the cause wanted.
func single_case(cause: LoanServicing.Cause) -> BookedLoan:
	return book_with_id(ids_with_cause(cause, 1)[0])

## End of Day for `day` (the loan book's part of it).
func close(day: int) -> void:
	GameClock.day = day
	BusinessDay.stats_day = day
	LoanBookManager.close_day(day)

## End of Day for each day up to the one the late notice is given on.
func reach_notice(loan: BookedLoan) -> void:
	for day in range(1, loan.late_day + 1):
		close(day)
	assert_int(loan.stage).is_equal(BookedLoan.Stage.LATE_REPORTED)

func player_stat(key: String) -> float:
	var stats: Dictionary = LoanBookManager.period_stats[LoanBookManager.PLAYER]
	return LoanBookManager.stat(stats, key)

func servicing_lines() -> Array[String]:
	var found: Array[String] = []
	for line in LoanBookManager.summary_lines(true):
		if line.begins_with("Servicing:") or line.begins_with("Rescued:") or line.begins_with("Recovered:") or line.begins_with("Referred early:") or line.begins_with("Payment plan:"):
			found.append(line)
	return found

# --- every cause and action, through the real close_day -----------------------------------------

## [cause, action, outcome after, loss after, Score, the line after the count].
func rows() -> Array[Array]:
	return [
		[FORGOT, CONTACT, LATE, 0.0, 0, ""],
		[FORGOT, REMINDER, LATE, 0.0, 2, ""],
		[FORGOT, PLAN, LATE, CONCESSION, -2, "Payment plan: "],
		[FORGOT, COLLECTIONS, DEFAULT, RECOVERED_LOSS, -4, "Referred early: "],
		[HARDSHIP, CONTACT, DEFAULT, NATURAL_LOSS, 0, ""],
		[HARDSHIP, REMINDER, DEFAULT, NATURAL_LOSS, -1, ""],
		[HARDSHIP, PLAN, LATE, CONCESSION, 8, "Rescued: "],
		[HARDSHIP, COLLECTIONS, DEFAULT, RECOVERED_LOSS, -4, "Referred early: "],
		[CANNOT, CONTACT, DEFAULT, NATURAL_LOSS, 0, ""],
		[CANNOT, REMINDER, DEFAULT, NATURAL_LOSS, -1, ""],
		[CANNOT, PLAN, DEFAULT, PLAN_ON_CANNOT_LOSS, -2, "Payment plan: "],
		[CANNOT, COLLECTIONS, DEFAULT, RECOVERED_LOSS, 8, "Recovered: "],
	]

func test_every_cause_and_action_row_through_the_real_close_day() -> void:
	for row in rows():
		reset_scenario()
		var cause: LoanServicing.Cause = row[0]
		var action: LoanServicing.Action = row[1]
		var outcome: int = row[2]
		var loss: float = row[3]
		var score: int = row[4]
		var result_prefix: String = row[5]
		var label := "cause %d, action %d" % [cause, action]
		var loan := single_case(cause)
		var natural_outcome := loan.outcome
		var natural_resolve := loan.resolve_day
		var natural_late := loan.late_day
		reach_notice(loan)
		var day := LoanServicing.first_day(loan)
		var start_score := ScoreManager.total_score
		var start_xp := XPManager.total_xp
		assert_object(LoanRole.servicing.act(loan, action, day)).override_failure_message(label).is_not_null()
		# Nothing at once: the action is only a record until End of Day.
		assert_int(loan.outcome).override_failure_message(label).is_equal(natural_outcome)
		assert_float(loan.loss).override_failure_message(label).is_equal(cause_natural_loss(cause))
		assert_int(ScoreManager.total_score).is_equal(start_score)
		close(day)
		assert_int(loan.outcome).override_failure_message("%s: outcome" % label).is_equal(outcome)
		assert_float(loan.loss).override_failure_message("%s: loss" % label).is_equal(loss)
		# The dates don't move.
		assert_int(loan.resolve_day).override_failure_message(label).is_equal(natural_resolve)
		assert_int(loan.late_day).is_equal(natural_late)
		assert_int(ScoreManager.total_score - start_score).override_failure_message("%s: Score" % label).is_equal(score)
		assert_int(XPManager.total_xp - start_xp).override_failure_message("%s: XP" % label).is_equal(maxi(-start_xp, score * XPManager.XP_PER_SCORE_POINT))
		# The End of Day's lines.
		var lines := servicing_lines()
		var count_line := "Servicing: 1 action, no change to Score" if score == 0 else "Servicing: 1 action, %+d Score" % score
		assert_str(lines[0]).override_failure_message(label).is_equal(count_line)
		if result_prefix == "":
			assert_int(lines.size()).override_failure_message(label).is_equal(1)
		else:
			assert_int(lines.size()).override_failure_message(label).is_equal(2)
			assert_str(lines[1]).override_failure_message(label).starts_with(result_prefix)
			assert_str(lines[1]).contains(loan.label())
		# Nothing settles before its day: the loan is still in the book.
		assert_array(LoanBookManager.book).contains([loan])
		for between in range(day + 1, natural_resolve):
			close(between)
			assert_int(loan.outcome).is_equal(outcome)
			assert_float(loan.loss).is_equal(loss)
		# It settles as what it became.
		close(natural_resolve)
		assert_array(LoanBookManager.book).is_empty()
		assert_float(player_stat("lent")).is_equal(AMOUNT)
		assert_float(player_stat("settled_amount")).is_equal(AMOUNT)
		assert_float(player_stat("defaulted")).is_equal(1.0 if outcome == DEFAULT else 0.0)
		assert_float(player_stat("late")).is_equal(1.0 if outcome == LATE else 0.0)
		assert_float(player_stat("on_time")).is_equal(0.0)
		assert_float(player_stat("losses")).override_failure_message("%s: losses" % label).is_equal(loss)
		var events: Array[String] = []
		for event in LoanBookManager.today_events:
			var text: String = event["text"]
			events.append(text)
		var expected_event := "%s: defaulted — %s written off" % [loan.label(), LoanApplication.dollars(loss)] if outcome == DEFAULT else ("%s: caught up on payments (%s given up under the payment plan)" % [loan.label(), LoanApplication.dollars(loss)] if loss > 0.0 else "%s: caught up on payments" % loan.label())
		assert_array(events).override_failure_message("%s: %s" % [label, str(events)]).contains([expected_event])

## What a loan with this cause loses booked, before any servicing.
func cause_natural_loss(cause: LoanServicing.Cause) -> float:
	return 0.0 if cause == FORGOT else NATURAL_LOSS

# --- the books stay balanced -------------------------------------------------------------------------

## Books a mixed set of the player's loans (all made on day 1), works them with
## `policy` ("none", "right": the best action for each cause, or "wrong": a
## referral to the recovery team on every case) and settles them all. Returns what
## the books say and what the loans were when they settled.
func run_book(policy: String) -> Dictionary:
	reset_scenario()
	var ids: Array[int] = []
	var causes: Dictionary = {}
	for cause: LoanServicing.Cause in [FORGOT, HARDSHIP, CANNOT]:
		var wanted: int = 10 if cause == FORGOT else (5 if cause == HARDSHIP else 3)
		for id in ids_with_cause(cause, wanted):
			ids.append(id)
			causes[id] = cause
	var action_for := {FORGOT: REMINDER, HARDSHIP: PLAN, CANNOT: COLLECTIONS}
	var loans: Array[BookedLoan] = []
	var settled := {"count": 0, "amount": 0.0, "loss": 0.0, "defaulted": 0, "late": 0}
	for day in range(1, 41):
		GameClock.day = day
		BusinessDay.stats_day = day
		# One loan is made each day, so the cases open on different days.
		if day <= ids.size():
			loans.append(book_with_id(ids[day - 1]))
		# What each loan is when its day comes (applying always comes first).
		for loan in loans:
			if loan.resolve_day == day:
				settled["count"] += 1
				settled["amount"] += loan.amount
				settled["loss"] += loan.loss
				if loan.outcome == DEFAULT:
					settled["defaulted"] += 1
				else:
					settled["late"] += 1
		if policy != "none":
			for loan in loans:
				var action: LoanServicing.Action = COLLECTIONS if policy == "wrong" else action_for[causes[loan.loan_id]]
				if LoanRole.servicing.actions_for(loan.loan_id).is_empty():
					LoanRole.servicing.act(loan, action, day)
		LoanBookManager.close_day(day)
	assert_array(LoanBookManager.book).is_empty()
	var stats: Dictionary = LoanBookManager.period_stats[LoanBookManager.PLAYER]
	# Every loan here is HIGH risk, so the rating's exposure part is 0 for every
	# policy (servicing happens after the loan is made and cannot change it) and
	# would cap them all at 10: what is compared is what servicing can change.
	var serviced := stats.duplicate()
	serviced.erase(LoanBookManager.RISKY_KEY)
	var rating := LoanBookManager.rate(serviced)
	return {"stats": stats.duplicate(), "settled": settled, "rating": rating, "loans": loans.size(), "score": ScoreManager.total_score}

## The same loans, all made on day 1 and worked on days 1 to 9 (two a day), then
## the player is promoted and they settle on day 30, so the Regional review's window
## is the one collecting what they turn out as.
func run_regional(policy: String) -> Dictionary:
	reset_scenario()
	var work: Array[Array] = []
	var action_for := {FORGOT: REMINDER, HARDSHIP: PLAN, CANNOT: COLLECTIONS}
	for cause: LoanServicing.Cause in [FORGOT, HARDSHIP, CANNOT]:
		var wanted: int = 10 if cause == FORGOT else (5 if cause == HARDSHIP else 3)
		for id in ids_with_cause(cause, wanted):
			var loan := book_with_id(id)
			loan.stage = BookedLoan.Stage.LATE_REPORTED
			loan.late_day = 0
			loan.resolve_day = 30
			work.append([loan, action_for[cause]])
	for day in range(1, 10):
		GameClock.day = day
		BusinessDay.stats_day = day
		if policy != "none":
			for item in work:
				var loan: BookedLoan = item[0]
				var action: LoanServicing.Action = COLLECTIONS if policy == "wrong" else item[1]
				if LoanRole.servicing.actions_for(loan.loan_id).is_empty():
					LoanRole.servicing.act(loan, action, day)
		LoanBookManager.close_day(day)
	XPManager.is_branch_manager_unlocked = true
	RegionalManager.window_first_day = 1
	close(30)
	assert_array(LoanBookManager.book).is_empty()
	return RegionalManager._lending_area()

func test_settled_amount_lent_and_losses_stay_balanced_whatever_the_player_does() -> void:
	for policy: String in ["none", "right", "wrong"]:
		var run := run_book(policy)
		var stats: Dictionary = run["stats"]
		var settled: Dictionary = run["settled"]
		var loan_count: int = run["loans"]
		assert_int(loan_count).is_equal(18)
		assert_int(settled["count"]).override_failure_message(policy).is_equal(18)
		# Every loan settled once, and the books say what the loans were.
		assert_float(LoanBookManager.stat(stats, "lent")).override_failure_message(policy).is_equal(AMOUNT * 18.0)
		assert_float(LoanBookManager.stat(stats, "settled_amount")).override_failure_message(policy).is_equal(AMOUNT * 18.0)
		assert_float(LoanBookManager.stat(stats, "settled_amount")).is_equal(settled["amount"])
		assert_float(LoanBookManager.stat(stats, "losses")).override_failure_message(policy).is_equal(settled["loss"])
		var settled_defaulted: int = settled["defaulted"]
		var settled_late: int = settled["late"]
		assert_float(LoanBookManager.stat(stats, "defaulted")).is_equal(float(settled_defaulted))
		assert_float(LoanBookManager.stat(stats, "late")).is_equal(float(settled_late))
		assert_float(LoanBookManager.stat(stats, "on_time") + LoanBookManager.stat(stats, "late") + LoanBookManager.stat(stats, "defaulted")).is_equal(18.0)
		# Losses never exceed what was settled, and what the branch sees is the player's.
		assert_float(LoanBookManager.stat(stats, "losses")).is_less_equal(LoanBookManager.stat(stats, "settled_amount"))
		# The branch's figures are the player's (no staff loans here).
		var branch: Dictionary = LoanBookManager.period_stats[LoanBookManager.BRANCH]
		for key: String in ["lent", "settled_amount", "losses", "defaulted", "late", "on_time", "made"]:
			assert_float(LoanBookManager.stat(branch, key)).override_failure_message("%s %s" % [policy, key]).is_equal(LoanBookManager.stat(stats, key))

func test_the_report_and_the_regional_lending_quality_see_the_better_and_the_worse_results() -> void:
	var none := run_book("none")
	var right := run_book("right")
	var wrong := run_book("wrong")
	var none_stats: Dictionary = none["stats"]
	var right_stats: Dictionary = right["stats"]
	var wrong_stats: Dictionary = wrong["stats"]
	# Right actions rescue hardships and recover on those who cannot pay: fewer defaults, less lost.
	assert_float(LoanBookManager.stat(right_stats, "defaulted")).is_less(LoanBookManager.stat(none_stats, "defaulted"))
	assert_float(LoanBookManager.stat(right_stats, "losses")).is_less(LoanBookManager.stat(none_stats, "losses"))
	# Referring every case turns the forgetful into defaults: more of both.
	assert_float(LoanBookManager.stat(wrong_stats, "defaulted")).is_greater(LoanBookManager.stat(none_stats, "defaulted"))
	assert_float(LoanBookManager.stat(wrong_stats, "losses")).is_greater(LoanBookManager.stat(none_stats, "losses"))
	# The lending quality the Loan Portfolio Report and the Regional review rate.
	var none_rating: Dictionary = none["rating"]
	var right_rating: Dictionary = right["rating"]
	var wrong_rating: Dictionary = wrong["rating"]
	var none_score: float = none_rating["score"]
	var right_score: float = right_rating["score"]
	var wrong_score: float = wrong_rating["score"]
	print("servicing: lending quality, no servicing %.1f, right actions %.1f, referring every case %.1f (defaults %d/%d/%d)" % [none_score, right_score, wrong_score, roundi(LoanBookManager.stat(none_stats, "defaulted")), roundi(LoanBookManager.stat(right_stats, "defaulted")), roundi(LoanBookManager.stat(wrong_stats, "defaulted"))])
	assert_float(right_score).is_greater(none_score + 10.0)
	assert_float(wrong_score).is_less_equal(none_score)
	# The Score: right actions earned, referring everything cost.
	var right_points: int = right["score"]
	var wrong_points: int = wrong["score"]
	var none_points: int = none["score"]
	assert_int(none_points).is_equal(0)
	assert_int(right_points).is_equal(10 * 2 + 5 * 8 + 3 * 8)
	assert_int(wrong_points).is_equal(10 * -4 + 5 * -4 + 3 * 8)

func test_the_regional_lending_quality_sees_the_better_and_the_worse_results() -> void:
	var none := run_regional("none")
	var right := run_regional("right")
	var wrong := run_regional("wrong")
	var none_rated: bool = none["rated"]
	assert_bool(none_rated).is_true()
	var none_score: float = none["score"]
	var right_score: float = right["score"]
	var wrong_score: float = wrong["score"]
	print("servicing: Regional lending quality, no servicing %.1f, right actions %.1f, referring every case %.1f" % [none_score, right_score, wrong_score])
	assert_float(right_score).is_greater(none_score + 10.0)
	assert_float(wrong_score).is_less_equal(none_score)

# --- when things are applied and how often --------------------------------------------------------------

func test_an_action_on_the_last_actionable_day_applies_that_night_and_settles_the_next_day() -> void:
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var last := LoanServicing.last_day(loan)
	assert_int(last).is_equal(loan.resolve_day - 1)
	for day in range(LoanServicing.first_day(loan), last):
		close(day)
	assert_int(loan.outcome).is_equal(DEFAULT)
	assert_object(LoanRole.servicing.act(loan, PLAN, last)).is_not_null()
	close(last)
	assert_int(loan.outcome).is_equal(LATE)
	assert_float(loan.loss).is_equal(CONCESSION)
	assert_array(LoanBookManager.book).contains([loan])
	close(loan.resolve_day)
	assert_array(LoanBookManager.book).is_empty()
	assert_float(player_stat("late")).is_equal(1.0)
	assert_float(player_stat("defaulted")).is_equal(0.0)

func test_two_actions_on_one_case_across_two_days_apply_each_night() -> void:
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var first := LoanServicing.first_day(loan)
	var start := ScoreManager.total_score
	LoanRole.servicing.act(loan, REMINDER, first)
	close(first)
	assert_int(ScoreManager.total_score - start).is_equal(-1)
	assert_int(loan.outcome).is_equal(DEFAULT)
	assert_float(loan.loss).is_equal(NATURAL_LOSS)
	LoanRole.servicing.act(loan, PLAN, first + 1)
	close(first + 1)
	# The second night adds only the second day's Score, and the loan is rescued
	# (the reminder's day is not paid for twice, nor is the plan's concession doubled).
	assert_int(ScoreManager.total_score - start).is_equal(-1 + 8)
	assert_int(loan.outcome).is_equal(LATE)
	assert_float(loan.loss).is_equal(CONCESSION)
	assert_array(servicing_lines()).is_equal(["Servicing: 1 action, +8 Score", "Rescued: %s (payment plan, 4%% concession)" % loan.label()])

func test_nothing_is_applied_twice() -> void:
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var day := LoanServicing.first_day(loan)
	var start := ScoreManager.total_score
	LoanRole.servicing.act(loan, PLAN, day)
	close(day)
	assert_int(ScoreManager.total_score - start).is_equal(8)
	# The same End of Day again does nothing: no more Score, the same loan.
	LoanBookManager.close_day(day)
	assert_int(ScoreManager.total_score - start).is_equal(8)
	assert_float(loan.loss).is_equal(CONCESSION)
	# A day with no new actions adds nothing and leaves the result alone.
	close(day + 1)
	assert_int(ScoreManager.total_score - start).is_equal(8)
	assert_int(loan.outcome).is_equal(LATE)
	assert_float(loan.loss).is_equal(CONCESSION)
	assert_array(servicing_lines()).is_empty()
	# And the records of an earlier day, applied again with a new action on the
	# same loan, change nothing already applied (a reminder after the plan: only its own Score).
	assert_int(LoanServicing.window_length(loan)).is_greater_equal(4)
	LoanRole.servicing.act(loan, REMINDER, day + 2)
	close(day + 2)
	assert_int(ScoreManager.total_score - start).is_equal(8 - 1)
	assert_float(loan.loss).is_equal(CONCESSION)

func test_a_loan_that_settles_the_same_night_is_applied_first() -> void:
	# A loan whose day comes round at the same End of Day as the action (the window
	# normally ends the day before): the action is applied before it settles.
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var day := LoanServicing.first_day(loan)
	LoanRole.servicing.act(loan, PLAN, day)
	loan.resolve_day = day
	close(day)
	assert_array(LoanBookManager.book).is_empty()
	assert_float(player_stat("late")).is_equal(1.0)
	assert_float(player_stat("defaulted")).is_equal(0.0)
	assert_float(player_stat("losses")).is_equal(CONCESSION)

func test_a_staff_loan_and_a_loan_that_is_not_late_yet_are_never_touched() -> void:
	var staff_loan := book_with_id(ids_with_cause(HARDSHIP, 1)[0], "Ava Cole")
	reach_notice(staff_loan)
	var day := LoanServicing.first_day(staff_loan)
	LoanRole.servicing.records.append(LoanServicingRecord.make(staff_loan.loan_id, PLAN, day))
	var start := ScoreManager.total_score
	close(day)
	assert_int(staff_loan.outcome).is_equal(DEFAULT)
	assert_float(staff_loan.loss).is_equal(NATURAL_LOSS)
	assert_int(ScoreManager.total_score).is_equal(start)
	assert_array(servicing_lines()).is_empty()

func test_the_day_with_several_decisive_results_shows_a_few_lines_and_how_many_more() -> void:
	# The daily cap of two keeps this rare; the records are put in directly.
	var ids := ids_with_cause(CANNOT, 5)
	var loans: Array[BookedLoan] = []
	for id in ids:
		loans.append(book_with_id(id))
	for loan in loans:
		loan.stage = BookedLoan.Stage.LATE_REPORTED
		loan.late_day = 0
		loan.resolve_day = 9
		LoanRole.servicing.records.append(LoanServicingRecord.make(loan.loan_id, COLLECTIONS, 1))
	close(1)
	var lines := servicing_lines()
	assert_str(lines[0]).is_equal("Servicing: 5 actions, +40 Score")
	assert_int(lines.size()).is_equal(1 + LoanConfig.SERVICING_MAX_RESULT_LINES)
	assert_array(Array(LoanRole.servicing.log_lines)).contains(["… and 2 more"])
	assert_int(LoanRole.servicing.log_lines.size()).is_equal(1 + LoanConfig.SERVICING_MAX_RESULT_LINES + 1)

# --- replays, reloads and mid-day quits ---------------------------------------------------------------------

func state_of(loan: BookedLoan) -> Array:
	return [loan.outcome, loan.loss, loan.resolve_day, loan.stage, ScoreManager.total_score, XPManager.total_xp, player_stat("losses")]

func test_quitting_mid_day_and_replaying_gives_the_same_results_and_scores_once() -> void:
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var day := LoanServicing.first_day(loan)
	# The save a day starts from (the only one a player can come back to).
	var start_of_day := through_json(SaveGame.capture())
	LoanRole.servicing.act(loan, PLAN, day)
	close(day)
	var first_time := state_of(loan)
	var first_lines := servicing_lines()
	assert_int(loan.outcome).is_equal(LATE)
	# Quit mid-day, come back to the start of that day, and play it again.
	CareerReset.reset_all()
	SaveGame.restore(start_of_day)
	LoanConfig.servicing_enabled = true
	PlayerShift.role_today = PlayerShift.Role.LOAN_OFFICER
	var replayed: BookedLoan = LoanServicing.loan_for(loan.loan_id)
	assert_object(replayed).is_not_null()
	# Nothing of the quit day came back: no record, the loan as it was.
	assert_bool(LoanRole.servicing.has_data()).is_false()
	assert_int(replayed.outcome).is_equal(DEFAULT)
	assert_float(replayed.loss).is_equal(NATURAL_LOSS)
	GameClock.day = day
	BusinessDay.stats_day = day
	assert_int(LoanBookManager.last_closed_day).is_equal(day - 1)
	var score_at_start := ScoreManager.total_score
	LoanRole.servicing.act(replayed, PLAN, day)
	close(day)
	assert_array(state_of(replayed)).is_equal(first_time)
	assert_array(servicing_lines()).is_equal(first_lines)
	assert_int(ScoreManager.total_score - score_at_start).is_equal(8)

func test_a_save_after_end_of_day_keeps_the_result_the_lines_and_the_records() -> void:
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var day := LoanServicing.first_day(loan)
	LoanRole.servicing.act(loan, REMINDER, day)
	LoanRole.servicing.act(loan, PLAN, day)
	close(day)
	var lines := servicing_lines()
	assert_int(lines.size()).is_equal(2)
	var state := state_of(loan)
	var career := through_json(SaveGame.capture())
	# The save holds the servicing key (records and the day's lines) and no new key elsewhere.
	var saved_roles := SaveGame.dict_of(SaveGame.dict_of(career, "roles"), "loan")
	var saved := SaveGame.dict_of(saved_roles, LoanRole.SERVICING_KEY)
	assert_int(SaveGame.array_of(saved, "records").size()).is_equal(2)
	assert_int(SaveGame.int_of(SaveGame.dict_of(saved, "log"), "day", 0)).is_equal(day)
	CareerReset.reset_all()
	SaveGame.restore(career)
	LoanConfig.servicing_enabled = true
	var loaded: BookedLoan = LoanServicing.loan_for(loan.loan_id)
	GameClock.day = day
	assert_array(state_of(loaded)).is_equal(state)
	# An End of Day that is shown again after a reload shows the same lines.
	assert_array(servicing_lines()).is_equal(lines)
	# The day is not closed twice, and the next day does not score the day's actions again.
	var score := ScoreManager.total_score
	LoanBookManager.close_day(day)
	assert_int(ScoreManager.total_score).is_equal(score)
	close(day + 1)
	assert_int(ScoreManager.total_score).is_equal(score)
	assert_int(loaded.outcome).is_equal(LATE)
	assert_float(loaded.loss).is_equal(CONCESSION)
	assert_array(servicing_lines()).is_empty()
	# The old day's lines are gone from the next save once there is nothing left to say.
	LoanRole.servicing.prune()
	close(loaded.resolve_day)
	assert_array(LoanBookManager.book).is_empty()
	assert_bool(LoanRole.servicing.records.is_empty()).is_true()
	close(loaded.resolve_day + 1)
	assert_bool(LoanRole.servicing.has_data()).is_false()
	assert_bool(LoanRole.save_data().has(LoanRole.SERVICING_KEY)).is_false()

# --- through the room's End of Day ---------------------------------------------------------------------------

## A hardship case whose window includes today (day 1), in the book.
func case_open_today() -> BookedLoan:
	var loan := single_case(HARDSHIP)
	loan.stage = BookedLoan.Stage.LATE_REPORTED
	loan.late_day = 0
	loan.resolve_day = 8
	return loan

func test_the_rooms_end_of_day_applies_scores_once_and_shows_the_lines() -> void:
	var loan := case_open_today()
	LoanRole.servicing.act(loan, PLAN, GameClock.day)
	var start := ScoreManager.total_score
	open_work_slot()
	to_closing()
	await run_end_of_day()
	assert_int(loan.outcome).is_equal(LATE)
	assert_float(loan.loss).is_equal(CONCESSION)
	assert_int(ScoreManager.total_score - start).is_equal(8)
	var text := room.end_of_day_screen.summary_label.text
	assert_str(text).contains("Servicing: 1 action, +8 Score")
	assert_str(text).contains("Rescued: %s (payment plan, 4%% concession)" % loan.label())
	# Nothing was shown at once: only the End of Day says it.
	assert_bool(room.end_of_day_screen.is_summary_shown()).is_true()

func test_going_home_early_still_applies_the_days_actions() -> void:
	var loan := case_open_today()
	LoanRole.servicing.act(loan, REMINDER, GameClock.day)
	LoanRole.servicing.act(loan, PLAN, GameClock.day)
	var start := ScoreManager.total_score
	# Home before the work: every work slot left is skipped.
	open_work_slot()
	to_closing()
	await run_end_of_day()
	assert_int(loan.outcome).is_equal(LATE)
	assert_int(ScoreManager.total_score - start).is_equal(-1 + 8)
	assert_str(room.end_of_day_screen.summary_label.text).contains("Servicing: 2 actions, +7 Score")

func test_a_day_with_no_servicing_changes_nothing_and_says_nothing() -> void:
	var loan := case_open_today()
	var snapshot := SaveGame.resource_to_dict(loan)
	var start := ScoreManager.total_score
	open_work_slot()
	to_closing()
	await run_end_of_day()
	assert_dict(SaveGame.resource_to_dict(loan)).is_equal(snapshot)
	assert_int(ScoreManager.total_score).is_equal(start)
	assert_str(room.end_of_day_screen.summary_label.text).not_contains("Servicing")
	assert_bool(LoanRole.servicing.has_data()).is_false()

# --- promotion --------------------------------------------------------------------------------------------------

func test_a_promotion_with_open_records_applies_nothing_and_scores_nothing() -> void:
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var day := LoanServicing.first_day(loan)
	LoanRole.servicing.act(loan, PLAN, day)
	var start := ScoreManager.total_score
	XPManager._grant_branch_manager()
	while room.letter_screen.visible and room.letter_screen.action_button.text == "Acknowledge":
		room.letter_screen.action_button.pressed.emit()
	assert_bool(LoanRole.servicing.has_data()).is_false()
	var xp := XPManager.total_xp
	close(day)
	assert_int(loan.outcome).is_equal(DEFAULT)
	assert_float(loan.loss).is_equal(NATURAL_LOSS)
	assert_int(ScoreManager.total_score).is_equal(start)
	assert_int(XPManager.total_xp).is_equal(xp)
	assert_array(servicing_lines()).is_empty()
	# A record that is somehow still there (an old save) is dropped, not applied.
	LoanRole.servicing.records.append(LoanServicingRecord.make(loan.loan_id, PLAN, day + 1))
	close(day + 1)
	assert_bool(LoanRole.servicing.has_data()).is_false()
	assert_int(loan.outcome).is_equal(DEFAULT)
	assert_int(ScoreManager.total_score).is_equal(start)

func test_a_result_already_applied_stays_after_a_promotion() -> void:
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var day := LoanServicing.first_day(loan)
	LoanRole.servicing.act(loan, PLAN, day)
	close(day)
	XPManager._grant_branch_manager()
	while room.letter_screen.visible and room.letter_screen.action_button.text == "Acknowledge":
		room.letter_screen.action_button.pressed.emit()
	# It already happened: the loan stays rescued, and settles as that.
	assert_int(loan.outcome).is_equal(LATE)
	close(loan.resolve_day)
	assert_float(player_stat("late")).is_equal(1.0)
	assert_float(player_stat("losses")).is_equal(CONCESSION)

# --- the switch -------------------------------------------------------------------------------------------------------

func test_with_the_switch_off_records_apply_nothing_and_everything_is_as_it_was() -> void:
	var loan := single_case(HARDSHIP)
	reach_notice(loan)
	var day := LoanServicing.first_day(loan)
	LoanRole.servicing.act(loan, PLAN, day)
	var start := ScoreManager.total_score
	LoanConfig.servicing_enabled = false
	close(day)
	assert_int(loan.outcome).is_equal(DEFAULT)
	assert_float(loan.loss).is_equal(NATURAL_LOSS)
	assert_int(ScoreManager.total_score).is_equal(start)
	assert_array(servicing_lines()).is_empty()
	# And it settles the way it always did.
	close(loan.resolve_day)
	assert_float(player_stat("defaulted")).is_equal(1.0)
	assert_float(player_stat("losses")).is_equal(NATURAL_LOSS)

func test_with_the_switch_on_but_nothing_serviced_every_loan_settles_exactly_as_with_it_off() -> void:
	var settled: Array[Array] = []
	for switch: bool in [false, true]:
		reset_scenario()
		LoanConfig.servicing_enabled = switch
		var loans: Array[BookedLoan] = []
		for cause: LoanServicing.Cause in [FORGOT, HARDSHIP, CANNOT]:
			for id in ids_with_cause(cause, 4):
				loans.append(book_with_id(id))
		var lines: Array[String] = []
		for day in range(1, 18):
			close(day)
			for line in LoanBookManager.summary_lines(true):
				lines.append("%d %s" % [day, line])
		var stats: Dictionary = LoanBookManager.period_stats[LoanBookManager.PLAYER]
		settled.append([stats.duplicate(), lines, ScoreManager.total_score, XPManager.total_xp, LoanBookManager.save_data()])
	assert_array(settled[1]).is_equal(settled[0])

func test_a_career_that_never_services_saves_what_main_saved_with_the_switch_on() -> void:
	LoanConfig.servicing_enabled = true
	var expected_sections := FileAccess.get_file_as_string(MAIN_SECTIONS).replace("\r\n", "\n")
	assert_str(expected_sections).is_not_empty()
	assert_str(loan_sections_of_a_career_with_no_files()).is_equal(expected_sections)
	# And a career that serviced and then settled everything saves nothing of it once
	# the day after has passed.
	reset_scenario()
	var loan := single_case(CANNOT)
	reach_notice(loan)
	LoanRole.servicing.act(loan, COLLECTIONS, LoanServicing.first_day(loan))
	for day in range(LoanServicing.first_day(loan), loan.resolve_day + 2):
		close(day)
	assert_bool(LoanRole.save_data().has(LoanRole.SERVICING_KEY)).is_false()

## What the saved loan sections of a career that never requests a file are
## (the same steps as loan_edge_test's, which made
## tests/data/loan/loan_sections_on_main.json on main).
func loan_sections_of_a_career_with_no_files() -> String:
	CareerReset.reset_all()
	LoanDeskManager.seed_source.seed = 424242
	CareerReset.reset_all()
	GameClock.day = 4
	LoanDeskManager.player_queue.clear()
	var first := LoanDeskManager.current_player_application()
	LoanDeskManager.player_decided(first)
	LoanDeskManager.generate_application()
	LoanBookManager.book_loan("Test Borrower", "Auto", 12000.0, LoanApplication.RiskTier.LOW, true, true, "You")
	var career := SaveGame.capture()
	var roles := SaveGame.dict_of(career, "roles")
	var sections := {
		"roles_loan": SaveGame.dict_of(roles, "loan"),
		"loan_desk": SaveGame.dict_of(career, "loan_desk"),
		"loan_book": SaveGame.dict_of(career, "loan_book"),
	}
	return JSON.stringify(sections, "\t", true, true)

func test_every_old_save_loads_with_no_servicing_state() -> void:
	var loaded := 0
	for file_name in DirAccess.get_files_at(OLD_SAVES):
		if not file_name.ends_with(".json"):
			continue
		var saved := SaveGame.read_file(OLD_SAVES + file_name)
		assert_int(saved.status).override_failure_message(file_name).is_equal(SaveGame.Status.OK)
		# Something left over from another career must not survive the load.
		LoanRole.servicing.records.append(LoanServicingRecord.make(3, CONTACT, 4))
		SaveGame.restore(saved.career)
		assert_bool(LoanRole.servicing.has_data()).override_failure_message(file_name).is_false()
		assert_bool(LoanRole.save_data().has(LoanRole.SERVICING_KEY)).override_failure_message(file_name).is_false()
		loaded += 1
	assert_int(loaded).is_greater_equal(5)
