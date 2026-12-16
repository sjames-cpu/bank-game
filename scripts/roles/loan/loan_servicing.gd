extends RefCounted
class_name LoanServicing

## Loan servicing: late and defaulting loans the player made become cases the
## player can act on (parts 1 and 2 of 4: the rules, the saves and the effects at
## End of Day; no screen yet, behind LoanConfig.servicing_enabled). A case is a
## loan in LoanBookManager.book made by LoanBookManager.PLAYER_MAKER whose stage
## is LATE_REPORTED (nothing is copied or stored for it). The player may act on
## it (Action) in the days before its outcome is settled; what they do is kept
## as records (LoanServicingRecord) in LoanRole.servicing, saved under
## LoanRole.SERVICING_KEY only while there are any, until the loan settles.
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
## changes. At each End of Day LoanBookManager.close_day() calls apply_day(),
## before anything settles: for every loan acted on that day the outcome and the
## loss in the loan's own fields become what result_of() says for all the actions
## taken on it (the same answer however often it is worked out, so nothing is
## applied twice; the dates don't move), the day's Score is applied once by the
## loan book, and the day's lines are kept for the End of Day summary. The player
## sees none of it before that, so quitting and replaying can't teach the cause.

enum Action { CONTACT, REMINDER, PAYMENT_PLAN, COLLECTIONS }
enum Cause { NONE, FORGOT, HARDSHIP, CANNOT_PAY }
enum Refusal {
	NONE, NOT_A_CASE, NOT_YET, TOO_LATE, ALREADY_CONTACTED, ALREADY_REMINDED, ALREADY_DECIDED, DAILY_CAP,
	NOT_LOAN_OFFICER,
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

## What each action reads like in a case's history.
const HISTORY_WORDS: Dictionary = {
	Action.CONTACT: "Contacted",
	Action.REMINDER: "Reminder sent",
	Action.PAYMENT_PLAN: "Payment plan offered",
	Action.COLLECTIONS: "Referred to the recovery team",
}

const REFUSAL_TEXT: Dictionary = {
	Refusal.NOT_A_CASE: "This loan isn't one of yours that is running late.",
	Refusal.NOT_YET: "The late notice has only just been reported; you can act from the next business day.",
	Refusal.TOO_LATE: "Too late to act: this loan's outcome is settled at the end of the day.",
	Refusal.ALREADY_CONTACTED: "You have already contacted this borrower.",
	Refusal.ALREADY_REMINDED: "You have already sent this borrower a reminder.",
	Refusal.ALREADY_DECIDED: "You have already chosen a payment plan or referral for this loan.",
	Refusal.DAILY_CAP: "You have used today's servicing actions.",
	Refusal.NOT_LOAN_OFFICER: "Only a Loan Officer can service loans.",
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

## The last: the day before the outcome is settled (effective_resolve_day()).
static func last_day(loan: BookedLoan) -> int:
	return effective_resolve_day(loan) - LoanConfig.SERVICING_LAST_DAYS_BEFORE_SETTLED

## Whether the day `day` was one the player worked as something other than the
## Loan Officer (a Teller, or a Branch Manager: any recorded role that isn't
## theirs, LoanRole.role_days). A day with no role recorded (the player never
## clocked in) is not one: it keeps counting, as it always has.
static func is_other_role_day(day: int) -> bool:
	if not LoanRole.role_days.has(day):
		return false
	var role: Variant = LoanRole.role_days[day]
	return role != PlayerShift.Role.NONE and role != PlayerShift.Role.LOAN_OFFICER

## Whether servicing windows exist at all: servicing is on and the player is
## not a Branch Manager (who has none: promotion clears the records, and their
## loans settle on their booked days).
static func has_windows() -> bool:
	return LoanConfig.servicing_enabled and not XPManager.is_branch_manager_unlocked

## The day `loan`'s outcome is settled, with the days the player worked as
## another role left out of its servicing window: each such day inside the
## window (from the day after the late notice up to the day before the loan
## settles) pushes the settling day back by one, so a Teller's day never uses up
## a Loan Officer's chance to act. A pure function of the booked dates and
## LoanRole.role_days: nothing is stored, `loan.resolve_day` never moves, and the
## answer is the same however often it is worked out. It is `resolve_day` itself
## for a staff loan, a loan that is never late (paid on time), when servicing
## is off and for a Branch Manager (has_windows()).
static func effective_resolve_day(loan: BookedLoan) -> int:
	var resolve := loan.resolve_day
	if not has_windows() or loan.made_by != LoanBookManager.PLAYER_MAKER or loan.late_day <= 0:
		return resolve
	var day := loan.late_day + 1
	while day < resolve:
		if is_other_role_day(day):
			resolve += 1
		day += 1
	return resolve

## Whether `loan` settles at the End of Day of `day` (LoanBookManager.close_day()).
static func is_settled_by(loan: BookedLoan, day: int) -> bool:
	return effective_resolve_day(loan) <= day

## The first day after a late notice that a role recorded for it can matter to a
## servicing window: the oldest such day over the player's loans that are still
## in the book, or -1 when none has a window (so nothing needs remembering).
static func oldest_window_day() -> int:
	if not has_windows():
		return -1
	var oldest := -1
	for loan in LoanBookManager.book:
		if loan.made_by != LoanBookManager.PLAYER_MAKER or loan.late_day <= 0:
			continue
		var from := loan.late_day + 1
		if oldest == -1 or from < oldest:
			oldest = from
	return oldest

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
			elif cause != Cause.NONE:
				effect["score"] = LoanConfig.REMINDER_WASTED_SCORE
		Action.PAYMENT_PLAN:
			match cause:
				Cause.HARDSHIP:
					effect["outcome"] = BookedLoan.Outcome.LATE
					effect["replace_loss"] = true
					effect["concession"] = LoanConfig.PLAN_CONCESSION_SHARE
					effect["score"] = LoanConfig.PLAN_RESCUE_SCORE
				Cause.FORGOT, Cause.CANNOT_PAY:
					effect["concession"] = LoanConfig.PLAN_CONCESSION_SHARE
					effect["score"] = LoanConfig.PLAN_WASTED_SCORE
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

# --- the list the player works from ------------------------------------------------------

## The cases the player can act on today, soonest "act by" day first (then by
## loan number: nothing about the borrower sorts them).
static func attention_cases(today: int) -> Array[BookedLoan]:
	var found: Array[BookedLoan] = []
	for loan in cases():
		if in_window(loan, today):
			found.append(loan)
	found.sort_custom(func(a: BookedLoan, b: BookedLoan) -> bool:
		return last_day(a) < last_day(b) or (last_day(a) == last_day(b) and a.loan_id < b.loan_id))
	return found

## The cases still needing a decision: in their window with no payment plan or
## referral chosen yet. What the Loan Officer screen's button counts.
func needing_attention(today: int) -> int:
	var count := 0
	for loan in attention_cases(today):
		var decided := false
		for action in actions_for(loan.loan_id):
			if is_decisive(action):
				decided = true
		if not decided:
			count += 1
	return count

## What the player has done on a loan, in plain words ("Contacted, Reminder
## sent"), or "No action yet".
func history_text(loan_id: int) -> String:
	var words := PackedStringArray()
	for action in actions_for(loan_id):
		var word: String = HISTORY_WORDS[action]
		words.append(word)
	return ", ".join(words) if not words.is_empty() else "No action yet"

# --- the player's actions (records) ---------------------------------------------------

## What the player has done and not yet seen applied (LoanRole.servicing).
var records: Array[LoanServicingRecord] = []

func has_data() -> bool:
	return not records.is_empty() or log_day > 0 or explained

## Forgets the actions taken (a promotion or a demotion). The day's End of Day
## lines stay: they describe what already happened.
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

## Whether the player is a Loan Officer today: the role they chose at Opening
## (PlayerShift.role_today) is the Loan Officer's and they haven't been promoted.
## The model's own rule, so no screen can bypass it.
static func is_loan_officer_today() -> bool:
	return PlayerShift.role_today == PlayerShift.Role.LOAN_OFFICER and not XPManager.is_branch_manager_unlocked

## Why `action` on `loan` is refused today, or NONE if it may be taken: it must
## be a case, in its window, with at most one contact, one reminder and one
## decisive action, and under the day's cap.
func refusal(loan: BookedLoan, action: Action, today: int) -> Refusal:
	if not is_loan_officer_today():
		return Refusal.NOT_LOAN_OFFICER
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

## The records taken on business day `day`.
func records_on(day: int) -> Array[LoanServicingRecord]:
	var found: Array[LoanServicingRecord] = []
	for record in records:
		if record.day == day:
			found.append(record)
	return found

## The loan with this number in the book, or null (it has settled and gone).
static func loan_for(loan_id: int) -> BookedLoan:
	for loan in LoanBookManager.book:
		if loan.loan_id == loan_id:
			return loan
	return null

# --- End of Day: applying the day's actions (LoanBookManager.close_day) -------------------------

## The End of Day's servicing lines, for the day `log_day` (kept with the save,
## so a day that ended is shown again after a reload): one that counts the day's
## actions and their Score, then what the decisive actions did.
var log_day: int = 0
var log_lines: Array[String] = []

## Whether the player has been shown the first-case explanation (the servicing
## screen shows it once). Saved inside the servicing section, which exists once
## it is set (a career that never opens the screen saves nothing).
var explained: bool = false

## Applies the actions taken on `day`, before anything settles. For every loan
## acted on today the outcome and the loss in the loan's own fields become what
## result_of() says for all the actions taken on it so far (the same answer however
## often it is worked out, so nothing applies twice; the dates don't move). The
## Score is the sum of today's actions only, to be applied once by the caller.
## Returns {"score", "actions"} (actions on cases that were still cases). The
## day's lines are kept (summary_lines()). Nothing is ever shown at once: the
## player sees all of it here, at End of Day.
func apply_day(day: int) -> Dictionary:
	# An earlier day's lines are done with.
	if log_day != day:
		log_day = 0
		log_lines.clear()
	var score := 0
	var actions := 0
	var touched: Dictionary = {}
	var results: Array[String] = []
	for record in records_on(day):
		var loan := loan_for(record.loan_id)
		if loan == null or not is_case(loan):
			continue
		actions += 1
		var cause := cause_of(loan)
		var points: int = effect_of(cause, record.action as Action)["score"]
		score += points
		touched[loan.loan_id] = loan
		var line := result_line(loan, cause, record.action as Action)
		if line != "":
			results.append(line)
	for loan_id: int in touched:
		var loan: BookedLoan = touched[loan_id]
		var result := result_of(loan, actions_for(loan_id))
		var outcome: int = result["outcome"]
		loan.outcome = outcome as BookedLoan.Outcome
		loan.loss = result["loss"]
	if actions == 0:
		return {"score": 0, "actions": 0}
	log_day = day
	log_lines.clear()
	var score_text := "no change to Score" if score == 0 else "%+d Score" % score
	log_lines.append("Servicing: %d action%s, %s" % [actions, "" if actions == 1 else "s", score_text])
	for i in mini(results.size(), LoanConfig.SERVICING_MAX_RESULT_LINES):
		log_lines.append(results[i])
	if results.size() > LoanConfig.SERVICING_MAX_RESULT_LINES:
		log_lines.append("… and %d more" % (results.size() - LoanConfig.SERVICING_MAX_RESULT_LINES))
	return {"score": score, "actions": actions}

## What a decisive action did, in a line for the End of Day ("" for a contact or
## a reminder: the day's first line counts those).
func result_line(loan: BookedLoan, cause: Cause, action: Action) -> String:
	var share := LoanConfig.PLAN_CONCESSION_SHARE * 100.0
	var natural := natural_outcome(loan)
	var after := result_of(loan, [action] as Array[int])
	var loss_after: float = after["loss"]
	var recovered := LoanApplication.dollars(natural.loss - loss_after)
	match action:
		Action.PAYMENT_PLAN:
			match cause:
				Cause.HARDSHIP:
					return "Rescued: %s (payment plan, %d%% concession)" % [loan.label(), roundi(share)]
				Cause.FORGOT:
					return "Payment plan: %s (%d%% concession; the borrower was only late and would have caught up)" % [loan.label(), roundi(share)]
				Cause.CANNOT_PAY:
					return "Payment plan: %s (%d%% concession; the borrower could not keep to it)" % [loan.label(), roundi(share)]
		Action.COLLECTIONS:
			match cause:
				Cause.CANNOT_PAY:
					return "Recovered: %s (the bank's recovery team recovered %s)" % [loan.label(), recovered]
				Cause.HARDSHIP:
					return "Referred early: %s (the bank's recovery team recovered %s, but the borrower could have been helped)" % [loan.label(), recovered]
				Cause.FORGOT:
					return "Referred early: %s (the borrower had only forgotten; the loan now defaults)" % loan.label()
	return ""

## The End of Day's servicing lines for `today`.
func summary_lines(today: int) -> PackedStringArray:
	var lines := PackedStringArray()
	if log_day != today:
		return lines
	for line in log_lines:
		lines.append(line)
	return lines

## Drops the records of loans that have settled and left the book (after the
## day's settling): their cases are over.
func prune() -> void:
	var kept: Array[LoanServicingRecord] = []
	for record in records:
		if loan_for(record.loan_id) != null:
			kept.append(record)
	records = kept

func save_data() -> Dictionary:
	var saved: Array = []
	for record in records:
		saved.append(record.save_data())
	var data := {"records": saved}
	if explained:
		data["explained"] = true
	if log_day > 0:
		data["log"] = {"day": log_day, "lines": Array(log_lines)}
	return data

func load_data(data: Dictionary) -> void:
	records.clear()
	log_day = 0
	log_lines.clear()
	explained = SaveGame.bool_of(data, "explained", false)
	for entry in SaveGame.dicts_of(SaveGame.array_of(data, "records")):
		var record := LoanServicingRecord.from_data(entry)
		if record != null:
			records.append(record)
	var logged := SaveGame.dict_of(data, "log")
	if not logged.is_empty():
		log_day = maxi(0, SaveGame.int_of(logged, "day", 0))
		log_lines.assign(SaveGame.strings_of(SaveGame.array_of(logged, "lines")))
		if log_lines.is_empty():
			log_day = 0
