extends Node

## Autoload singleton — the branch's loan book and how its loans turn out.
##
## Every loan the player or a staff loan officer approves or counter-offers
## is booked (BookedLoan): borrower, amount, risk tier, whether the documents
## checked out, and who made it. Its outcome is rolled at once, from the risk
## tier and the documents alone (OUTCOME_ODDS; fair lending: never the name or
## look, from its own generator seeded by the career and the loan's number),
## and plays out over the next SETTLE_DAYS business days: paid on time, a
## payment going late and then caught up, or a payment going late and then a
## default with part of the loan written off (loss_share(): what selling the
## collateral doesn't recover, so a lower LTV loses less). The
## events are processed at each End of Day (close_day()), and the notable ones
## shown in its summary.
##
## Good applicants turned away (LOW risk, documents fine, rejected) are
## counted as lost business.
##
## Every REPORT_INTERVAL_DAYS business days a Loan Portfolio Report (the
## shared letter screen) covers the period: a Loan Officer's own decisions,
## or the whole branch's for a Branch Manager. Its lending quality (rate():
## defaults, losses and good applicants turned away) sets a Score and
## Reputation consequence. The same rating is the Regional review's "Lending
## quality" area (RegionalManager.note_lending()).
##
## With servicing on (LoanConfig.servicing_enabled, LoanServicing), close_day()
## first applies the player's servicing actions of the day to their loans (a
## rescue turns a default into a caught-up loan, collections changes the loss),
## applies their Score, and adds the day's servicing lines to the summary; the
## settling below then reads the changed loans as it always does.
##
## Reset with the career (CareerReset) and saved with it (SaveGame).

signal portfolio_reported(result: Dictionary)

## Outcomes settle within this many business days of the loan.
const SETTLE_DAYS: int = 20
## The portfolio report comes every this many business days.
const REPORT_INTERVAL_DAYS: int = 20

## [on time, late then caught up, default] by risk tier, and for any loan
## made on documents that didn't check out (whatever its tier).
const OUTCOME_ODDS: Dictionary = {
	LoanApplication.RiskTier.LOW: [0.90, 0.08, 0.02],
	LoanApplication.RiskTier.MEDIUM: [0.77, 0.15, 0.08],
	LoanApplication.RiskTier.HIGH: [0.45, 0.25, 0.30],
}
const UNVERIFIED_ODDS: Array[float] = [0.30, 0.20, 0.50]

## Share of a defaulted loan written off, by purpose, for a loan booked
## without its collateral known (one saved before collateral, or booked
## directly in a test).
const LOSS_SHARE: Dictionary = {"Home": 0.25, "Auto": 0.40, "Personal": 0.75, "Business": 0.60}

## Loss on default, with the collateral known (bank policy): the collateral
## is sold and recovers RECOVERY_SHARE of its value after the costs of
## taking and selling it (a foreclosure 75%, a repossessed car at auction
## 60%, used equipment 50%, business property 70%); the rest of the loan is
## written off. So the share lost is 1 − recovery ÷ LTV, never under
## MIN_LOSS_SHARE (missed interest and costs) nor over the whole loan:
## a home at 80% LTV loses 10% (the floor), at 95% 21%; a car at 100% 40%
## (the old flat share), at 125% 52%; equipment at 75% 33%. An unsecured
## loan loses UNSECURED_LOSS_SHARE.
const RECOVERY_SHARE: Dictionary = {
	LoanApplication.Collateral.HOUSE: 0.75,
	LoanApplication.Collateral.VEHICLE: 0.60,
	LoanApplication.Collateral.EQUIPMENT: 0.50,
	LoanApplication.Collateral.PROPERTY: 0.70,
}
const MIN_LOSS_SHARE: float = 0.10
const UNSECURED_LOSS_SHARE: float = 0.75
## A booked loan's collateral_kind when it isn't known (LOSS_SHARE applies).
const COLLATERAL_UNKNOWN: int = -1

## The share of `amount` written off on a default, for a `purpose` loan
## secured by `kind` collateral worth `value` (see RECOVERY_SHARE).
func loss_share(purpose: String, kind: int, amount: float, value: float) -> float:
	if kind == COLLATERAL_UNKNOWN:
		return LOSS_SHARE.get(purpose, 0.6)
	if kind == LoanApplication.Collateral.NONE or value <= 0.0 or amount <= 0.0:
		return UNSECURED_LOSS_SHARE
	var recovery: float = RECOVERY_SHARE.get(kind, 0.0)
	return clampf(1.0 - recovery * value / amount, MIN_LOSS_SHARE, 1.0)

## When things happen (business days after the loan): a payment going late
## that's then caught up, and the days after it to catch up; a payment going
## late on the way to a default, and the days after it to default.
const LATE_AFTER: Array[int] = [5, 10]
const CATCH_UP_AFTER: Array[int] = [3, 6]
const DEFAULT_LATE_AFTER: Array[int] = [3, 7]
const DEFAULT_AFTER: Array[int] = [5, 9]
## Calendar days late, as reported.
const DAYS_LATE_CAUGHT_UP: int = 15
const DAYS_LATE_DEFAULTING: int = 30

## --- the lending quality rating (rate()) ---
## The thresholds are LoanConfig's (DEFAULT_RATE_*, LOSS_RATE_*, TURNED_AWAY_BAD,
## the sample floors, EXPOSURE_*, WEAKEST_PART_MARGIN). The names below are kept
## because the Regional review and its tests read them here.
const WEAKEST_PART_MARGIN: float = LoanConfig.WEAKEST_PART_MARGIN

enum Band { STRONG, SOUND, WEAK, POOR }
const STRONG_MIN: float = LoanConfig.BAND_STRONG_MIN
const SOUND_MIN: float = LoanConfig.BAND_SOUND_MIN
const WEAK_MIN: float = LoanConfig.BAND_WEAK_MIN
## Score and Reputation per band (XP follows positive Score). Pitched at a
## single loan decision's range (+10 to -10): a period of good lending earns
## what a correct call does, a poor one costs nearly what the worst call does.
const BAND_SCORE: Dictionary = {Band.STRONG: 10, Band.SOUND: 3, Band.WEAK: -3, Band.POOR: -8}
const BAND_REPUTATION: Dictionary = {Band.STRONG: 2, Band.SOUND: 0, Band.WEAK: -1, Band.POOR: -3}

const SENDER: String = "Credit Risk Department"
## The End of Day shows at most this many loan events.
const MAX_EVENT_LINES: int = 3

## Period statistics, kept for the player's own decisions and the branch's.
const STAT_KEYS: Array[String] = [
	"made", "lent", "on_time", "late", "defaulted", "defaulted_unverified", "losses",
	"settled_amount", "good_seen", "turned_away", "turned_away_amount",
	# Secured loans made, what they lent and the value behind them.
	"secured_made", "secured_lent", "secured_value",
	# Dollars lent to HIGH-risk loans or on documents that did not check out
	# (RISKY_KEY): there only once there is one (see _empty_stats()).
	"risky_lent",
]
## The one figure that has no entry until a risky loan is made (so a career that
## never makes one saves exactly what it did before; save_data() leaves it out
## while it is 0).
const RISKY_KEY: String = "risky_lent"
const PLAYER: String = "player"
## Who made a loan the player made.
const PLAYER_MAKER: String = "You"
const BRANCH: String = "branch"

var book: Array[BookedLoan] = []
var next_loan_id: int = 1
## The first business day of the current report period.
var period_first_day: int = 1
var period_stats: Dictionary = {}
## The last day close_day() processed, and that day's events
## ({"text", "by_player"}) for its summary.
var last_closed_day: int = 0
var today_events: Array[Dictionary] = []

func _ready() -> void:
	reset()

func reset() -> void:
	book.clear()
	next_loan_id = 1
	period_first_day = 1
	period_stats = {PLAYER: _empty_stats(), BRANCH: _empty_stats()}
	last_closed_day = 0
	today_events.clear()

func _empty_stats() -> Dictionary:
	var stats := {}
	for key in STAT_KEYS:
		if key != RISKY_KEY:
			stats[key] = 0.0
	return stats

# --- decisions ---------------------------------------------------------------------

## A loan decision (the player's or a staff officer's, `made_by`): an
## approval or counter-offer is booked; a good applicant (LOW, documents fine)
## is counted as seen, and as turned away when rejected. Returns the booked
## loan, or null.
##
## With `book_now` false (the player's own approvals while closings are on,
## LoanConfig.closings_enabled) an approval or counter-offer isn't booked: a
## loan number is reserved and a closing opened for it (LoanRole.closings), and
## the loan is booked only when the closing is funded (fund()). The good
## applicant is counted as seen now, and a rejection as turned away now, as ever.
func note_decision(application: LoanApplication, by_player: bool, made_by: String, book_now: bool = true) -> BookedLoan:
	var tier := application.calculate_risk_assessment()
	var documents_ok := application.documents_check_out()
	var good := tier == LoanApplication.RiskTier.LOW and documents_ok
	if good:
		_add("good_seen", 1.0, by_player)
	match application.decision:
		LoanApplication.DecisionType.APPROVE, LoanApplication.DecisionType.COUNTER_OFFER:
			if not book_now:
				LoanRole.closings.open(application, GameClock.day, LoanDeskManager.career_seed, reserve_loan_id())
				return null
			var kind := COLLATERAL_UNKNOWN
			if application.collateral_issued:
				kind = application.collateral_kind if application.is_secured() else LoanApplication.Collateral.NONE
			return book_loan(application.applicant_name, application.loan_purpose, application.decision_amount, tier, documents_ok, by_player, made_by, kind, application.value_for_ltv())
		LoanApplication.DecisionType.REJECT:
			if good:
				_add("turned_away", 1.0, by_player)
				_add("turned_away_amount", application.requested_amount, by_player)
	return null

## Books a loan made today, with its outcome rolled. `collateral_kind` and
## `collateral_value` (the value its LTV is measured on) set the loss on a
## default (loss_share()); COLLATERAL_UNKNOWN uses LOSS_SHARE.
func book_loan(borrower: String, purpose: String, amount: float, tier: LoanApplication.RiskTier, documents_ok: bool, by_player: bool, made_by: String, collateral_kind: int = COLLATERAL_UNKNOWN, collateral_value: float = 0.0, reserved_id: int = 0) -> BookedLoan:
	var loan := BookedLoan.new()
	if reserved_id > 0:
		loan.loan_id = reserved_id
	else:
		loan.loan_id = next_loan_id
		next_loan_id += 1
	loan.borrower = borrower
	loan.purpose = purpose
	loan.amount = amount
	loan.risk_tier = tier
	loan.documents_ok = documents_ok
	loan.by_player = by_player
	loan.made_by = made_by
	loan.made_day = BusinessDay.stats_day
	loan.collateral_kind = collateral_kind
	loan.collateral_value = collateral_value
	roll_outcome(loan, outcome_rng(loan.loan_id))
	book.append(loan)
	_add("made", 1.0, by_player)
	_add("lent", amount, by_player)
	# Exposure: known now, from the tier and the documents only.
	if tier == LoanApplication.RiskTier.HIGH or not documents_ok:
		_add(RISKY_KEY, amount, by_player)
	if collateral_kind > LoanApplication.Collateral.NONE and collateral_value > 0.0:
		_add("secured_made", 1.0, by_player)
		_add("secured_lent", amount, by_player)
		_add("secured_value", collateral_value, by_player)
	return loan

## Takes the next loan number for a closing: the loan keeps it when it is
## funded, so the order closings are funded in never changes how a loan turns
## out (outcome_rng() reads only the career seed and this number).
func reserve_loan_id() -> int:
	var reserved := next_loan_id
	next_loan_id += 1
	return reserved

## The loan's own generator: from the career's seed and the loan's number
## only, so nothing about the borrower can enter it.
func outcome_rng(loan_id: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([LoanDeskManager.career_seed, "outcome", loan_id])
	return rng

## The chances [on time, late, default] for a loan of `tier`, made on
## documents that did or didn't check out.
func odds_for(tier: LoanApplication.RiskTier, documents_ok: bool) -> Array[float]:
	if not documents_ok:
		return UNVERIFIED_ODDS
	var tier_odds: Array = OUTCOME_ODDS[tier]
	var odds: Array[float] = []
	odds.assign(tier_odds)
	return odds

## Rolls `loan`'s outcome and timeline from `rng` (its risk tier and
## documents decide the odds).
func roll_outcome(loan: BookedLoan, rng: RandomNumberGenerator) -> void:
	var odds := odds_for(loan.risk_tier, loan.documents_ok)
	var roll := rng.randf()
	if roll < odds[0]:
		loan.outcome = BookedLoan.Outcome.ON_TIME
		loan.resolve_day = loan.made_day + SETTLE_DAYS
	elif roll < odds[0] + odds[1]:
		loan.outcome = BookedLoan.Outcome.LATE
		loan.late_day = loan.made_day + rng.randi_range(LATE_AFTER[0], LATE_AFTER[1])
		loan.days_late = DAYS_LATE_CAUGHT_UP
		loan.resolve_day = loan.late_day + rng.randi_range(CATCH_UP_AFTER[0], CATCH_UP_AFTER[1])
	else:
		loan.outcome = BookedLoan.Outcome.DEFAULT
		loan.late_day = loan.made_day + rng.randi_range(DEFAULT_LATE_AFTER[0], DEFAULT_LATE_AFTER[1])
		loan.days_late = DAYS_LATE_DEFAULTING
		loan.resolve_day = mini(loan.late_day + rng.randi_range(DEFAULT_AFTER[0], DEFAULT_AFTER[1]), loan.made_day + SETTLE_DAYS)
		loan.loss = roundf(loan.amount * loss_share(loan.purpose, loan.collateral_kind, loan.amount, loan.collateral_value))

# --- closings --------------------------------------------------------------------------------

const FUNDED_LABEL: String = "Funded"
const FUNDED_PROBLEM_LABEL: String = "Serious mistake — funded a closing with a problem (%s)"
const STOPPED_PROBLEM_LABEL: String = "Good catch — stopped a closing with a problem (%s)"
const STOPPED_CLEAN_LABEL: String = "Stopped a closing with nothing wrong"

## The player funds `closing`: the loan is booked (see _book_closing()) and the
## closing is worth LoanConfig.CLOSING_FUND_*. Returns {"loan", "problem",
## "score", "reputation", "xp"} as applied, or {} if the closing isn't open.
func fund(closing: LoanClosing) -> Dictionary:
	if not LoanRole.closings.closings.has(closing):
		return {}
	var problem := closing.has_problem()
	var loan := _book_closing(closing)
	var score := LoanConfig.CLOSING_FUND_PROBLEM_SCORE if problem else LoanConfig.CLOSING_FUND_CLEAN_SCORE
	var reputation := LoanConfig.CLOSING_FUND_PROBLEM_REPUTATION if problem else 0
	var result := _apply_closing_points(score, reputation)
	result["loan"] = loan
	result["problem"] = problem
	LoanRole.closings.note_funded(closing, GameClock.day)
	var label := FUNDED_PROBLEM_LABEL % closing.problem_label() if problem else FUNDED_LABEL
	_record_closing("Closing: funded %s (%s)" % [closing.application.applicant_name, LoanApplication.dollars(closing.approved_amount)], label)
	return result

## The player stops `closing`: the loan is never booked. A closing with a real
## problem is rewarded (LoanConfig.CLOSING_STOP_PROBLEM_*); a clean one costs
## (CLOSING_STOP_CLEAN_SCORE), and a good applicant lost that way counts as
## turned away. Returns {"problem", "score", "reputation", "xp"} as applied, or
## {} if the closing isn't open.
func stop(closing: LoanClosing) -> Dictionary:
	if not LoanRole.closings.closings.has(closing):
		return {}
	var problem := closing.has_problem()
	var score := LoanConfig.CLOSING_STOP_PROBLEM_SCORE if problem else LoanConfig.CLOSING_STOP_CLEAN_SCORE
	var reputation := LoanConfig.CLOSING_STOP_PROBLEM_REPUTATION if problem else 0
	var result := _apply_closing_points(score, reputation)
	result["problem"] = problem
	if not problem and closing.is_good_applicant():
		count_turned_away(closing.approved_amount, true)
	LoanRole.closings.note_stopped(closing, GameClock.day)
	var label := STOPPED_PROBLEM_LABEL % closing.problem_label() if problem else STOPPED_CLEAN_LABEL
	_record_closing("Closing: stopped %s (%s)" % [closing.application.applicant_name, LoanApplication.dollars(closing.approved_amount)], label)
	return result

## Counts a good applicant turned away (a rejection, a stopped clean closing or
## a lapsed one).
func count_turned_away(amount: float, by_player: bool) -> void:
	_add("turned_away", 1.0, by_player)
	_add("turned_away_amount", amount, by_player)

## A promotion: the staff take every open closing (LoanClosings.promotion_plan()).
## A closing with a problem is stopped and a clean one funded and booked
## normally (the player's loan, made today). No Score or Reputation changes, no
## history record and no "turned away". The day's log says how many of each.
func pass_closings_to_staff() -> void:
	var funded := 0
	var stopped := 0
	for entry in LoanRole.closings.promotion_plan():
		var closing: LoanClosing = entry["closing"]
		if entry["action"] == LoanClosings.StaffAction.FUND:
			_book_closing(closing)
			funded += 1
		else:
			stopped += 1
	LoanRole.closings.closings.clear()
	LoanRole.closings.note_passed(funded, stopped, GameClock.day)

## Books `closing`'s loan: its reserved number, its frozen terms and tier, today
## as the day it was made, and (when a problem went through) the unverified odds.
func _book_closing(closing: LoanClosing) -> BookedLoan:
	var application := closing.application
	return book_loan(application.applicant_name, application.loan_purpose, closing.approved_amount, closing.risk_tier, closing.documents_ok and not closing.has_problem(), true, PLAYER_MAKER, closing.collateral_kind, closing.collateral_value, closing.loan_id)

func _apply_closing_points(score: int, reputation: int) -> Dictionary:
	ScoreManager.add_shift_score(score)
	if reputation != 0:
		ReputationManager.add_reputation(reputation)
	XPManager.add_shift_xp(score)
	return {"score": score, "reputation": reputation, "xp": score * XPManager.XP_PER_SCORE_POINT}

## A funded or stopped closing in the history: a record of what happened, not a
## decision to override in Approvals (reviewed, like the portfolio report's).
func _record_closing(description: String, label: String) -> void:
	var record := HistoryManager.add_record(DecisionRecord.Role.LOAN_OFFICER, description, label)
	record.reviewed = true

# --- the day's events -------------------------------------------------------------------

## The End of Day for `day` (once a day; teller_room.show_end_of_day()):
## payments going late, loans caught up or defaulted, loans paid on time
## through the settling period; then the portfolio report when one is due.
## Today's notable events are kept for the summary (summary_lines()).
func close_day(day: int) -> void:
	if day <= last_closed_day:
		return
	last_closed_day = day
	today_events.clear()
	# Servicing (LoanServicing, on only while LoanConfig.servicing_enabled): the
	# day's actions are applied to the loans first, before anything settles.
	if LoanConfig.servicing_enabled:
		_apply_servicing(day)
	var still: Array[BookedLoan] = []
	for loan in book:
		if loan.stage == BookedLoan.Stage.BOOKED and loan.outcome != BookedLoan.Outcome.ON_TIME and loan.late_day <= day:
			loan.stage = BookedLoan.Stage.LATE_REPORTED
			_event("%s: payment %d days late" % [loan.label(), loan.days_late], loan.by_player)
		# A player's loan settles on its effective day: the days they worked as
		# another role don't use up its servicing window (LoanServicing).
		if LoanServicing.is_settled_by(loan, day):
			_resolve(loan)
		else:
			still.append(loan)
	book = still
	if LoanConfig.servicing_enabled:
		LoanRole.servicing.prune()
	if is_report_due(day):
		run_report(day)

## The player's servicing actions of `day` (LoanRole.servicing) applied to their
## loans (outcome and loss, in the loan's own fields) and their Score applied
## once, as one amount: the sum of the day's actions, Score only (and the XP a
## Score point is worth), like a closing's. A Branch Manager has no servicing:
## the actions are dropped, nothing applies and there is no Score.
func _apply_servicing(day: int) -> void:
	if XPManager.is_branch_manager_unlocked:
		LoanRole.servicing.clear()
		return
	var applied := LoanRole.servicing.apply_day(day)
	var score: int = applied["score"]
	if score != 0:
		_apply_closing_points(score, 0)

func _resolve(loan: BookedLoan) -> void:
	_add("settled_amount", loan.amount, loan.by_player)
	match loan.outcome:
		BookedLoan.Outcome.ON_TIME:
			_add("on_time", 1.0, loan.by_player)
		BookedLoan.Outcome.LATE:
			_add("late", 1.0, loan.by_player)
			if loan.loss > 0.0:
				# Caught up under a payment plan that gave up part of the loan.
				_add("losses", loan.loss, loan.by_player)
				_event("%s: caught up on payments (%s given up under the payment plan)" % [loan.label(), LoanApplication.dollars(loan.loss)], loan.by_player)
			else:
				_event("%s: caught up on payments" % loan.label(), loan.by_player)
		BookedLoan.Outcome.DEFAULT:
			_add("defaulted", 1.0, loan.by_player)
			if not loan.documents_ok:
				_add("defaulted_unverified", 1.0, loan.by_player)
			_add("losses", loan.loss, loan.by_player)
			_event("%s: defaulted — %s written off" % [loan.label(), LoanApplication.dollars(loan.loss)], loan.by_player)

func _event(text: String, by_player: bool) -> void:
	today_events.append({"text": text, "by_player": by_player})

## Today's loan events for the End of Day summary: first what happened to the
## files waiting for documents (back, withdrawn, never came back:
## LoanPipeline.summary_lines(), at most three lines) and the closings (funded,
## stopped, lapsed, passed to staff: LoanClosings.summary_lines()), then the player's own
## loans always, the staff's too for a Branch Manager (`whole_branch`). At
## most MAX_EVENT_LINES of those, then "… and N more".
func summary_lines(whole_branch: bool) -> PackedStringArray:
	var shown: Array[String] = []
	for event in today_events:
		var by_player: bool = event["by_player"]
		if by_player or whole_branch:
			var text: String = event["text"]
			shown.append(text + (" (yours)" if by_player and whole_branch else ""))
	var lines: PackedStringArray = LoanRole.pipeline.summary_lines(GameClock.day)
	lines.append_array(LoanRole.closings.summary_lines(GameClock.day))
	lines.append_array(LoanRole.servicing.summary_lines(GameClock.day))
	for i in mini(shown.size(), MAX_EVENT_LINES):
		lines.append(shown[i])
	if shown.size() > MAX_EVENT_LINES:
		lines.append("… and %d more" % (shown.size() - MAX_EVENT_LINES))
	return lines

# --- statistics ----------------------------------------------------------------------

## Adds to the period's branch figures, the player's when it's their loan,
## and the Regional review window's.
func _add(key: String, value: float, by_player: bool) -> void:
	var branch: Dictionary = period_stats[BRANCH]
	branch[key] = stat(branch, key) + value
	if by_player:
		var player: Dictionary = period_stats[PLAYER]
		player[key] = stat(player, key) + value
	RegionalManager.note_lending(key, value)

func stat(stats: Dictionary, key: String) -> float:
	var value: Variant = stats.get(key, 0.0)
	if value is float or value is int:
		var number: float = value
		return number
	return 0.0

## The lending quality of `stats` (STAT_KEYS figures): {"rated", "score"
## (0-100), "defaults", "losses", "turned_away", "exposure" (each a part's score,
## or -1 when there was nothing to rate)}. Defaults and losses are rated from
## LoanConfig.MIN_SETTLED_TO_RATE settled loans and exposure from
## LoanConfig.EXPOSURE_MIN_LOANS loans made; the score is rated when any part is.
## It is the average of the rated parts, capped at the weakest part +
## WEAKEST_PART_MARGIN (thresholds: LoanConfig), so both extremes rate Poor:
## approving everything (defaults, and above all exposure to risky borrowers,
## sink it) and turning every good applicant away (0); a careful lender rates
## about 95-100, a mostly sensible one with a few mistakes Sound. run_report()
## decides when a period is too early or too thin to rate at all.
func rate(stats: Dictionary) -> Dictionary:
	var settled := stat(stats, "on_time") + stat(stats, "late") + stat(stats, "defaulted")
	var good_seen := stat(stats, "good_seen")
	var parts: Array[float] = []
	var defaults := -1.0
	var losses := -1.0
	var turned := -1.0
	var exposure := -1.0
	if settled >= LoanConfig.MIN_SETTLED_TO_RATE:
		var default_rate := stat(stats, "defaulted") / maxf(settled, LoanConfig.MIN_SETTLED)
		defaults = _scale(default_rate, LoanConfig.DEFAULT_RATE_GOOD, LoanConfig.DEFAULT_RATE_BAD)
		parts.append(defaults)
		var settled_amount := stat(stats, "settled_amount")
		if settled_amount > 0.0:
			var loss_rate := stat(stats, "losses") / settled_amount * settled / maxf(settled, LoanConfig.MIN_SETTLED)
			losses = _scale(loss_rate, LoanConfig.LOSS_RATE_GOOD, LoanConfig.LOSS_RATE_BAD)
			parts.append(losses)
	if good_seen > 0.0:
		var turned_rate := stat(stats, "turned_away") / maxf(good_seen, LoanConfig.MIN_GOOD_SEEN)
		turned = _scale(turned_rate, 0.0, LoanConfig.TURNED_AWAY_BAD)
		parts.append(turned)
	if stat(stats, "made") >= LoanConfig.EXPOSURE_MIN_LOANS and stat(stats, "lent") > 0.0:
		exposure = _scale(stat(stats, RISKY_KEY) / stat(stats, "lent"), LoanConfig.EXPOSURE_GOOD, LoanConfig.EXPOSURE_BAD)
		parts.append(exposure)
	if parts.is_empty():
		return {"rated": false, "score": 0.0, "defaults": defaults, "losses": losses, "turned_away": turned, "exposure": exposure}
	var total := 0.0
	var weakest := 100.0
	for part in parts:
		total += part
		weakest = minf(weakest, part)
	# The average, but never more than WEAKEST_PART_MARGIN above the weakest
	# part: strength in one can't make up for failing another.
	var score := minf(total / parts.size(), weakest + LoanConfig.WEAKEST_PART_MARGIN)
	return {"rated": true, "score": score, "defaults": defaults, "losses": losses, "turned_away": turned, "exposure": exposure}

## 100 at or below `good`, 0 at or above `bad`, in between linearly.
func _scale(value: float, good: float, bad: float) -> float:
	if bad <= good:
		return 100.0 if value <= good else 0.0
	return 100.0 * clampf((bad - value) / (bad - good), 0.0, 1.0)

func band_for(score: float) -> Band:
	if score >= STRONG_MIN:
		return Band.STRONG
	if score >= SOUND_MIN:
		return Band.SOUND
	if score >= WEAK_MIN:
		return Band.WEAK
	return Band.POOR

func band_label(band: Band) -> String:
	match band:
		Band.STRONG:
			return "Strong"
		Band.SOUND:
			return "Sound"
		Band.WEAK:
			return "Weak"
		_:
			return "Poor"

# --- the portfolio report -------------------------------------------------------------------

func period_last_day() -> int:
	return period_first_day + REPORT_INTERVAL_DAYS - 1

func is_report_due(day: int) -> bool:
	return day >= period_last_day()

## The period's report: for a Branch Manager the whole branch, for a Loan
## Officer their own decisions; a Teller gets none. Applies the consequences,
## starts the next period, and emits portfolio_reported (the letter). Returns
## the result: {"first_day", "last_day", "scope" ("branch"/"player"),
## "stats", "rating" (rate()), "band", "score_change", "reputation_change",
## "xp_change"}, or {} when there was no report.
func run_report(day: int) -> Dictionary:
	var first := period_first_day
	var scope := ""
	if XPManager.is_branch_manager_unlocked:
		scope = BRANCH
	elif XPManager.is_loan_officer_unlocked:
		scope = PLAYER
	var stats: Dictionary = period_stats.get(scope, {}) if scope != "" else {}
	period_first_day = day + 1
	period_stats = {PLAYER: _empty_stats(), BRANCH: _empty_stats()}
	if scope == "":
		return {}
	var rating := rate(stats)
	# With loans made but too few settled to say how the lending is doing, the
	# report shows its figures but gives no band and no consequence. With too few
	# loans made it is rated on what can be measured (rate() leaves defaults, losses
	# and exposure out) and, if even the good applicants seen are below their
	# floor, not at all.
	var settled := settled_count(stats)
	var made := roundi(stat(stats, "made"))
	var too_early := made >= LoanConfig.MIN_SETTLED_TO_RATE and settled < LoanConfig.MIN_SETTLED_TO_RATE
	var too_few := made < LoanConfig.MIN_SETTLED_TO_RATE and settled < LoanConfig.MIN_SETTLED_TO_RATE and stat(stats, "good_seen") < LoanConfig.MIN_GOOD_SEEN
	if too_early or too_few:
		rating["rated"] = false
	var result := {"first_day": first, "last_day": day, "scope": scope, "stats": stats, "rating": rating, "too_early": too_early, "too_few": too_few}
	var score := 0
	var reputation := 0
	if rating["rated"]:
		var rating_score: float = rating["score"]
		var band := band_for(rating_score)
		result["band"] = band
		score = BAND_SCORE[band]
		reputation = BAND_REPUTATION[band]
	if score != 0:
		ScoreManager.add_shift_score(score)
	if reputation != 0:
		ReputationManager.add_reputation(reputation)
	var xp := 0
	if score > 0:
		XPManager.add_shift_xp(score)
		xp = score * XPManager.XP_PER_SCORE_POINT
	result["score_change"] = score
	result["reputation_change"] = reputation
	result["xp_change"] = xp
	var record := HistoryManager.add_record(
		DecisionRecord.Role.BRANCH_MANAGER if scope == BRANCH else DecisionRecord.Role.LOAN_OFFICER,
		"Loan Portfolio Report, Days %d-%d: %s" % [first, day, report_rating_text(result)],
		report_rating_text(result),
	)
	# A record, not a decision to override in Approvals.
	record.reviewed = true
	portfolio_reported.emit(result)
	return result

## "Secured loans: 4 at an average 86.0% loan-to-value (the lower it is, the
## less a default loses)", or that there were none.
func secured_line(stats: Dictionary) -> String:
	var secured := roundi(stat(stats, "secured_made"))
	var value := stat(stats, "secured_value")
	if secured == 0 or value <= 0.0:
		return "Secured loans: none (unsecured loans lose the most on a default)"
	return "Secured loans: %d at an average %s loan-to-value (the lower it is, the less a default loses)" % [
		secured, LoanApplication.percent(stat(stats, "secured_lent") / value)]

## Loans settled in `stats` (on time, late then caught up, or defaulted).
func settled_count(stats: Dictionary) -> int:
	return roundi(stat(stats, "on_time") + stat(stats, "late") + stat(stats, "defaulted"))

func too_early_text(stats: Dictionary) -> String:
	var settled := settled_count(stats)
	return "Only %d loan%s ha%s settled so far, too few to rate your lending yet." % [settled, "" if settled == 1 else "s", "s" if settled == 1 else "ve"]

func report_rating_text(result: Dictionary) -> String:
	var rating: Dictionary = result["rating"]
	if result.get("too_early", false):
		return "too early to rate"
	if result.get("too_few", false):
		return "too few applications to rate"
	if not rating["rated"]:
		return "not rated"
	var band: Band = result["band"]
	var rating_score: float = rating["score"]
	return "%s (%d/100)" % [band_label(band), roundi(rating_score)]

func report_title(result: Dictionary) -> String:
	return "Loan Portfolio Report — Days %d-%d" % [result["first_day"], result["last_day"]]

func report_body(result: Dictionary) -> String:
	var stats: Dictionary = result["stats"]
	var whose := "the branch's loans (yours and your staff's)" if result["scope"] == BRANCH else "the loans you decided"
	var made := roundi(stat(stats, "made"))
	var lines: PackedStringArray = [
		"This report covers %s over the last %d business days (Days %d-%d)." % [whose, REPORT_INTERVAL_DAYS, result["first_day"], result["last_day"]],
		"",
		"Loans made: %d (%s lent)" % [made, LoanApplication.dollars(stat(stats, "lent"))],
		"Settled: %d paid on time · %d ran late, then caught up · %d defaulted" % [roundi(stat(stats, "on_time")), roundi(stat(stats, "late")), roundi(stat(stats, "defaulted"))],
		"Losses: %s written off" % LoanApplication.dollars(stat(stats, "losses")),
		secured_line(stats),
		"Good applicants turned away: %d of %d (%s of sound lending)" % [roundi(stat(stats, "turned_away")), roundi(stat(stats, "good_seen")), LoanApplication.dollars(stat(stats, "turned_away_amount"))],
		"",
		"Lending quality: %s" % report_rating_text(result),
		"",
	]
	lines.append_array(comments(result))
	if result.get("too_early", false):
		lines.append(too_early_text(stats))
	elif result.get("too_few", false):
		lines.append("Too few applications to rate your lending yet.")
	elif caution_applies(result):
		lines.append("Your results look good, but %s of the dollars %s lent went to borrowers who turned out to be high risk or whose documents did not check out. Good results on a risky book can be luck." % [LoanApplication.percent(risky_share_of(stats)), "the branch" if result["scope"] == BRANCH else "you"])
	lines.append("")
	lines.append("Both count: a lender who says yes to everyone loses money to defaults, and one who says no to everyone loses good business to other banks.")
	lines.append("")
	var rating: Dictionary = result["rating"]
	if rating["rated"]:
		lines.append("Result: %+d Score, %+d Reputation." % [result["score_change"], result["reputation_change"]])
	elif result.get("too_early", false):
		lines.append("Too early to rate, so no change to your record.")
	elif result.get("too_few", false):
		lines.append("Too few applications to rate, so no change to your record.")
	else:
		lines.append("Nothing to rate this period, so no change to your record.")
	return "\n".join(lines)

## The share of the dollars lent that went to HIGH-tier or documents-not-ok loans.
func risky_share_of(stats: Dictionary) -> float:
	var lent := stat(stats, "lent")
	return stat(stats, RISKY_KEY) / lent if lent > 0.0 else 0.0

## A rated Sound or Strong report on a book that was at least
## LoanConfig.CAUTION_RISKY_SHARE risky dollars: good results that may be luck.
func caution_applies(result: Dictionary) -> bool:
	var rating: Dictionary = result["rating"]
	if not rating["rated"] or not result.has("band"):
		return false
	var band: Band = result["band"]
	if band != Band.SOUND and band != Band.STRONG:
		return false
	var stats: Dictionary = result["stats"]
	return risky_share_of(stats) >= LoanConfig.CAUTION_RISKY_SHARE

## One line each on what went well or badly.
func comments(result: Dictionary) -> PackedStringArray:
	var stats: Dictionary = result["stats"]
	var rating: Dictionary = result["rating"]
	var lines: PackedStringArray = []
	var defaulted := roundi(stat(stats, "defaulted"))
	var unverified := roundi(stat(stats, "defaulted_unverified"))
	var defaults: float = rating["defaults"]
	if defaults >= 0.0:
		if defaulted == 0:
			lines.append("Well done: no loan defaulted.")
		elif defaults >= SOUND_MIN:
			lines.append("Defaults were within what careful lending expects (%d, %s written off)." % [defaulted, LoanApplication.dollars(stat(stats, "losses"))])
		else:
			lines.append("Too lenient: %d loan%s defaulted, writing off %s. Check total DTI, credit and the documents before lending." % [defaulted, "" if defaulted == 1 else "s", LoanApplication.dollars(stat(stats, "losses"))])
		if unverified > 0:
			lines.append("%d of the defaults %s on documents that were unverified or mismatched." % [unverified, "was" if unverified == 1 else "were"])
	var exposure: float = rating.get("exposure", -1.0)
	if exposure >= 0.0:
		lines.append("%s of the dollars %s lent went to borrowers who turned out to be high risk or whose documents did not check out." % [LoanApplication.percent(risky_share_of(stats)), "the branch" if result.get("scope", PLAYER) == BRANCH else "you"])
	var turned := roundi(stat(stats, "turned_away"))
	if stat(stats, "good_seen") > 0.0:
		if turned == 0:
			lines.append("Well done: every good applicant got their loan.")
		else:
			lines.append("Too strict: %d good applicant%s turned away, %s of sound lending lost to other banks." % [turned, " was" if turned == 1 else "s were", LoanApplication.dollars(stat(stats, "turned_away_amount"))])
	if lines.is_empty():
		lines.append("No loans settled and no good applicants came this period.")
	return lines

# --- save and load ---------------------------------------------------------------------

func save_data() -> Dictionary:
	var loans: Array = []
	for loan in book:
		loans.append(SaveGame.resource_to_dict(loan))
	return {
		"book": loans,
		"next_loan_id": next_loan_id,
		"period_first_day": period_first_day,
		"period_stats": _stats_to_save(),
		"last_closed_day": last_closed_day,
		"today_events": today_events.duplicate(true),
	}

## The period figures as saved: risky_lent only while it is above 0.
func _stats_to_save() -> Dictionary:
	var saved := period_stats.duplicate(true)
	for scope: String in saved:
		var stats: Dictionary = saved[scope]
		if stat(stats, RISKY_KEY) <= 0.0:
			stats.erase(RISKY_KEY)
	return saved

## A save from before the loan book starts an empty one, its first period
## from the loaded day (call after GameClock and BusinessDay).
func load_data(data: Dictionary) -> void:
	reset()
	if not data.has("book"):
		period_first_day = maxi(1, BusinessDay.stats_day)
		last_closed_day = BusinessDay.stats_day - 1
		return
	for entry in SaveGame.dicts_of(SaveGame.array_of(data, "book")):
		var loan := BookedLoan.new()
		SaveGame.fill_resource(loan, entry)
		book.append(loan)
	next_loan_id = maxi(1, SaveGame.int_of(data, "next_loan_id", 1))
	period_first_day = maxi(1, SaveGame.int_of(data, "period_first_day", 1))
	var saved := SaveGame.dict_of(data, "period_stats")
	for scope: String in [PLAYER, BRANCH]:
		var from := SaveGame.dict_of(saved, scope)
		var stats: Dictionary = period_stats[scope]
		for key in STAT_KEYS:
			if key != RISKY_KEY or from.has(key):
				stats[key] = SaveGame.float_of(from, key, 0.0)
	last_closed_day = maxi(0, SaveGame.int_of(data, "last_closed_day", 0))
	for event in SaveGame.dicts_of(SaveGame.array_of(data, "today_events")):
		today_events.append({"text": SaveGame.string_of(event, "text", ""), "by_player": SaveGame.bool_of(event, "by_player", false)})
