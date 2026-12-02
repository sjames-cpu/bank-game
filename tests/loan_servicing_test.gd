extends "res://tests/support/loan/loan_suite.gd"

## Part 1 of loan servicing: the rules and the saves, nothing a player can see
## and no effect on any loan yet (LoanServicing, LoanServicingRecord, held by
## LoanRole). Covered here: a loan's natural outcome re-rolled exactly (outcome,
## dates and loss, secured and unverified loans too), the hidden cause and the
## contact hint (deterministic, measured shares, only tier, documents and the
## seed matter), every row of the effects table and what it is worth to an
## informed and a blind player, the action rules (own late loans only, one of
## each action, the daily cap, the window) and the saves (round trip, old saves,
## a career that never services saves what main saved, promotion, demotion and
## reset clear the records).

const OLD_SAVES := "res://tests/data/old_saves/"
const MAIN_SECTIONS := "res://tests/data/loan/loan_sections_on_main.json"
const SEED := 20260602
const PURPOSES: Array[String] = ["Auto", "Personal", "Business", "Home"]
## The collateral kinds a loan can be booked with, and "unknown" (an old save).
const KINDS: Array[int] = [-1, 0, 1, 2, 3, 4]
const TIERS: Array[LoanApplication.RiskTier] = [LoanApplication.RiskTier.LOW, LoanApplication.RiskTier.MEDIUM, LoanApplication.RiskTier.HIGH]
const CAUSES: Array[LoanServicing.Cause] = [LoanServicing.Cause.FORGOT, LoanServicing.Cause.HARDSHIP, LoanServicing.Cause.CANNOT_PAY]

func before_test() -> void:
	await super()
	LoanDeskManager.career_seed = SEED
	# Servicing is a Loan Officer's (the model refuses anyone else).
	PlayerShift.role_today = PlayerShift.Role.LOAN_OFFICER

# --- helpers -------------------------------------------------------------------

func through_json(data: Dictionary) -> Dictionary:
	var parsed: Variant = JSON.parse_string(JSON.stringify(data, "", false, true))
	return parsed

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

## A loan object that is not in the book (for the pure rules).
func fake_loan(id: int, tier: LoanApplication.RiskTier = LoanApplication.RiskTier.MEDIUM, documents_ok: bool = true, made_day: int = 1) -> BookedLoan:
	var loan := BookedLoan.new()
	loan.loan_id = id
	loan.borrower = "Fake Borrower"
	loan.purpose = "Auto"
	loan.amount = 20000.0
	loan.risk_tier = tier
	loan.documents_ok = documents_ok
	loan.made_by = LoanBookManager.PLAYER_MAKER
	loan.by_player = true
	loan.made_day = made_day
	return loan

## A booked loan (in the book) of the player's whose cause is `cause`: loans
## are booked until one comes out that way (a high-risk tier makes them common).
## $20,000 auto, a vehicle worth $18,000 behind it: a default loses 46% = $9,200.
func case_with_cause(cause: LoanServicing.Cause) -> BookedLoan:
	for attempt in 800:
		var loan := LoanBookManager.book_loan("Case Test", "Auto", 20000.0, LoanApplication.RiskTier.HIGH, true, true, LoanBookManager.PLAYER_MAKER, LoanApplication.Collateral.VEHICLE, 18000.0)
		if LoanServicing.cause_of(loan) == cause:
			loan.stage = BookedLoan.Stage.LATE_REPORTED
			return loan
	assert_bool(false).override_failure_message("no loan with cause %d in 800 tries" % cause).is_true()
	return null

func same_loan_fields(booked: BookedLoan, natural: BookedLoan) -> bool:
	return booked.outcome == natural.outcome and booked.late_day == natural.late_day \
		and booked.days_late == natural.days_late and booked.resolve_day == natural.resolve_day \
		and is_equal_approx(booked.loss, natural.loss)

# --- the switch -----------------------------------------------------------------

func test_the_switch_is_on_in_the_game_and_off_for_the_loan_tests() -> void:
	# The game's default is on (loan_servicing_final_test runs with it); the loan
	# suite starts each test with it off, so the older loan tests behave as before.
	assert_bool(LoanConfig.SERVICING_ENABLED_DEFAULT).is_true()
	assert_bool(LoanConfig.servicing_enabled).is_false()
	# Booking a loan is the same either way: the switch only matters at End of Day.
	var off := LoanBookManager.book_loan("Same", "Auto", 12000.0, LoanApplication.RiskTier.MEDIUM, true, true, "You")
	LoanConfig.servicing_enabled = true
	LoanBookManager.next_loan_id = off.loan_id
	var on := LoanBookManager.book_loan("Same", "Auto", 12000.0, LoanApplication.RiskTier.MEDIUM, true, true, "You")
	assert_bool(same_loan_fields(on, off)).is_true()

# --- the natural outcome -----------------------------------------------------------

func test_the_natural_outcome_is_exactly_what_was_booked_for_thousands_of_loans() -> void:
	var seen := {"on_time": 0, "late": 0, "default": 0, "secured_default": 0, "unsecured_default": 0, "unverified_default": 0}
	var mix := RandomNumberGenerator.new()
	mix.seed = 777
	for career_seed: int in [SEED, 1, 987654321]:
		LoanDeskManager.career_seed = career_seed
		for i in 1500:
			BusinessDay.stats_day = 1 + i % 37
			var tier: LoanApplication.RiskTier = TIERS[mix.randi_range(0, 2)]
			var kind: int = KINDS[mix.randi_range(0, KINDS.size() - 1)]
			var amount := float(mix.randi_range(2, 80)) * 1000.0
			var value := amount * mix.randf_range(0.7, 1.4) if kind > 0 else 0.0
			var loan := LoanBookManager.book_loan("Name %d" % i, PURPOSES[mix.randi_range(0, 3)], amount, tier, mix.randf() < 0.8, true, "You", kind, value)
			var natural := LoanServicing.natural_outcome(loan)
			assert_bool(same_loan_fields(loan, natural)).override_failure_message("seed %d loan %d" % [career_seed, loan.loan_id]).is_true()
			match loan.outcome:
				BookedLoan.Outcome.ON_TIME:
					seen["on_time"] += 1
				BookedLoan.Outcome.LATE:
					seen["late"] += 1
				BookedLoan.Outcome.DEFAULT:
					seen["default"] += 1
					if kind > 0:
						seen["secured_default"] += 1
					else:
						seen["unsecured_default"] += 1
					if not loan.documents_ok:
						seen["unverified_default"] += 1
	for key: String in seen:
		assert_int(seen[key]).override_failure_message(key).is_greater(30)

func test_the_natural_outcome_does_not_touch_the_loan_and_survives_servicing_changes() -> void:
	var loan := case_with_cause(LoanServicing.Cause.HARDSHIP)
	var snapshot := SaveGame.resource_to_dict(loan)
	var natural := LoanServicing.natural_outcome(loan)
	assert_dict(SaveGame.resource_to_dict(loan)).is_equal(snapshot)
	# A later servicing change to the booked fields (part 2) can't change what it would have been.
	loan.outcome = BookedLoan.Outcome.LATE
	loan.loss = 800.0
	var again := LoanServicing.natural_outcome(loan)
	assert_bool(same_loan_fields(again, natural)).is_true()
	assert_int(LoanServicing.cause_of(loan)).is_equal(LoanServicing.Cause.HARDSHIP)

# --- the cause -----------------------------------------------------------------------

func test_the_cause_follows_the_natural_outcome() -> void:
	var counts := {LoanServicing.Cause.NONE: 0, LoanServicing.Cause.FORGOT: 0, LoanServicing.Cause.HARDSHIP: 0, LoanServicing.Cause.CANNOT_PAY: 0}
	for id in range(1, 3000):
		var loan := fake_loan(id, LoanApplication.RiskTier.HIGH)
		var natural := LoanServicing.natural_outcome(loan)
		var cause := LoanServicing.cause_of(loan)
		counts[cause] += 1
		match natural.outcome:
			BookedLoan.Outcome.ON_TIME:
				assert_int(cause).is_equal(LoanServicing.Cause.NONE)
			BookedLoan.Outcome.LATE:
				assert_int(cause).is_equal(LoanServicing.Cause.FORGOT)
			BookedLoan.Outcome.DEFAULT:
				assert_bool(cause == LoanServicing.Cause.HARDSHIP or cause == LoanServicing.Cause.CANNOT_PAY).is_true()
	for cause: int in counts:
		assert_int(counts[cause]).is_greater(100)

## Of the loans that would default, the share that is a hardship.
func hardship_among_defaults(tier: LoanApplication.RiskTier, documents_ok: bool, wanted: int) -> float:
	var hardship := 0
	var defaults := 0
	var id := 1
	while defaults < wanted and id < 600000:
		var loan := fake_loan(id, tier, documents_ok)
		id += 1
		var cause := LoanServicing.cause_of(loan)
		if cause == LoanServicing.Cause.HARDSHIP:
			hardship += 1
			defaults += 1
		elif cause == LoanServicing.Cause.CANNOT_PAY:
			defaults += 1
	assert_int(defaults).is_equal(wanted)
	return float(hardship) / float(defaults)

func test_the_hardship_shares_by_tier_are_measured() -> void:
	assert_float(LoanConfig.HARDSHIP_SHARE[LoanApplication.RiskTier.LOW]).is_equal(0.50)
	assert_float(LoanConfig.HARDSHIP_SHARE[LoanApplication.RiskTier.MEDIUM]).is_equal(0.40)
	assert_float(LoanConfig.HARDSHIP_SHARE[LoanApplication.RiskTier.HIGH]).is_equal(0.30)
	assert_float(LoanConfig.HARDSHIP_SHARE_UNVERIFIED).is_equal(0.10)
	for tier in TIERS:
		var configured := LoanServicing.hardship_share(tier, true)
		var measured := hardship_among_defaults(tier, true, 1200)
		print("servicing: hardship share of defaults, tier %d: %.3f (configured %.2f)" % [tier, measured, configured])
		assert_float(measured).override_failure_message("tier %d: %.3f against %.2f" % [tier, measured, configured]).is_between(configured - 0.045, configured + 0.045)
	var unverified := hardship_among_defaults(LoanApplication.RiskTier.HIGH, false, 1200)
	print("servicing: hardship share of defaults, unverified documents: %.3f (configured 0.10)" % unverified)
	assert_float(unverified).override_failure_message("unverified %.3f" % unverified).is_between(0.10 - 0.045, 0.10 + 0.045)
	# Documents that didn't check out use the unverified share whatever the tier.
	assert_float(LoanServicing.hardship_share(LoanApplication.RiskTier.LOW, false)).is_equal(0.10)

func test_the_cause_depends_only_on_tier_documents_and_the_seed() -> void:
	for id in range(1, 400):
		var plain := fake_loan(id, LoanApplication.RiskTier.MEDIUM, true, 3)
		var other := fake_loan(id, LoanApplication.RiskTier.MEDIUM, true, 3)
		# Name, what the loan is for, how much, what secures it and who made it
		# (a stand-in for look and finances, which a loan never holds).
		other.borrower = "Someone Else Entirely"
		other.purpose = "Home"
		other.amount = 450000.0
		other.collateral_kind = LoanApplication.Collateral.HOUSE
		other.collateral_value = 500000.0
		other.made_by = "Another Officer"
		other.by_player = false
		assert_int(LoanServicing.cause_of(other)).is_equal(LoanServicing.cause_of(plain))
		assert_dict(LoanServicing.hint_for(other)).is_equal(LoanServicing.hint_for(plain))
		var natural_plain := LoanServicing.natural_outcome(plain)
		var natural_other := LoanServicing.natural_outcome(other)
		assert_int(natural_other.outcome).is_equal(natural_plain.outcome)
		assert_int(natural_other.late_day).is_equal(natural_plain.late_day)
		assert_int(natural_other.resolve_day).is_equal(natural_plain.resolve_day)
	# The seed matters: another career's loans go late in other ways.
	var differences := 0
	var first: Array[int] = []
	for id in range(1, 200):
		first.append(LoanServicing.cause_of(fake_loan(id, LoanApplication.RiskTier.HIGH)))
	LoanDeskManager.career_seed = SEED + 1
	for id in range(1, 200):
		if LoanServicing.cause_of(fake_loan(id, LoanApplication.RiskTier.HIGH)) != first[id - 1]:
			differences += 1
	assert_int(differences).is_greater(20)
	# And so does the tier (more of a high tier's loans go late).
	LoanDeskManager.career_seed = SEED
	var low_late := 0
	var high_late := 0
	for id in range(1, 2000):
		if LoanServicing.cause_of(fake_loan(id, LoanApplication.RiskTier.LOW)) != LoanServicing.Cause.NONE:
			low_late += 1
		if LoanServicing.cause_of(fake_loan(id, LoanApplication.RiskTier.HIGH)) != LoanServicing.Cause.NONE:
			high_late += 1
	assert_int(high_late).is_greater(low_late * 3)

func test_the_cause_and_hint_are_the_same_after_a_reload_and_a_reseeded_global_generator() -> void:
	var loans: Array[BookedLoan] = []
	for i in 150:
		var tier: LoanApplication.RiskTier = TIERS[i % 3]
		loans.append(LoanBookManager.book_loan("Name %d" % i, PURPOSES[i % 4], 10000.0 + 1000.0 * i, tier, i % 5 != 0, true, LoanBookManager.PLAYER_MAKER))
	var causes: Array[int] = []
	var hints: Array[Dictionary] = []
	for loan in loans:
		causes.append(LoanServicing.cause_of(loan))
		hints.append(LoanServicing.hint_for(loan))
	# The global generator reseeded, and used, changes nothing.
	seed(31337)
	for i in 50:
		randf()
	randomize()
	for i in loans.size():
		assert_int(LoanServicing.cause_of(loans[i])).is_equal(causes[i])
		assert_dict(LoanServicing.hint_for(loans[i])).is_equal(hints[i])
	# A save and a load (the career's seed and the book come back) changes nothing either.
	var career := through_json(SaveGame.capture())
	CareerReset.reset_all()
	assert_int(LoanBookManager.book.size()).is_equal(0)
	SaveGame.restore(career)
	assert_int(LoanDeskManager.career_seed).is_equal(SEED)
	assert_int(LoanBookManager.book.size()).is_equal(loans.size())
	for i in loans.size():
		var loaded := LoanBookManager.book[i]
		assert_int(LoanServicing.cause_of(loaded)).is_equal(causes[i])
		assert_dict(LoanServicing.hint_for(loaded)).is_equal(hints[i])
		assert_bool(same_loan_fields(loaded, LoanServicing.natural_outcome(loaded))).is_true()
	# Asking again is the same too (contacting twice gives the same hint).
	assert_dict(LoanServicing.hint_for(loans[7])).is_equal(LoanServicing.hint_for(loans[7]))

# --- the hint --------------------------------------------------------------------------

func test_the_hint_is_right_85_times_in_100_and_otherwise_reads_like_another_cause() -> void:
	assert_float(LoanConfig.CONTACT_ACCURACY).is_equal(0.85)
	var cases_seen := 0
	var accurate := 0
	var wrong_shown := {LoanServicing.Cause.FORGOT: 0, LoanServicing.Cause.HARDSHIP: 0, LoanServicing.Cause.CANNOT_PAY: 0}
	var wrong_from := {}
	var texts_used := {}
	for id in range(1, 9000):
		var loan := fake_loan(id, LoanApplication.RiskTier.HIGH, false)
		var cause := LoanServicing.cause_of(loan)
		var hint := LoanServicing.hint_for(loan)
		if cause == LoanServicing.Cause.NONE:
			var none_text: String = hint["text"]
			assert_str(none_text).is_empty()
			continue
		cases_seen += 1
		var shown: int = hint["shown"]
		var text: String = hint["text"]
		var pool: Array = LoanServicing.HINTS[shown]
		assert_bool(pool.has(text)).is_true()
		texts_used[text] = true
		if hint["accurate"]:
			accurate += 1
			assert_int(shown).is_equal(cause)
		else:
			assert_int(shown).is_not_equal(cause)
			wrong_shown[shown] += 1
			wrong_from[cause] = true
	assert_int(cases_seen).is_greater(4000)
	var rate := float(accurate) / float(cases_seen)
	print("servicing: contact hint accuracy %.3f over %d cases" % [rate, cases_seen])
	assert_float(rate).override_failure_message("accuracy %.3f over %d" % [rate, cases_seen]).is_between(0.82, 0.88)
	# A wrong hint can come from either of the other causes, for every cause.
	for cause: int in wrong_shown:
		assert_int(wrong_shown[cause]).is_greater(100)
	assert_int(wrong_from.size()).is_equal(3)
	# Every line of every pool turns up.
	assert_int(texts_used.size()).is_equal(9)

func test_the_hint_texts_are_respectful_policy_language() -> void:
	var banned: Array[String] = ["threat", "lawsuit", "sue ", "arrest", "police", "jail", "harass", "legal action", "garnish", "seize"]
	for cause: int in LoanServicing.HINTS:
		var pool: Array = LoanServicing.HINTS[cause]
		assert_int(pool.size()).is_greater_equal(3)
		for text: String in pool:
			assert_str(text).is_not_empty()
			for word in banned:
				assert_str(text.to_lower()).not_contains(word)
	for why: int in LoanServicing.REFUSAL_TEXT:
		var refusal_line: String = LoanServicing.REFUSAL_TEXT[why]
		assert_str(refusal_line).is_not_empty()

# --- the effects table (pure data) --------------------------------------------------------

## What `actions` leave `loan` with, as [outcome, loss, score].
func result_row(loan: BookedLoan, actions: Array[int]) -> Array:
	var result := LoanServicing.result_of(loan, actions)
	return [result["outcome"], result["loss"], result["score"]]

func test_every_row_of_the_effects_table() -> void:
	var contact: Array[int] = [LoanServicing.Action.CONTACT]
	var remind: Array[int] = [LoanServicing.Action.REMINDER]
	var plan: Array[int] = [LoanServicing.Action.PAYMENT_PLAN]
	var collections: Array[int] = [LoanServicing.Action.COLLECTIONS]
	var late := BookedLoan.Outcome.LATE
	var default := BookedLoan.Outcome.DEFAULT
	# FORGOT: natural LATE, nothing lost. A plan gives up 4% ($800); collections turns it into
	# a default whose natural loss ($9,200) is reduced by 25% ($6,900).
	var forgot := case_with_cause(LoanServicing.Cause.FORGOT)
	assert_int(forgot.outcome).is_equal(late)
	assert_float(forgot.loss).is_equal(0.0)
	assert_array(result_row(forgot, [] as Array[int])).is_equal([late, 0.0, 0])
	assert_array(result_row(forgot, contact)).is_equal([late, 0.0, 0])
	assert_array(result_row(forgot, remind)).is_equal([late, 0.0, 2])
	assert_array(result_row(forgot, plan)).is_equal([late, 800.0, -2])
	assert_array(result_row(forgot, collections)).is_equal([default, 6900.0, -4])
	# HARDSHIP: natural DEFAULT losing $9,200. A plan rescues it (ends LATE, loss only the 4%).
	var hardship := case_with_cause(LoanServicing.Cause.HARDSHIP)
	assert_int(hardship.outcome).is_equal(default)
	assert_float(hardship.loss).is_equal(9200.0)
	assert_array(result_row(hardship, [] as Array[int])).is_equal([default, 9200.0, 0])
	assert_array(result_row(hardship, contact)).is_equal([default, 9200.0, 0])
	assert_array(result_row(hardship, remind)).is_equal([default, 9200.0, -1])
	assert_array(result_row(hardship, plan)).is_equal([late, 800.0, 8])
	assert_array(result_row(hardship, collections)).is_equal([default, 6900.0, -4])
	# CANNOT_PAY: natural DEFAULT. A plan can't save it (and adds the 4%); collections recovers 25%.
	var cannot := case_with_cause(LoanServicing.Cause.CANNOT_PAY)
	assert_int(cannot.outcome).is_equal(default)
	assert_array(result_row(cannot, [] as Array[int])).is_equal([default, 9200.0, 0])
	assert_array(result_row(cannot, contact)).is_equal([default, 9200.0, 0])
	assert_array(result_row(cannot, remind)).is_equal([default, 9200.0, -1])
	assert_array(result_row(cannot, plan)).is_equal([default, 10000.0, -2])
	assert_array(result_row(cannot, collections)).is_equal([default, 6900.0, 8])
	# Several actions: Score adds up, the first decisive action decides.
	assert_array(result_row(hardship, [LoanServicing.Action.CONTACT, LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN] as Array[int])).is_equal([late, 800.0, 7])
	assert_array(result_row(forgot, [LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN] as Array[int])).is_equal([late, 800.0, 0])
	assert_array(result_row(forgot, [LoanServicing.Action.PAYMENT_PLAN, LoanServicing.Action.COLLECTIONS] as Array[int])).is_equal([late, 800.0, -6])
	# The pure data: the loan itself was never changed.
	assert_int(hardship.outcome).is_equal(default)
	assert_float(hardship.loss).is_equal(9200.0)

func test_a_loan_that_would_be_paid_on_time_has_no_effects() -> void:
	var loan: BookedLoan = null
	for attempt in 400:
		loan = LoanBookManager.book_loan("On Time", "Auto", 20000.0, LoanApplication.RiskTier.LOW, true, true, LoanBookManager.PLAYER_MAKER)
		if loan.outcome == BookedLoan.Outcome.ON_TIME:
			break
	assert_int(loan.outcome).is_equal(BookedLoan.Outcome.ON_TIME)
	assert_int(LoanServicing.cause_of(loan)).is_equal(LoanServicing.Cause.NONE)
	for action: LoanServicing.Action in [LoanServicing.Action.CONTACT, LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN, LoanServicing.Action.COLLECTIONS]:
		var effect := LoanServicing.effect_of(LoanServicing.Cause.NONE, action)
		var points: int = effect["score"]
		assert_int(points).is_equal(0)
		assert_bool(effect["replace_loss"]).is_false()
		assert_int(effect["outcome"]).is_equal(-1)
	assert_array(result_row(loan, [LoanServicing.Action.REMINDER] as Array[int])).is_equal([BookedLoan.Outcome.ON_TIME, 0.0, 0])

func test_the_effects_constants() -> void:
	assert_float(LoanConfig.PLAN_CONCESSION_SHARE).is_equal(0.04)
	assert_float(LoanConfig.COLLECTIONS_RECOVERY_SHARE).is_equal(0.25)
	assert_int(LoanConfig.REMINDER_FORGOT_SCORE).is_equal(2)
	assert_int(LoanConfig.REMINDER_WASTED_SCORE).is_equal(-1)
	assert_int(LoanConfig.PLAN_RESCUE_SCORE).is_equal(8)
	assert_int(LoanConfig.PLAN_WASTED_SCORE).is_equal(-2)
	assert_int(LoanConfig.COLLECTIONS_RIGHT_SCORE).is_equal(8)
	assert_int(LoanConfig.COLLECTIONS_WRONG_SCORE).is_equal(-4)
	assert_int(LoanConfig.SERVICING_DAILY_CAP).is_equal(2)

# --- what the actions are worth (the arithmetic behind the numbers) ----------------------------

## The chance of each cause among the cases that open, for loans booked with
## `weights` by tier (documents fine), from LoanBookManager.OUTCOME_ODDS and the
## hardship shares: [FORGOT, HARDSHIP, CANNOT_PAY].
func cause_mix(weights: Dictionary) -> Array[float]:
	var forgot := 0.0
	var hardship := 0.0
	var cannot := 0.0
	for tier: LoanApplication.RiskTier in weights:
		var weight: float = weights[tier]
		var odds := LoanBookManager.odds_for(tier, true)
		var share := LoanServicing.hardship_share(tier, true)
		forgot += weight * odds[1]
		hardship += weight * odds[2] * share
		cannot += weight * odds[2] * (1.0 - share)
	var total := forgot + hardship + cannot
	return [forgot / total, hardship / total, cannot / total]

func score_of(cause: LoanServicing.Cause, action: LoanServicing.Action) -> float:
	var points: int = LoanServicing.effect_of(cause, action)["score"]
	return float(points)

func expected(mix: Array[float], action: LoanServicing.Action) -> float:
	var total := 0.0
	for i in 3:
		total += mix[i] * score_of(CAUSES[i], action)
	return total

## The best single action for each cause, which an informed player picks.
func informed(mix: Array[float]) -> float:
	var total := 0.0
	for i in 3:
		var best := 0.0
		for action: LoanServicing.Action in [LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN, LoanServicing.Action.COLLECTIONS]:
			best = maxf(best, score_of(CAUSES[i], action))
		total += mix[i] * best
	return total

## Always send a reminder, then do what the contact hint reads like: a plan or
## collections (a reminder is the answer to a "forgot" hint). The hint points at
## the real cause CONTACT_ACCURACY of the time, else at either other one.
func contact_policy(mix: Array[float]) -> float:
	var total := 0.0
	var wrong := (1.0 - LoanConfig.CONTACT_ACCURACY) / 2.0
	for i in 3:
		var case_score := score_of(CAUSES[i], LoanServicing.Action.REMINDER)
		for shown in 3:
			var chance := LoanConfig.CONTACT_ACCURACY if shown == i else wrong
			if shown == 1:
				case_score += chance * score_of(CAUSES[i], LoanServicing.Action.PAYMENT_PLAN)
			elif shown == 2:
				case_score += chance * score_of(CAUSES[i], LoanServicing.Action.COLLECTIONS)
		total += mix[i] * case_score
	return total

## Every simple strategy that needs no knowledge of the case: wait, always the
## same action, or a reminder and a plan on everything.
func lazy_strategies(mix: Array[float]) -> Dictionary:
	var remind := expected(mix, LoanServicing.Action.REMINDER)
	var plan := expected(mix, LoanServicing.Action.PAYMENT_PLAN)
	return {
		"wait": 0.0,
		"remind": remind,
		"plan": plan,
		"collections": expected(mix, LoanServicing.Action.COLLECTIONS),
		"remind and plan": remind + plan,
	}

func best_lazy(mix: Array[float]) -> float:
	var best := -1000.0
	var lazy := lazy_strategies(mix)
	for strategy: String in lazy:
		var value: float = lazy[strategy]
		best = maxf(best, value)
	return best

func test_what_each_action_is_worth_to_an_informed_and_a_blind_player() -> void:
	# A careful lender's loans: 60% low and 40% medium.
	var careful := cause_mix({LoanApplication.RiskTier.LOW: 0.6, LoanApplication.RiskTier.MEDIUM: 0.4})
	assert_float(careful[0]).is_between(0.705, 0.717)
	assert_float(careful[1]).is_between(0.119, 0.129)
	assert_float(careful[2]).is_between(0.161, 0.171)
	var all_tiers := cause_mix({LoanApplication.RiskTier.LOW: 0.4, LoanApplication.RiskTier.MEDIUM: 0.35, LoanApplication.RiskTier.HIGH: 0.25})
	var lenient := cause_mix({LoanApplication.RiskTier.LOW: 0.2, LoanApplication.RiskTier.MEDIUM: 0.3, LoanApplication.RiskTier.HIGH: 0.5})
	var mixes: Dictionary = {"careful": careful, "all tiers": all_tiers, "lenient": lenient}
	for mix_name: String in mixes:
		var mix: Array[float] = []
		var source: Array = mixes[mix_name]
		mix.assign(source)
		var lazy := lazy_strategies(mix)
		print("servicing: %s mix FORGOT/HARDSHIP/CANNOT_PAY %.3f/%.3f/%.3f; wait %.2f, remind %.2f, plan %.2f, collections %.2f, remind+plan %.2f; contact policy %.2f; informed %.2f; best lazy %.2f" % [mix_name, mix[0], mix[1], mix[2], lazy["wait"], lazy["remind"], lazy["plan"], lazy["collections"], lazy["remind and plan"], contact_policy(mix), informed(mix), best_lazy(mix)])
		# Nothing beats informed play, and informed play is worth at least 2.5 more than
		# the best strategy that needs no knowledge of the case.
		assert_float(informed(mix) - best_lazy(mix)).override_failure_message("%s: informed %.2f, best lazy %.2f" % [mix_name, informed(mix), best_lazy(mix)]).is_greater_equal(2.5)
		assert_float(contact_policy(mix)).is_less(informed(mix))
		# The realistic player (contact, a reminder, the action the hint points at)
		# is clearly above the best lazy one.
		assert_float(contact_policy(mix) - best_lazy(mix)).override_failure_message("%s: contact policy %.2f, best lazy %.2f" % [mix_name, contact_policy(mix), best_lazy(mix)]).is_greater_equal(1.0)
		for strategy: String in lazy:
			var value: float = lazy[strategy]
			assert_float(value).is_less(informed(mix))
	var remind := expected(careful, LoanServicing.Action.REMINDER)
	var plan := expected(careful, LoanServicing.Action.PAYMENT_PLAN)
	var collections := expected(careful, LoanServicing.Action.COLLECTIONS)
	assert_float(remind).is_between(1.11, 1.15)
	assert_float(plan).is_between(-0.78, -0.74)
	assert_float(collections).is_between(-2.04, -1.98)
	assert_float(informed(careful)).is_between(3.70, 3.78)
	assert_float(remind + plan).is_between(0.35, 0.39)
	assert_float(contact_policy(careful)).is_between(2.68, 2.76)
	# No single action is best for every cause...
	for action: LoanServicing.Action in [LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN, LoanServicing.Action.COLLECTIONS]:
		var best_everywhere := true
		for cause in CAUSES:
			for other: LoanServicing.Action in [LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN, LoanServicing.Action.COLLECTIONS]:
				if score_of(cause, other) > score_of(cause, action):
					best_everywhere = false
		assert_bool(best_everywhere).is_false()
	# ...and no action is free: each one is worth less than waiting (0) on some cause,
	# so a player who does the same thing everywhere pays for it. The best of those, a
	# reminder on every case, is worth only what it earns on the forgetful.
	for action: LoanServicing.Action in [LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN, LoanServicing.Action.COLLECTIONS]:
		var costs_somewhere := false
		for cause in CAUSES:
			if score_of(cause, action) < 0.0:
				costs_somewhere = true
		assert_bool(costs_somewhere).is_true()
	assert_float(plan).is_less(0.0)
	assert_float(collections).is_less(0.0)
	assert_float(best_lazy(careful)).is_equal_approx(remind, 0.0001)
	assert_float(informed(lenient)).is_greater(informed(careful))

# --- the action rules ----------------------------------------------------------------------------

func test_a_case_is_the_players_own_late_reported_loan_still_in_the_book() -> void:
	var own := case_with_cause(LoanServicing.Cause.HARDSHIP)
	assert_bool(LoanServicing.is_case(own)).is_true()
	assert_array(LoanServicing.cases()).contains([own])
	own.stage = BookedLoan.Stage.BOOKED
	assert_bool(LoanServicing.is_case(own)).is_false()
	own.stage = BookedLoan.Stage.LATE_REPORTED
	# A staff officer's loan is never a case.
	var staff := LoanBookManager.book_loan("Staff Loan", "Auto", 9000.0, LoanApplication.RiskTier.HIGH, true, false, "Ava Cole")
	staff.stage = BookedLoan.Stage.LATE_REPORTED
	assert_bool(LoanServicing.is_case(staff)).is_false()
	assert_array(LoanServicing.cases()).not_contains([staff])
	# A loan that is not in the book (settled and gone) isn't one.
	var gone := fake_loan(9000)
	gone.stage = BookedLoan.Stage.LATE_REPORTED
	assert_bool(LoanServicing.is_case(gone)).is_false()
	LoanBookManager.book.erase(own)
	assert_bool(LoanServicing.is_case(own)).is_false()

func test_the_window_runs_from_the_day_after_the_notice_to_the_day_before_it_settles() -> void:
	var loan := case_with_cause(LoanServicing.Cause.HARDSHIP)
	loan.late_day = 10
	loan.resolve_day = 16
	assert_int(LoanServicing.first_day(loan)).is_equal(11)
	assert_int(LoanServicing.last_day(loan)).is_equal(15)
	assert_int(LoanServicing.window_length(loan)).is_equal(5)
	var servicing := LoanServicing.new()
	# The notice is given at the End of Day 10: nothing on Day 10 itself.
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 10)).is_equal(LoanServicing.Refusal.NOT_YET)
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 11)).is_equal(LoanServicing.Refusal.NONE)
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 15)).is_equal(LoanServicing.Refusal.NONE)
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 16)).is_equal(LoanServicing.Refusal.TOO_LATE)
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, 20)).is_equal(LoanServicing.Refusal.TOO_LATE)
	# A window of nothing (settles the day after the notice).
	loan.resolve_day = 11
	assert_int(LoanServicing.window_length(loan)).is_equal(0)
	assert_bool(LoanServicing.in_window(loan, 11)).is_false()

func test_the_window_lengths_for_late_and_defaulting_loans() -> void:
	var lengths := {BookedLoan.Outcome.LATE: {}, BookedLoan.Outcome.DEFAULT: {}}
	for id in range(1, 6000):
		var loan := fake_loan(id, LoanApplication.RiskTier.HIGH, false, 30)
		var natural := LoanServicing.natural_outcome(loan)
		if natural.outcome == BookedLoan.Outcome.ON_TIME:
			continue
		loan.late_day = natural.late_day
		loan.resolve_day = natural.resolve_day
		var length := LoanServicing.window_length(loan)
		var found: Dictionary = lengths[natural.outcome]
		found[length] = true
		# The first day is always the day after the notice, the last the day before it settles.
		assert_int(LoanServicing.first_day(loan)).is_equal(natural.late_day + 1)
		assert_int(LoanServicing.last_day(loan)).is_equal(natural.resolve_day - 1)
	# Late then caught up: settles 3 to 6 days after the notice, so 2 to 5 days to act.
	var late: Dictionary = lengths[BookedLoan.Outcome.LATE]
	var default_lengths: Dictionary = lengths[BookedLoan.Outcome.DEFAULT]
	print("servicing: window lengths, natural LATE %s, natural DEFAULT %s" % [str(late.keys()), str(default_lengths.keys())])
	assert_array(late.keys()).contains_exactly_in_any_order([2, 3, 4, 5])
	# A default settles 5 to 9 days after the notice: 4 to 8 days to act.
	var defaults := default_lengths
	assert_array(defaults.keys()).contains_exactly_in_any_order([4, 5, 6, 7, 8])

func test_one_contact_one_reminder_and_one_decisive_action_per_case() -> void:
	var loan := case_with_cause(LoanServicing.Cause.HARDSHIP)
	give_a_long_window(loan)
	var today := LoanServicing.first_day(loan)
	var servicing := LoanServicing.new()
	assert_object(servicing.act(loan, LoanServicing.Action.CONTACT, today)).is_not_null()
	assert_int(servicing.refusal(loan, LoanServicing.Action.CONTACT, today + 1)).is_equal(LoanServicing.Refusal.ALREADY_CONTACTED)
	assert_object(servicing.act(loan, LoanServicing.Action.CONTACT, today + 1)).is_null()
	assert_object(servicing.act(loan, LoanServicing.Action.REMINDER, today + 1)).is_not_null()
	assert_int(servicing.refusal(loan, LoanServicing.Action.REMINDER, today + 2)).is_equal(LoanServicing.Refusal.ALREADY_REMINDED)
	assert_object(servicing.act(loan, LoanServicing.Action.PAYMENT_PLAN, today + 2)).is_not_null()
	# One decisive action only: a plan, or collections, not both and not twice.
	assert_int(servicing.refusal(loan, LoanServicing.Action.PAYMENT_PLAN, today + 3)).is_equal(LoanServicing.Refusal.ALREADY_DECIDED)
	assert_int(servicing.refusal(loan, LoanServicing.Action.COLLECTIONS, today + 3)).is_equal(LoanServicing.Refusal.ALREADY_DECIDED)
	assert_array(servicing.actions_for(loan.loan_id)).is_equal([LoanServicing.Action.CONTACT, LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN])
	assert_int(servicing.records.size()).is_equal(3)
	# Another case has its own set.
	var other := case_with_cause(LoanServicing.Cause.CANNOT_PAY)
	give_a_long_window(other)
	assert_object(servicing.act(other, LoanServicing.Action.CONTACT, today + 3)).is_not_null()
	assert_object(servicing.act(other, LoanServicing.Action.COLLECTIONS, today + 3)).is_not_null()
	assert_int(servicing.refusal(other, LoanServicing.Action.PAYMENT_PLAN, today + 4)).is_equal(LoanServicing.Refusal.ALREADY_DECIDED)

## Gives `loan` a long window (these tests are about the other rules).
func give_a_long_window(loan: BookedLoan) -> void:
	loan.late_day = 1
	loan.resolve_day = 30

func test_two_actions_a_day_across_all_cases() -> void:
	var first := case_with_cause(LoanServicing.Cause.HARDSHIP)
	var second := case_with_cause(LoanServicing.Cause.CANNOT_PAY)
	var third := case_with_cause(LoanServicing.Cause.FORGOT)
	for loan: BookedLoan in [first, second, third]:
		give_a_long_window(loan)
	var servicing := LoanServicing.new()
	assert_int(LoanConfig.SERVICING_DAILY_CAP).is_equal(2)
	assert_object(servicing.act(first, LoanServicing.Action.CONTACT, 5)).is_not_null()
	assert_object(servicing.act(second, LoanServicing.Action.CONTACT, 5)).is_not_null()
	assert_int(servicing.actions_today(5)).is_equal(2)
	# A third, on a third case or the same one, waits for tomorrow.
	assert_int(servicing.refusal(third, LoanServicing.Action.REMINDER, 5)).is_equal(LoanServicing.Refusal.DAILY_CAP)
	assert_int(servicing.refusal(first, LoanServicing.Action.REMINDER, 5)).is_equal(LoanServicing.Refusal.DAILY_CAP)
	assert_object(servicing.act(third, LoanServicing.Action.REMINDER, 5)).is_null()
	assert_int(servicing.records.size()).is_equal(2)
	# Yesterday's records don't count today.
	assert_int(servicing.actions_today(6)).is_equal(0)
	assert_object(servicing.act(third, LoanServicing.Action.REMINDER, 6)).is_not_null()
	assert_object(servicing.act(first, LoanServicing.Action.REMINDER, 6)).is_not_null()
	assert_int(servicing.refusal(second, LoanServicing.Action.REMINDER, 6)).is_equal(LoanServicing.Refusal.DAILY_CAP)

func test_only_own_late_reported_loans_can_be_acted_on() -> void:
	var servicing := LoanServicing.new()
	var own := case_with_cause(LoanServicing.Cause.HARDSHIP)
	give_a_long_window(own)
	var staff := LoanBookManager.book_loan("Staff Loan", "Auto", 9000.0, LoanApplication.RiskTier.HIGH, true, false, "Ava Cole")
	staff.stage = BookedLoan.Stage.LATE_REPORTED
	give_a_long_window(staff)
	var not_late := LoanBookManager.book_loan("Not Late Yet", "Auto", 9000.0, LoanApplication.RiskTier.HIGH, true, true, LoanBookManager.PLAYER_MAKER)
	give_a_long_window(not_late)
	assert_int(servicing.refusal(staff, LoanServicing.Action.CONTACT, 5)).is_equal(LoanServicing.Refusal.NOT_A_CASE)
	assert_int(servicing.refusal(not_late, LoanServicing.Action.CONTACT, 5)).is_equal(LoanServicing.Refusal.NOT_A_CASE)
	assert_int(servicing.refusal(fake_loan(500), LoanServicing.Action.CONTACT, 5)).is_equal(LoanServicing.Refusal.NOT_A_CASE)
	assert_object(servicing.act(staff, LoanServicing.Action.CONTACT, 5)).is_null()
	assert_object(servicing.act(not_late, LoanServicing.Action.CONTACT, 5)).is_null()
	assert_bool(servicing.has_data()).is_false()
	assert_int(servicing.refusal(own, LoanServicing.Action.CONTACT, 5)).is_equal(LoanServicing.Refusal.NONE)
	# Once it settles (it leaves the book) nothing can be done.
	LoanBookManager.book.erase(own)
	assert_int(servicing.refusal(own, LoanServicing.Action.CONTACT, 5)).is_equal(LoanServicing.Refusal.NOT_A_CASE)
	for why: int in LoanServicing.REFUSAL_TEXT:
		assert_str(LoanServicing.refusal_text(why as LoanServicing.Refusal)).is_not_empty()
	assert_str(LoanServicing.refusal_text(LoanServicing.Refusal.NONE)).is_empty()

func test_nothing_is_applied_to_a_loan_when_an_action_is_taken() -> void:
	var loan := case_with_cause(LoanServicing.Cause.HARDSHIP)
	give_a_long_window(loan)
	var snapshot := SaveGame.resource_to_dict(loan)
	var book_before := LoanBookManager.save_data()
	var score := ScoreManager.total_score
	var reputation := ReputationManager.reputation
	var servicing := LoanServicing.new()
	servicing.act(loan, LoanServicing.Action.CONTACT, 5)
	servicing.act(loan, LoanServicing.Action.PAYMENT_PLAN, 5)
	assert_dict(SaveGame.resource_to_dict(loan)).is_equal(snapshot)
	assert_dict(LoanBookManager.save_data()).is_equal(book_before)
	assert_int(ScoreManager.total_score).is_equal(score)
	assert_int(ReputationManager.reputation).is_equal(reputation)

# --- the saves ------------------------------------------------------------------------------------

func test_a_career_that_never_services_saves_no_servicing_key_and_what_main_saved() -> void:
	assert_dict(LoanRole.save_data()).is_empty()
	var expected_sections := FileAccess.get_file_as_string(MAIN_SECTIONS).replace("\r\n", "\n")
	assert_str(expected_sections).is_not_empty()
	assert_str(loan_sections_of_a_career_with_no_files()).is_equal(expected_sections)
	assert_dict(LoanRole.save_data()).is_empty()
	assert_bool(LoanRole.save_data().has(LoanRole.SERVICING_KEY)).is_false()

func test_records_survive_a_save_and_a_load() -> void:
	var first := case_with_cause(LoanServicing.Cause.HARDSHIP)
	var second := case_with_cause(LoanServicing.Cause.CANNOT_PAY)
	give_a_long_window(first)
	give_a_long_window(second)
	LoanRole.servicing.act(first, LoanServicing.Action.CONTACT, 5)
	LoanRole.servicing.act(second, LoanServicing.Action.COLLECTIONS, 5)
	LoanRole.servicing.act(first, LoanServicing.Action.PAYMENT_PLAN, 6)
	assert_bool(LoanRole.save_data().has(LoanRole.SERVICING_KEY)).is_true()
	var career := through_json(SaveGame.capture())
	var saved_roles := SaveGame.dict_of(SaveGame.dict_of(career, "roles"), "loan")
	var saved := SaveGame.dict_of(saved_roles, LoanRole.SERVICING_KEY)
	assert_int(SaveGame.array_of(saved, "records").size()).is_equal(3)
	CareerReset.reset_all()
	assert_bool(LoanRole.servicing.has_data()).is_false()
	SaveGame.restore(career)
	PlayerShift.role_today = PlayerShift.Role.LOAN_OFFICER
	assert_int(LoanRole.servicing.records.size()).is_equal(3)
	var expected_actions: Array[int] = [LoanServicing.Action.CONTACT, LoanServicing.Action.COLLECTIONS, LoanServicing.Action.PAYMENT_PLAN]
	var expected_days: Array[int] = [5, 5, 6]
	var expected_loans: Array[int] = [first.loan_id, second.loan_id, first.loan_id]
	for i in 3:
		var record := LoanRole.servicing.records[i]
		assert_int(record.action).is_equal(expected_actions[i])
		assert_int(record.day).is_equal(expected_days[i])
		assert_int(record.loan_id).is_equal(expected_loans[i])
	# The loaded records keep the rules going: one decisive action each, the day's cap.
	var loaded_first: BookedLoan = null
	for candidate in LoanBookManager.book:
		if candidate.loan_id == first.loan_id:
			loaded_first = candidate
	assert_object(loaded_first).is_not_null()
	assert_int(LoanRole.servicing.refusal(loaded_first, LoanServicing.Action.COLLECTIONS, 7)).is_equal(LoanServicing.Refusal.ALREADY_DECIDED)
	assert_int(LoanRole.servicing.actions_today(5)).is_equal(2)
	# And it saves the same again.
	assert_dict(through_json({"x": LoanRole.save_data()})).is_equal(through_json({"x": SaveGame.dict_of(SaveGame.dict_of(career, "roles"), "loan")}))

func test_every_old_save_loads_with_no_servicing_records() -> void:
	var loaded := 0
	for file_name in DirAccess.get_files_at(OLD_SAVES):
		if not file_name.ends_with(".json"):
			continue
		var saved := SaveGame.read_file(OLD_SAVES + file_name)
		assert_int(saved.status).override_failure_message(file_name).is_equal(SaveGame.Status.OK)
		# Something left over from another career must not survive the load.
		LoanRole.servicing.records.append(LoanServicingRecord.make(3, LoanServicing.Action.CONTACT, 4))
		SaveGame.restore(saved.career)
		assert_bool(LoanRole.servicing.has_data()).override_failure_message(file_name).is_false()
		assert_dict(LoanRole.save_data()).override_failure_message(file_name).is_empty()
		loaded += 1
	assert_int(loaded).is_greater_equal(5)

func test_a_loan_section_without_the_key_or_with_damaged_records_loads_as_far_as_it_can() -> void:
	LoanRole.servicing.records.append(LoanServicingRecord.make(3, LoanServicing.Action.CONTACT, 4))
	LoanRole.load_data({})
	assert_bool(LoanRole.servicing.has_data()).is_false()
	LoanRole.load_data({LoanRole.SERVICING_KEY: {"records": [{"loan_id": 4, "action": 9, "day": 1}, "junk", {"loan_id": 0, "action": 1, "day": 2}, {"loan_id": 7, "action": 2, "day": 3}]}})
	assert_int(LoanRole.servicing.records.size()).is_equal(1)
	assert_int(LoanRole.servicing.records[0].loan_id).is_equal(7)
	assert_int(LoanRole.servicing.records[0].action).is_equal(LoanServicing.Action.PAYMENT_PLAN)
	LoanRole.load_data({LoanRole.SERVICING_KEY: "junk"})
	assert_bool(LoanRole.servicing.has_data()).is_false()
	# Nothing leaks into the free-form section.
	LoanRole.load_data({LoanRole.SERVICING_KEY: {"records": [{"loan_id": 7, "action": 2, "day": 3}]}, "other": 1})
	assert_bool(LoanRole.section.has(LoanRole.SERVICING_KEY)).is_false()
	var other_value: int = LoanRole.section.get("other", 0)
	assert_int(other_value).is_equal(1)

func acknowledge_letters() -> void:
	while room.letter_screen.visible and room.letter_screen.action_button.text == "Acknowledge":
		room.letter_screen.action_button.pressed.emit()

func test_promotion_demotion_and_reset_clear_the_records() -> void:
	var loan := case_with_cause(LoanServicing.Cause.HARDSHIP)
	give_a_long_window(loan)
	LoanRole.servicing.act(loan, LoanServicing.Action.CONTACT, 5)
	assert_bool(LoanRole.servicing.has_data()).is_true()
	# Promoted: the staff take the cases, the loan itself is left on its natural way.
	var booked_before := SaveGame.resource_to_dict(loan)
	XPManager._grant_branch_manager()
	acknowledge_letters()
	assert_bool(LoanRole.servicing.has_data()).is_false()
	assert_dict(SaveGame.resource_to_dict(loan)).is_equal(booked_before)
	assert_bool(LoanRole.save_data().has(LoanRole.SERVICING_KEY)).is_false()
	# Demoted: starts clean.
	LoanRole.servicing.records.append(LoanServicingRecord.make(loan.loan_id, LoanServicing.Action.REMINDER, 6))
	XPManager.demote_branch_manager()
	acknowledge_letters()
	assert_bool(LoanRole.servicing.has_data()).is_false()
	# And a reset (a new game or a termination).
	LoanRole.servicing.records.append(LoanServicingRecord.make(loan.loan_id, LoanServicing.Action.REMINDER, 6))
	CareerReset.reset_all()
	assert_bool(LoanRole.servicing.has_data()).is_false()
	assert_dict(LoanRole.save_data()).is_empty()
