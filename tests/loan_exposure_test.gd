extends "res://tests/support/loan/loan_suite.gd"

## Exposure: the dollars lent to HIGH-risk loans or on documents that did not
## check out (LoanBookManager.RISKY_KEY, "risky_lent"), one of the lending
## quality's parts. It is counted when a loan is booked (the player's, a staff
## officer's, and a closing's when it is funded), carried in the same period
## figures as everything else (the loan book's and the Regional window's), written
## to a save only once it is above 0, and never reads anything about the borrower.

const Tier := LoanApplication.RiskTier
const SAMPLES := "res://tests/data/old_saves/"

func key() -> String:
	return LoanBookManager.RISKY_KEY

func period_of(scope: String) -> Dictionary:
	var stats: Dictionary = LoanBookManager.period_stats[scope]
	return stats

func player_figure(figure: String) -> float:
	return LoanBookManager.stat(period_of(LoanBookManager.PLAYER), figure)

func branch_figure(figure: String) -> float:
	return LoanBookManager.stat(period_of(LoanBookManager.BRANCH), figure)

## Through JSON, as a real save is read.
func through_json(data: Dictionary) -> Dictionary:
	var parsed: Variant = JSON.parse_string(JSON.stringify(data))
	var result: Dictionary = parsed
	return result

## An approved (or rejected) application with healthy figures, and the risk the
## caller asks for through the credit score (a low score and a heavy DTI make HIGH).
func application_of(applicant: String, risky: bool, decision: LoanApplication.DecisionType = LoanApplication.DecisionType.APPROVE) -> LoanApplication:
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
	if risky:
		application.credit_score = 520
		application.annual_income = 30000.0
		application.monthly_debt_payments = 900.0
		application.employment_months = 6
	else:
		application.credit_score = 800
		application.annual_income = 200000.0
		application.monthly_debt_payments = 0.0
		application.monthly_housing_payment = 800.0
		application.employment_months = 120
	application.documents_issued = true
	application.decision = decision
	application.decision_amount = application.requested_amount
	application.risk_assessment = application.calculate_risk_assessment()
	return application

func test_the_application_helper_makes_the_risk_it_says() -> void:
	assert_int(application_of("Risky One", true).calculate_risk_assessment()).is_equal(Tier.HIGH)
	assert_int(application_of("Safe One", false).calculate_risk_assessment()).is_equal(Tier.LOW)

# --- counting --------------------------------------------------------------------------

func test_a_high_risk_or_unverified_loan_adds_its_dollars() -> void:
	# Safe and documents fine: nothing, and no entry.
	LoanBookManager.book_loan("Safe", "Auto", 10000.0, Tier.LOW, true, true, "You")
	LoanBookManager.book_loan("Middling", "Auto", 10000.0, Tier.MEDIUM, true, true, "You")
	assert_bool(period_of(LoanBookManager.PLAYER).has(key())).is_false()
	assert_float(player_figure(key())).is_equal(0.0)
	# HIGH risk, the player's own loan.
	LoanBookManager.book_loan("Risky", "Auto", 12000.0, Tier.HIGH, true, true, "You")
	assert_float(player_figure(key())).is_equal(12000.0)
	assert_float(branch_figure(key())).is_equal(12000.0)
	# Documents that did not check out, whatever the tier.
	LoanBookManager.book_loan("Unverified", "Auto", 5000.0, Tier.LOW, false, true, "You")
	assert_float(player_figure(key())).is_equal(17000.0)
	# A staff officer's loan counts for the branch only.
	LoanBookManager.book_loan("Staff Risky", "Auto", 8000.0, Tier.HIGH, true, false, "Priya Anand")
	assert_float(player_figure(key())).is_equal(17000.0)
	assert_float(branch_figure(key())).is_equal(25000.0)
	assert_float(branch_figure("lent")).is_equal(45000.0)

func test_a_decision_counts_only_when_it_books_a_risky_loan() -> void:
	# A staff officer approves a HIGH-risk application: booked, and risky.
	LoanBookManager.note_decision(application_of("Staff Approved", true), false, "Priya Anand")
	assert_float(branch_figure(key())).is_equal(20000.0)
	# A rejection books nothing and adds nothing.
	LoanBookManager.note_decision(application_of("Rejected", true, LoanApplication.DecisionType.REJECT), true, "You", false)
	LoanBookManager.note_decision(application_of("Rejected Too", true, LoanApplication.DecisionType.REJECT), false, "Priya Anand")
	assert_float(branch_figure(key())).is_equal(20000.0)
	# A safe approval adds nothing.
	LoanBookManager.note_decision(application_of("Safe Approved", false), false, "Priya Anand")
	assert_float(branch_figure(key())).is_equal(20000.0)
	assert_float(branch_figure("made")).is_equal(2.0)

func test_a_closing_adds_its_dollars_when_funded_and_nothing_when_stopped() -> void:
	LoanConfig.closings_enabled = true
	# The player's approval opens a closing and books nothing yet.
	var funded_application := application_of("To Fund", true)
	LoanBookManager.note_decision(funded_application, true, "You", false)
	var stopped_application := application_of("To Stop", true)
	LoanBookManager.note_decision(stopped_application, true, "You", false)
	assert_float(player_figure(key())).is_equal(0.0)
	assert_int(LoanRole.closings.count()).is_equal(2)
	var funding := LoanRole.closings.closing_for(funded_application)
	var stopping := LoanRole.closings.closing_for(stopped_application)
	assert_object(funding).is_not_null()
	LoanBookManager.fund(funding)
	assert_float(player_figure(key())).is_equal(20000.0)
	assert_float(branch_figure(key())).is_equal(20000.0)
	# Stopping a closing never books it.
	LoanBookManager.stop(stopping)
	assert_float(player_figure(key())).is_equal(20000.0)
	assert_float(player_figure("made")).is_equal(1.0)

func test_a_staff_takeover_of_a_closing_counts_too() -> void:
	LoanConfig.closings_enabled = true
	var application := application_of("Passed To Staff", true)
	LoanBookManager.note_decision(application, true, "You", false)
	var closing := LoanRole.closings.closing_for(application)
	LoanBookManager.fund(closing)
	assert_float(player_figure(key())).is_equal(20000.0)

# --- fair lending ------------------------------------------------------------------------

func test_exposure_ignores_who_the_borrower_is() -> void:
	var first := application_of("Alpha Person", true)
	var second := application_of("Zed Completely Different", true)
	second.applicant_look = first.applicant_look + 5
	second.id_holder_name = "Somebody Else"
	second.id_portrait_look = first.id_portrait_look + 3
	LoanBookManager.note_decision(first, false, "Priya Anand")
	var after_first := branch_figure(key())
	LoanBookManager.note_decision(second, false, "Priya Anand")
	assert_float(branch_figure(key()) - after_first).is_equal(after_first)
	# And a safe pair, whoever they are, adds nothing.
	var safe_one := application_of("Alpha Person Safe", false)
	var safe_two := application_of("Zed Safe Different", false)
	safe_two.applicant_look = safe_one.applicant_look + 5
	var risky_before := branch_figure(key())
	LoanBookManager.note_decision(safe_one, false, "Priya Anand")
	LoanBookManager.note_decision(safe_two, false, "Priya Anand")
	assert_float(branch_figure(key())).is_equal(risky_before)

# --- saving ------------------------------------------------------------------------------

func test_a_career_that_never_lends_to_a_risky_borrower_writes_no_key() -> void:
	LoanBookManager.book_loan("Safe", "Auto", 10000.0, Tier.LOW, true, true, "You")
	var saved := LoanBookManager.save_data()
	for scope: String in [LoanBookManager.PLAYER, LoanBookManager.BRANCH]:
		var stats := SaveGame.dict_of(SaveGame.dict_of(saved, "period_stats"), scope)
		assert_bool(stats.has(key())).override_failure_message(scope).is_false()
		# The other fourteen figures are all there, as on main.
		assert_int(stats.size()).is_equal(LoanBookManager.STAT_KEYS.size() - 1)
	# Through a load and a save again, still none.
	LoanBookManager.load_data(through_json(saved))
	assert_bool(period_of(LoanBookManager.PLAYER).has(key())).is_false()
	var again := SaveGame.dict_of(SaveGame.dict_of(LoanBookManager.save_data(), "period_stats"), LoanBookManager.PLAYER)
	assert_bool(again.has(key())).is_false()

func test_a_zero_valued_figure_is_never_written() -> void:
	LoanBookManager.period_stats[LoanBookManager.PLAYER][key()] = 0.0
	LoanBookManager.period_stats[LoanBookManager.BRANCH][key()] = 0.0
	var saved := LoanBookManager.save_data()
	for scope: String in [LoanBookManager.PLAYER, LoanBookManager.BRANCH]:
		assert_bool(SaveGame.dict_of(SaveGame.dict_of(saved, "period_stats"), scope).has(key())).override_failure_message(scope).is_false()
	# Saving left the live figures alone.
	assert_bool(period_of(LoanBookManager.PLAYER).has(key())).is_true()

func test_a_risky_loan_saves_the_key_once_and_it_survives_a_load() -> void:
	LoanBookManager.book_loan("Risky", "Auto", 12000.0, Tier.HIGH, true, true, "You")
	LoanBookManager.book_loan("Staff Risky", "Auto", 8000.0, Tier.HIGH, true, false, "Priya Anand")
	var saved := through_json(LoanBookManager.save_data())
	var stats := SaveGame.dict_of(saved, "period_stats")
	assert_float(SaveGame.float_of(SaveGame.dict_of(stats, LoanBookManager.PLAYER), key(), -1.0)).is_equal(12000.0)
	assert_float(SaveGame.float_of(SaveGame.dict_of(stats, LoanBookManager.BRANCH), key(), -1.0)).is_equal(20000.0)
	assert_int(JSON.stringify(saved).count("\"%s\"" % key())).is_equal(2)
	LoanBookManager.reset()
	LoanBookManager.load_data(saved)
	assert_float(player_figure(key())).is_equal(12000.0)
	assert_float(branch_figure(key())).is_equal(20000.0)

func test_the_regional_window_keeps_the_figure_through_a_save() -> void:
	XPManager.is_branch_manager_unlocked = true
	RegionalManager._start_window(1, 0)
	assert_bool(RegionalManager.is_collecting()).is_true()
	LoanBookManager.book_loan("Staff Risky", "Auto", 8000.0, Tier.HIGH, true, false, "Priya Anand")
	LoanBookManager.book_loan("Staff Safe", "Auto", 9000.0, Tier.LOW, true, false, "Priya Anand")
	assert_float(LoanBookManager.stat(RegionalManager.lending, key())).is_equal(8000.0)
	var saved := through_json(RegionalManager.save_data())
	RegionalManager.lending.clear()
	RegionalManager.load_data(saved)
	assert_float(LoanBookManager.stat(RegionalManager.lending, key())).is_equal(8000.0)
	assert_float(LoanBookManager.stat(RegionalManager.lending, "lent")).is_equal(17000.0)

func test_the_regional_window_writes_no_key_without_a_risky_loan() -> void:
	XPManager.is_branch_manager_unlocked = true
	RegionalManager._start_window(1, 0)
	LoanBookManager.book_loan("Staff Safe", "Auto", 9000.0, Tier.LOW, true, false, "Priya Anand")
	var window := SaveGame.dict_of(RegionalManager.save_data(), "window")
	assert_bool(SaveGame.dict_of(window, "lending").has(key())).is_false()

func test_old_saves_load_with_no_exposure() -> void:
	var files := ["v1_end_of_day.json", "v1_mid_day.json", "v1_onboarding.json", "v1_promotion.json", "v2_switch_off_mid_day.json"]
	for file_name: String in files:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAMPLES + file_name))
		var root: Dictionary = parsed
		var career: Dictionary = root["career"]
		LoanBookManager.reset()
		RegionalManager.reset()
		LoanBookManager.load_data(SaveGame.dict_of(career, "loan_book"))
		RegionalManager.load_data(SaveGame.dict_of(career, "regional"))
		for scope: String in [LoanBookManager.PLAYER, LoanBookManager.BRANCH]:
			var stats: Dictionary = LoanBookManager.period_stats[scope]
			assert_float(LoanBookManager.stat(stats, key())).override_failure_message("%s %s" % [file_name, scope]).is_equal(0.0)
			assert_bool(stats.has(key())).override_failure_message("%s %s" % [file_name, scope]).is_false()
		assert_float(LoanBookManager.stat(RegionalManager.lending, key())).override_failure_message(file_name).is_equal(0.0)
		# Their figures that were saved are all still there.
		assert_float(LoanBookManager.stat(period_of(LoanBookManager.BRANCH), "made")).override_failure_message(file_name).is_equal(SaveGame.float_of(SaveGame.dict_of(SaveGame.dict_of(SaveGame.dict_of(career, "loan_book"), "period_stats"), LoanBookManager.BRANCH), "made", 0.0))
