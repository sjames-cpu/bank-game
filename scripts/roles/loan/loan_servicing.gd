extends RefCounted
class_name LoanServicing

## Loan servicing, part 1 of 4: the rules and the saves, nothing a player can see
## and no effect on any loan yet. A late or defaulting loan the player made is
## a case: a loan in LoanBookManager.book made by LoanBookManager.PLAYER_MAKER
## whose stage is LATE_REPORTED (nothing is copied or stored for it). The player
## may act on it (Action) in the days before its outcome is settled; what they do
## is kept as records (LoanServicingRecord) in LoanRole.servicing, saved under
## LoanRole.SERVICING_KEY only while there are any.
##
## Bank policy, respectfully: the bank contacts the borrower, reminds them,
## offers a payment plan or hands the account to the bank's recovery team. No
## threats, no legal claims.
##
## The hidden cause of a case is never stored. The natural outcome is re-rolled
## from the loan's fixed inputs and the career's seed (natural_outcome(), the
## same roll as when it was booked), so it can't change with what the player
## does or with a reload; a loan that was never serviced gets back exactly the
## outcome and loss it was booked with. The cause comes from that outcome and a
## second draw from the loan's own seed and its risk tier (cause_of()). Fair
## lending: only the risk tier, whether the documents checked out, the career
## seed and the loan's number matter, never the name, look or finances.
##
## Effects (effect_of(), result_of()) are pure data: what a decisive action
## would change. Nothing applies them yet (part 2 does, at End of Day).

enum Action { CONTACT, REMINDER, PAYMENT_PLAN, COLLECTIONS }
enum Cause { NONE, FORGOT, HARDSHIP, CANNOT_PAY }
enum Refusal {
	NONE, NOT_A_CASE, NOT_YET, TOO_LATE, ALREADY_CONTACTED, ALREADY_REMINDED, ALREADY_DECIDED, DAILY_CAP,
}

## What contacting the borrower turns up, by the cause it points at.
const HINTS: Dictionary = {
	Cause.FORGOT: [
		"The borrower says the payment slipped their mind and means to pay it this week.",
		"The borrower thought the automatic payment had gone through and is checking their account.",
		"The borrower was away and missed the notice; they say they will bring the account up to date.",
	],
	Cause.HARDSHIP: [
		"The borrower's work hours were cut recently and money is tight. They expect to recover and would like to talk about a plan.",
		"An unexpected bill has set the borrower back. They want to keep the loan and ask what the bank can offer.",
		"The borrower is between jobs but has something lined up, and would welcome a lower payment for a while.",
	],
	Cause.CANNOT_PAY: [
		"The borrower says there is no income at the moment and no clear way to make the payments.",
		"The borrower explains that their situation has not improved and they do not expect to catch up.",
		"The borrower is open about it: they cannot make payments and have no plan to resume them.",
	],
}

const REFUSAL_TEXT: Dictionary = {
	Refusal.NOT_A_CASE: "This loan isn't one of yours that is running late.",
	Refusal.NOT_YET: "The late notice has only just been reported; you can act from the next business day.",
	Refusal.TOO_LATE: "Too late to act: this loan's outcome is settled at the end of the day.",
	Refusal.ALREADY_CONTACTED: "You have already contacted this borrower.",
	Refusal.ALREADY_REMINDED: "You have already sent this borrower a reminder.",
	Refusal.ALREADY_DECIDED: "You have already chosen a payment plan or referral for this loan.",
	Refusal.DAILY_CAP: "You have used today's servicing actions.",
}

# --- cases and their days ------------------------------------------------------------

## A case: the player's own loan, late notice given, outcome not yet settled
## (a settled loan has left the book).
static func is_case(loan: BookedLoan) -> bool:
	return loan.made_by == LoanBookManager.PLAYER_MAKER and loan.stage == BookedLoan.Stage.LATE_REPORTED and LoanBookManager.book.has(loan)

## Every case in the book now.
static func cases() -> Array[BookedLoan]:
	var found: Array[BookedLoan] = []
	for loan in LoanBookManager.book:
		if is_case(loan):
			found.append(loan)
	return found

## The first business day the case can be acted on: the day after the late
## notice (given at that day's End of Day).
static func first_day(loan: BookedLoan) -> int:
	return loan.late_day + LoanConfig.SERVICING_FIRST_DAY_AFTER_NOTICE

## The last: the day before the outcome is settled.
static func last_day(loan: BookedLoan) -> int:
	return loan.resolve_day - LoanConfig.SERVICING_LAST_DAYS_BEFORE_SETTLED

## How many business days the case can be acted on (0 if none).
static func window_length(loan: BookedLoan) -> int:
	return maxi(0, last_day(loan) - first_day(loan) + 1)

static func in_window(loan: BookedLoan, today: int) -> bool:
	return today >= first_day(loan) and today <= last_day(loan)

# --- the hidden cause ---------------------------------------------------------------

## What `loan` would turn out as with no servicing: its booked outcome, dates and
## loss, re-rolled from its fixed inputs (tier, documents, day made, amount,
## purpose, collateral) and the career's seed. A new loan object; `loan` is not
## touched, and nothing about the borrower is read.
static func natural_outcome(loan: BookedLoan) -> BookedLoan:
	var natural := BookedLoan.new()
	natural.loan_id = loan.loan_id
	natural.purpose = loan.purpose
	natural.amount = loan.amount
	natural.risk_tier = loan.risk_tier
	natural.documents_ok = loan.documents_ok
	natural.made_day = loan.made_day
	natural.collateral_kind = loan.collateral_kind
	natural.collateral_value = loan.collateral_value
	LoanBookManager.roll_outcome(natural, LoanBookManager.outcome_rng(loan.loan_id))
	return natural

## Of the loans that would default, the share that is a hardship.
static func hardship_share(tier: LoanApplication.RiskTier, documents_ok: bool) -> float:
	if not documents_ok:
		return LoanConfig.HARDSHIP_SHARE_UNVERIFIED
	var share: float = LoanConfig.HARDSHIP_SHARE.get(tier, 0.0)
	return share

## Why `loan` goes late. Natural LATE: FORGOT. Natural DEFAULT: HARDSHIP or
## CANNOT_PAY by a draw from the career's seed and the loan's number, hardship
## with the tier's share. A loan that would be paid on time: NONE.
static func cause_of(loan: BookedLoan) -> Cause:
	var natural := natural_outcome(loan)
	match natural.outcome:
		BookedLoan.Outcome.LATE:
			return Cause.FORGOT
		BookedLoan.Outcome.DEFAULT:
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([LoanDeskManager.career_seed, "cause", loan.loan_id])
			if rng.randf() < hardship_share(loan.risk_tier, loan.documents_ok):
				return Cause.HARDSHIP
			return Cause.CANNOT_PAY
	return Cause.NONE

## What contacting the borrower turns up: {"shown": the Cause the text reads
## like, "text", "accurate"}. Right with LoanConfig.CONTACT_ACCURACY, otherwise
## it reads like one of the other two causes. From the career's seed and the
## loan's number alone, so it is the same every time. A loan with no cause has an
## empty hint.
static func hint_for(loan: BookedLoan) -> Dictionary:
	var cause := cause_of(loan)
	if cause == Cause.NONE:
		return {"shown": Cause.NONE, "text": "", "accurate": true}
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([LoanDeskManager.career_seed, "hint", loan.loan_id])
	var shown := cause
	var accurate := rng.randf() < LoanConfig.CONTACT_ACCURACY
	if not accurate:
		var others: Array[Cause] = []
		for candidate: Cause in [Cause.FORGOT, Cause.HARDSHIP, Cause.CANNOT_PAY]:
			if candidate != cause:
				others.append(candidate)
		shown = others[rng.randi_range(0, others.size() - 1)]
	var pool: Array = HINTS[shown]
	var text: String = pool[rng.randi_range(0, pool.size() - 1)]
	return {"shown": shown, "text": text, "accurate": accurate}

static func is_decisive(action: int) -> bool:
	return action == Action.PAYMENT_PLAN or action == Action.COLLECTIONS

# --- what an action does (pure data) --------------------------------------------------

## What `action` does to a loan whose cause is `cause`:
## "outcome": the outcome it ends with (BookedLoan.Outcome), or -1 for the natural one;
## "replace_loss": the loss is only the concession (a rescue);
## "keep_loss": the share of the loss kept (1.0 whole);
## "concession": a share of the amount given up, added to the loss;
## "score": Score for the player.
## A loan that goes late for no reason (NONE) and CONTACT change nothing.
static func effect_of(cause: Cause, action: Action) -> Dictionary:
	var effect := {"outcome": -1, "replace_loss": false, "keep_loss": 1.0, "concession": 0.0, "score": 0}
	match action:
		Action.REMINDER:
			if cause == Cause.FORGOT:
				effect["score"] = LoanConfig.REMINDER_FORGOT_SCORE
		Action.PAYMENT_PLAN:
			match cause:
				Cause.HARDSHIP:
					effect["outcome"] = BookedLoan.Outcome.LATE
					effect["replace_loss"] = true
					effect["concession"] = LoanConfig.PLAN_CONCESSION_SHARE
					effect["score"] = LoanConfig.PLAN_RESCUE_SCORE
				Cause.FORGOT, Cause.CANNOT_PAY:
					effect["concession"] = LoanConfig.PLAN_CONCESSION_SHARE
		Action.COLLECTIONS:
			match cause:
				Cause.CANNOT_PAY:
					effect["keep_loss"] = 1.0 - LoanConfig.COLLECTIONS_RECOVERY_SHARE
					effect["score"] = LoanConfig.COLLECTIONS_RIGHT_SCORE
				Cause.HARDSHIP:
					effect["keep_loss"] = 1.0 - LoanConfig.COLLECTIONS_RECOVERY_SHARE
					effect["score"] = LoanConfig.COLLECTIONS_WRONG_SCORE
				Cause.FORGOT:
					effect["outcome"] = BookedLoan.Outcome.DEFAULT
					effect["keep_loss"] = 1.0 - LoanConfig.COLLECTIONS_RECOVERY_SHARE
					effect["score"] = LoanConfig.COLLECTIONS_WRONG_SCORE
	return effect

## What `actions` (Action values, in the order taken) would leave `loan` with:
## {"cause", "outcome" (BookedLoan.Outcome), "loss" (whole dollars), "score"
## (all the actions' Score added up)}. The first decisive action decides the
## outcome and loss; a loan that wasn't serviced gets its natural ones.
static func result_of(loan: BookedLoan, actions: Array[int]) -> Dictionary:
	var natural := natural_outcome(loan)
	var cause := cause_of(loan)
	var outcome: int = natural.outcome
	var loss := natural.loss
	var score := 0
	var decisive: Dictionary = {}
	for action in actions:
		var effect := effect_of(cause, action as Action)
		var points: int = effect["score"]
		score += points
		if decisive.is_empty() and is_decisive(action):
			decisive = effect
	if not decisive.is_empty():
		var final_outcome: int = decisive["outcome"]
		if final_outcome != -1:
			outcome = final_outcome
		var base := loss
		if outcome == BookedLoan.Outcome.DEFAULT and natural.outcome != BookedLoan.Outcome.DEFAULT:
			base = roundf(loan.amount * LoanBookManager.loss_share(loan.purpose, loan.collateral_kind, loan.amount, loan.collateral_value))
		var replace: bool = decisive["replace_loss"]
		var keep: float = decisive["keep_loss"]
		var concession: float = decisive["concession"]
		loss = 0.0 if replace else roundf(base * keep)
		loss += roundf(loan.amount * concession)
	return {"cause": cause, "outcome": outcome, "loss": loss, "score": score}

# --- the player's actions (records) ---------------------------------------------------

## What the player has done and not yet seen applied (LoanRole.servicing).
var records: Array[LoanServicingRecord] = []

func has_data() -> bool:
	return not records.is_empty()

func clear() -> void:
	records.clear()

## Actions taken on `today`, across every case.
func actions_today(today: int) -> int:
	var count := 0
	for record in records:
		if record.day == today:
			count += 1
	return count

func records_for(loan_id: int) -> Array[LoanServicingRecord]:
	var found: Array[LoanServicingRecord] = []
	for record in records:
		if record.loan_id == loan_id:
			found.append(record)
	return found

## The actions taken on one loan, in order.
func actions_for(loan_id: int) -> Array[int]:
	var found: Array[int] = []
	for record in records_for(loan_id):
		found.append(record.action)
	return found

## Why `action` on `loan` is refused today, or NONE if it may be taken: it must
## be a case, in its window, with at most one contact, one reminder and one
## decisive action, and under the day's cap.
func refusal(loan: BookedLoan, action: Action, today: int) -> Refusal:
	if not is_case(loan):
		return Refusal.NOT_A_CASE
	if today < first_day(loan):
		return Refusal.NOT_YET
	if today > last_day(loan):
		return Refusal.TOO_LATE
	for earlier in actions_for(loan.loan_id):
		if earlier == action:
			if action == Action.CONTACT:
				return Refusal.ALREADY_CONTACTED
			if action == Action.REMINDER:
				return Refusal.ALREADY_REMINDED
		if is_decisive(action) and is_decisive(earlier):
			return Refusal.ALREADY_DECIDED
	if actions_today(today) >= LoanConfig.SERVICING_DAILY_CAP:
		return Refusal.DAILY_CAP
	return Refusal.NONE

## Takes `action` on `loan` today: the new record, or null if refused.
func act(loan: BookedLoan, action: Action, today: int) -> LoanServicingRecord:
	if refusal(loan, action, today) != Refusal.NONE:
		return null
	var record := LoanServicingRecord.make(loan.loan_id, action, today)
	records.append(record)
	return record

static func refusal_text(why: Refusal) -> String:
	var text: String = REFUSAL_TEXT.get(why, "")
	return text

func save_data() -> Dictionary:
	var saved: Array = []
	for record in records:
		saved.append(record.save_data())
	return {"records": saved}

func load_data(data: Dictionary) -> void:
	records.clear()
	for entry in SaveGame.dicts_of(SaveGame.array_of(data, "records")):
		var record := LoanServicingRecord.from_data(entry)
		if record != null:
			records.append(record)
