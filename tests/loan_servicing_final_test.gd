extends "res://tests/support/loan/loan_suite.gd"

## Part 4 of loan servicing: switched on. Every test here runs with the game's own
## default (LoanConfig.SERVICING_ENABLED_DEFAULT, on; the loan suite starts the
## older tests with it off), and the edge cases go through the real flow where they
## can: the room's End of Day, the desk, the clock-in that chooses the day's role,
## promotion and demotion. Covered: the default itself, the fastest way to see a
## case, promotion and demotion with open cases, going home early, a Teller day,
## a mid-day quit and replay, closings, a returned file, new applicants and cases
## across four slots, the three teaching cases, every old save, a career that never
## services, and fair lending.

const OLD_SAVES := "res://tests/data/old_saves/"
const MAIN_SECTIONS := "res://tests/data/loan/loan_sections_on_main.json"
const SEED := 20260602
const AMOUNT := 20000.0
const FORGOT := LoanServicing.Cause.FORGOT
const HARDSHIP := LoanServicing.Cause.HARDSHIP
const CANNOT := LoanServicing.Cause.CANNOT_PAY
const CONTACT := LoanServicing.Action.CONTACT
const REMINDER := LoanServicing.Action.REMINDER
const PLAN := LoanServicing.Action.PAYMENT_PLAN
const COLLECTIONS := LoanServicing.Action.COLLECTIONS
const LATE := BookedLoan.Outcome.LATE
const DEFAULT := BookedLoan.Outcome.DEFAULT
const LOAN := PlayerShift.Role.LOAN_OFFICER

var lo: LoanOfficerScreen
var screen: LoanServicingScreen
var review: LoanReviewScreen
var window_before: Vector2i

func before_test() -> void:
	await super()
	window_before = get_tree().root.size
	get_tree().root.size = Vector2i(1152, 648)
	lo = room.loan_officer_screen
	screen = lo.servicing_screen
	review = lo.loan_review_screen
	# The game's own settings (the loan suite starts with both off).
	LoanConfig.servicing_enabled = LoanConfig.SERVICING_ENABLED_DEFAULT
	LoanConfig.closings_enabled = LoanConfig.CLOSINGS_ENABLED_DEFAULT
	LoanDeskManager.career_seed = SEED
	XPManager.is_loan_officer_unlocked = true
	for worker in room.loan_desk_workers:
		worker.active = false
	for hint: int in HintManager.Hint.values():
		HintManager.mark_shown(hint)

func after_test() -> void:
	get_tree().root.size = window_before
	await super()

# --- helpers -------------------------------------------------------------------

func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func through_json(data: Dictionary) -> Dictionary:
	var parsed: Variant = JSON.parse_string(JSON.stringify(data, "", false, true))
	return parsed

func fake_loan(id: int) -> BookedLoan:
	var loan := BookedLoan.new()
	loan.loan_id = id
	loan.purpose = "Auto"
	loan.amount = AMOUNT
	loan.risk_tier = LoanApplication.RiskTier.HIGH
	loan.documents_ok = true
	loan.made_by = LoanBookManager.PLAYER_MAKER
	loan.by_player = true
	loan.made_day = 1
	return loan

func id_with_cause(cause: LoanServicing.Cause, nth: int = 0) -> int:
	var seen := 0
	for id in range(1, 6000):
		if LoanServicing.cause_of(fake_loan(id)) == cause:
			if seen == nth:
				return id
			seen += 1
	assert_bool(false).override_failure_message("no loan with that cause").is_true()
	return 0

## The player's loan booked today under a number whose cause is `cause`.
func book_loan_with_cause(cause: LoanServicing.Cause, nth: int = 0, made_by: String = LoanBookManager.PLAYER_MAKER) -> BookedLoan:
	LoanBookManager.next_loan_id = id_with_cause(cause, nth)
	return LoanBookManager.book_loan("Borrower %d" % LoanBookManager.next_loan_id, "Auto", AMOUNT, LoanApplication.RiskTier.HIGH, true, made_by == LoanBookManager.PLAYER_MAKER, made_by, LoanApplication.Collateral.VEHICLE, 18000.0)

## A case whose window includes today (day 1), without passing days.
func case_open_today(cause: LoanServicing.Cause, nth: int = 0, resolve: int = 9) -> BookedLoan:
	var loan := book_loan_with_cause(cause, nth)
	loan.stage = BookedLoan.Stage.LATE_REPORTED
	loan.late_day = 0
	loan.resolve_day = resolve
	return loan

func clock_in_loan() -> void:
	room._on_loan_officer_desk_interacted()
	lo.clock_in_button.pressed.emit()
	lo.hide_screen()

func go_home_from_the_loan_desk() -> void:
	to_closing()
	room._on_loan_officer_desk_interacted()
	lo.clock_out_button.pressed.emit()
	lo.shift_summary_done_button.pressed.emit()
	lo.hide_screen()

func acknowledge_letters() -> void:
	while room.letter_screen.visible and room.letter_screen.action_button.text == "Acknowledge":
		room.letter_screen.action_button.pressed.emit()

func open_servicing_from_the_desk() -> void:
	room._on_loan_officer_desk_interacted()
	await frames(4)
	lo.servicing_button.pressed.emit()
	await frames(6)

func button_for(action: LoanServicing.Action) -> Button:
	var button: Button = screen.action_buttons[action]
	return button

func press(action: LoanServicing.Action) -> void:
	button_for(action).pressed.emit()
	await frames(2)

# --- the default -------------------------------------------------------------------

func test_servicing_is_on_with_the_games_own_default() -> void:
	assert_bool(LoanConfig.SERVICING_ENABLED_DEFAULT).is_true()
	assert_bool(LoanConfig.servicing_enabled).is_true()
	assert_object(lo.servicing_screen).is_not_null()
	assert_object(lo.servicing_button).is_not_null()
	# The loan suite itself starts every older test with it off.
	assert_bool(LoanConfig.CLOSINGS_ENABLED_DEFAULT).is_true()

# --- the fastest way to see a case, through the real flow ------------------------------------

## A loan of the player's whose cause is `cause`, made on day 1 and left to go late
## as days pass (End of Day after End of Day), then the day after the late notice
## begins: the player clocks in as a Loan Officer and the case is there.
## The day, with nobody at a desk: every work slot skipped, End of Day, and the
## next day begun (at Opening).
func pass_a_day() -> void:
	open_work_slot()
	to_closing()
	await go_to_next_day()

func pass_days_until_the_notice(loan: BookedLoan) -> void:
	for step in 14:
		if loan.stage == BookedLoan.Stage.LATE_REPORTED:
			return
		await pass_a_day()
	assert_int(loan.stage).override_failure_message("the late notice never came").is_equal(BookedLoan.Stage.LATE_REPORTED)

func test_a_loan_goes_late_and_the_player_services_it_through_the_real_flow() -> void:
	var loan := book_loan_with_cause(HARDSHIP)
	await pass_days_until_the_notice(loan)
	# The notice came at the End of Day of its late day; the next day opens at Opening.
	assert_int(GameClock.day).is_equal(loan.late_day + 1)
	assert_int(loan.stage).is_equal(BookedLoan.Stage.LATE_REPORTED)
	# Before clocking in there is no role for today: the button is not there.
	room._on_loan_officer_desk_interacted()
	await frames(3)
	assert_bool(lo.servicing_button.visible).is_false()
	# Clocked in as a Loan Officer, it is.
	lo.clock_in_button.pressed.emit()
	await frames(3)
	assert_bool(lo.servicing_button.visible).is_true()
	assert_str(lo.servicing_button.text).is_equal("Loans needing attention (1)")
	lo.servicing_button.pressed.emit()
	await frames(6)
	assert_bool(screen.visible).is_true()
	assert_bool(screen.explanation_label.visible).is_true()
	# Nothing the player does shows an effect at once.
	var score := ScoreManager.total_score
	await press(CONTACT)
	assert_bool(screen.hint_label.visible).is_true()
	await press(PLAN)
	screen.confirm_yes_button.pressed.emit()
	await frames(3)
	assert_str(screen.notice_label.text).is_equal(LoanServicingScreen.DONE_TEXT)
	assert_int(ScoreManager.total_score).is_equal(score)
	assert_int(loan.outcome).is_equal(DEFAULT)
	screen.close_button.pressed.emit()
	await frames(2)
	assert_bool(lo.main_panel.visible).is_true()
	lo.hide_screen()
	# Home early: every work slot left is skipped; End of Day applies the day's actions.
	go_home_from_the_loan_desk()
	await run_end_of_day()
	assert_int(loan.outcome).is_equal(LATE)
	assert_float(loan.loss).is_equal(800.0)
	assert_int(ScoreManager.total_score - score).is_equal(8)
	var summary := room.end_of_day_screen.summary_label.text
	assert_str(summary).contains("Servicing: 2 actions, +8 Score")
	assert_str(summary).contains("Rescued: %s (payment plan, 4%% concession)" % loan.label())
	# And the loan settles as a caught-up one when its day comes.
	for step in 14:
		if not LoanBookManager.book.has(loan):
			break
		await pass_a_day()
	var player_stats: Dictionary = LoanBookManager.period_stats[LoanBookManager.PLAYER]
	assert_float(LoanBookManager.stat(player_stats, "late")).is_equal(1.0)

# --- promotion and demotion with open cases ------------------------------------------------------

func test_a_promotion_with_open_cases_clears_the_records_and_applies_nothing() -> void:
	var own := case_open_today(HARDSHIP)
	var staff := book_loan_with_cause(HARDSHIP, 1, "Ava Cole")
	staff.stage = BookedLoan.Stage.LATE_REPORTED
	staff.late_day = 0
	staff.resolve_day = 9
	PlayerShift.role_today = LOAN
	assert_object(LoanRole.servicing.act(own, PLAN, GameClock.day)).is_not_null()
	LoanRole.servicing.records.append(LoanServicingRecord.make(staff.loan_id, PLAN, GameClock.day))
	var score := ScoreManager.total_score
	XPManager._grant_branch_manager()
	acknowledge_letters()
	assert_bool(LoanRole.servicing.records.is_empty()).is_true()
	open_work_slot()
	to_closing()
	await run_end_of_day()
	# Nothing applied, no Score, and the staff's loan untouched.
	assert_int(own.outcome).is_equal(DEFAULT)
	assert_float(own.loss).is_equal(9200.0)
	assert_int(staff.outcome).is_equal(DEFAULT)
	assert_float(staff.loss).is_equal(9200.0)
	assert_int(ScoreManager.total_score).is_equal(score)
	assert_str(room.end_of_day_screen.summary_label.text).not_contains("Servicing")

func test_a_demotion_starts_clean_and_what_was_applied_stays() -> void:
	var loan := case_open_today(HARDSHIP)
	PlayerShift.role_today = LOAN
	LoanRole.servicing.act(loan, PLAN, GameClock.day)
	GameClock.day = 1
	BusinessDay.stats_day = 1
	LoanBookManager.close_day(1)
	assert_int(loan.outcome).is_equal(LATE)
	XPManager._grant_branch_manager()
	acknowledge_letters()
	assert_bool(LoanRole.servicing.records.is_empty()).is_true()
	LoanRole.servicing.records.append(LoanServicingRecord.make(loan.loan_id, REMINDER, 2))
	XPManager.demote_branch_manager()
	acknowledge_letters()
	# Clean: no records, and what the earlier End of Day did to the loan is still done.
	assert_bool(LoanRole.servicing.records.is_empty()).is_true()
	assert_int(loan.outcome).is_equal(LATE)
	assert_float(loan.loss).is_equal(800.0)
	# A Loan Officer again, the player can service the next case.
	var next_case := case_open_today(CANNOT, 0, 12)
	PlayerShift.role_today = LOAN
	assert_object(LoanRole.servicing.act(next_case, CONTACT, GameClock.day)).is_not_null()

# --- a Teller day ------------------------------------------------------------------------------------

func test_on_a_teller_day_there_is_no_button_and_the_model_refuses() -> void:
	var loan := case_open_today(HARDSHIP)
	PlayerShift.role_today = PlayerShift.Role.NONE
	PlayerShift.report_clock_in(PlayerShift.Role.TELLER)
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.TELLER)
	lo.show_screen()
	await frames(4)
	assert_bool(lo.servicing_button.visible).is_false()
	for action in LoanServicingScreen.ACTION_ORDER:
		assert_int(LoanRole.servicing.refusal(loan, action, GameClock.day)).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
		assert_object(LoanRole.servicing.act(loan, action, GameClock.day)).is_null()
	lo.hide_screen()
	# Nothing to apply: the Teller's End of Day leaves the loan alone.
	PlayerShift.report_clock_out(PlayerShift.Role.TELLER)
	var score := ScoreManager.total_score
	open_work_slot()
	to_closing()
	await run_end_of_day()
	assert_int(loan.outcome).is_equal(DEFAULT)
	assert_int(ScoreManager.total_score).is_equal(score)

# --- a mid-day quit and replay -----------------------------------------------------------------------------

func test_quitting_mid_day_and_replaying_gives_the_same_hint_and_results_and_scores_once() -> void:
	var loan := case_open_today(HARDSHIP)
	PlayerShift.role_today = LOAN
	var start_of_day := through_json(SaveGame.capture())
	var results: Array[Array] = []
	var hints: Array[String] = []
	for attempt in 2:
		if attempt == 1:
			# Quit mid-day: back to the save the day started from.
			screen.hide_screen()
			lo.hide_screen()
			CareerReset.reset_all()
			SaveGame.restore(start_of_day)
			PlayerShift.role_today = LOAN
			LoanDeskManager.career_seed = SEED
			assert_bool(LoanRole.servicing.records.is_empty()).is_true()
			loan = LoanBookManager.book[0]
			assert_int(loan.outcome).is_equal(DEFAULT)
		var score_at_start := ScoreManager.total_score
		await open_servicing_from_the_desk()
		await press(CONTACT)
		hints.append(screen.hint_label.text)
		await press(PLAN)
		screen.confirm_yes_button.pressed.emit()
		await frames(2)
		screen.close_button.pressed.emit()
		lo.hide_screen()
		GameClock.day = 1
		BusinessDay.stats_day = 1
		LoanBookManager.close_day(1)
		results.append([loan.outcome, loan.loss, ScoreManager.total_score - score_at_start, LoanRole.servicing.summary_lines(1)])
	assert_str(hints[1]).is_equal(hints[0])
	assert_array(results[1]).is_equal(results[0])
	var score_delta: int = results[1][2]
	assert_int(score_delta).is_equal(8)

# --- closings, a returned file, new applicants and cases, four slots -----------------------------------------------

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
	application.documents_issued = true
	application.decision = LoanApplication.DecisionType.APPROVE
	application.decision_amount = application.requested_amount
	application.risk_assessment = application.calculate_risk_assessment()
	return application

func test_servicing_never_uses_a_slots_application() -> void:
	clock_in_loan()
	continue_to_slot(DaySchedule.SLOT_9AM)
	var adapter := loan_slot_adapter()
	var closing := LoanRole.closings.open(approved("Slot Closing"), GameClock.day, LoanDeskManager.career_seed, LoanBookManager.reserve_loan_id())
	closing.due_day = GameClock.day
	var returned := LoanDeskManager.generate_application()
	returned.loan_purpose = "Personal"
	returned.documents_issued = true
	var pile_first := LoanDeskManager.player_queue[0]
	var pile_second := LoanDeskManager.player_queue[1]
	var first_case := case_open_today(HARDSHIP, 0, 12)
	var second_case := case_open_today(CANNOT, 0, 13)
	var expected: Array[LoanApplication] = [closing.application, pile_first, pile_second, LoanDeskManager.player_queue[2]]
	var slots: Array[StringName] = [DaySchedule.SLOT_9AM, DaySchedule.SLOT_11AM, DaySchedule.SLOT_1PM, DaySchedule.SLOT_3PM]
	var actions_taken := 0
	for index in 4:
		continue_to_slot(slots[index])
		assert_str(adapter.status_text()).is_equal("Application: 0 / 1")
		assert_object(LoanDeskManager.current_player_application()).override_failure_message("slot %d" % index).is_same(expected[index])
		var reviewed_at_start := lo.applications_reviewed
		# Between the slot's work: a visit to the servicing screen costs no slot.
		await open_servicing_from_the_desk()
		match index:
			0:
				await press(CONTACT)
				actions_taken += 1
			2:
				await press(REMINDER)
				actions_taken += 1
		screen.close_button.pressed.emit()
		await frames(2)
		assert_int(lo.applications_reviewed).is_equal(reviewed_at_start)
		assert_str(adapter.status_text()).is_equal("Application: 0 / 1")
		lo.review_next_button.pressed.emit()
		if index == 0:
			assert_bool(review.is_closing()).is_true()
			review.closing_panel.check_button.pressed.emit()
			review.closing_panel.fund_button.pressed.emit()
		else:
			review.verify_documents_button.pressed.emit()
			review.run_credit_check_button.pressed.emit()
			review.reject_button.pressed.emit()
			review.reason_checks[LoanApplication.DenialReason.TOTAL_DTI].button_pressed = true
			review.submit_denial_button.pressed.emit()
		assert_int(lo.applications_reviewed - reviewed_at_start).is_equal(1)
		review.close_button.pressed.emit()
		lo.hide_screen()
		await frames(3)
		assert_bool(DayFlow.is_between_slots()).override_failure_message("slot %d didn't end" % index).is_true()
		assert_str(slot_card().done_label.text).contains("Applications decided: 1")
		assert_int(LoanDeskManager.player_queue.size()).is_equal(LoanDeskManager.queue_size())
	assert_int(lo.applications_reviewed).is_equal(4)
	assert_int(LoanRole.servicing.records.size()).is_equal(actions_taken)
	assert_int(first_case.outcome).is_equal(DEFAULT)
	assert_int(second_case.outcome).is_equal(DEFAULT)

# --- the first shift's teaching cases and old saves ------------------------------------------------------------------------

func test_the_three_teaching_cases_are_unaffected() -> void:
	for person: String in ["Maria Chen", "Marcus Webb", "Angela Reyes"]:
		var application: LoanApplication = null
		for sample in LoanApplicationsData.teaching_cases():
			if sample.applicant_name == person:
				application = sample
		assert_object(application).is_not_null()
		application.decision = LoanApplication.DecisionType.REJECT if person == "Marcus Webb" else LoanApplication.DecisionType.APPROVE
		application.decision_amount = application.requested_amount
		application.risk_assessment = application.calculate_risk_assessment()
		LoanBookManager.note_decision(application, true, LoanBookManager.PLAYER_MAKER, true)
	assert_int(LoanBookManager.book.size()).is_equal(2)
	assert_int(LoanServicing.cases().size()).is_equal(0)
	PlayerShift.role_today = LOAN
	lo.show_screen()
	await frames(3)
	assert_bool(lo.servicing_button.visible).is_false()
	assert_dict(LoanRole.save_data()).is_empty()

func test_every_old_save_loads_with_no_servicing_state() -> void:
	var loaded := 0
	for file_name in DirAccess.get_files_at(OLD_SAVES):
		if not file_name.ends_with(".json"):
			continue
		var saved := SaveGame.read_file(OLD_SAVES + file_name)
		assert_int(saved.status).override_failure_message(file_name).is_equal(SaveGame.Status.OK)
		LoanRole.servicing.records.append(LoanServicingRecord.make(3, CONTACT, 4))
		LoanRole.servicing.explained = true
		SaveGame.restore(saved.career)
		assert_bool(LoanRole.servicing.has_data()).override_failure_message(file_name).is_false()
		assert_bool(LoanRole.servicing.explained).is_false()
		assert_dict(LoanRole.save_data()).override_failure_message(file_name).is_empty()
		loaded += 1
	assert_int(loaded).is_greater_equal(5)

func test_a_career_that_never_services_saves_what_main_saved() -> void:
	var expected_sections := FileAccess.get_file_as_string(MAIN_SECTIONS).replace("\r\n", "\n")
	assert_str(expected_sections).is_not_empty()
	assert_str(loan_sections_of_a_career_with_no_files()).is_equal(expected_sections)
	assert_dict(LoanRole.save_data()).is_empty()

## The same steps as loan_edge_test's, which made
## tests/data/loan/loan_sections_on_main.json on main.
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

# --- fair lending -----------------------------------------------------------------------------------------------------------------

const FORBIDDEN_WORDS: Array[String] = ["age", "birth", "birthday", "sex", "gender", "race", "ethnic", "ethnicity", "religion", "nationality", "origin", "marital", "married", "citizen", "disability", "look", "portrait"]

## Whether a saved key names a personal characteristic: any of its words (split at
## underscores, so "stage" is not "age") is one of those.
func is_personal_key(key: String) -> bool:
	for word in key.to_lower().split("_"):
		if FORBIDDEN_WORDS.has(word):
			return true
	return false

func test_servicing_stores_no_personal_characteristic() -> void:
	var loan := case_open_today(HARDSHIP)
	PlayerShift.role_today = LOAN
	LoanRole.servicing.act(loan, CONTACT, GameClock.day)
	LoanRole.servicing.explained = true
	GameClock.day = 1
	LoanBookManager.close_day(1)
	var section := SaveGame.dict_of(LoanRole.save_data(), LoanRole.SERVICING_KEY)
	var keys: Array[String] = []
	for key: String in section:
		keys.append(key)
	for record in SaveGame.dicts_of(SaveGame.array_of(section, "records")):
		for key: String in record:
			keys.append(key)
	for key: String in SaveGame.dict_of(section, "log"):
		keys.append(key)
	keys.sort()
	# Records, the day's lines and the flag: nothing else.
	assert_array(keys).is_equal(["action", "day", "day", "explained", "lines", "loan_id", "log", "records"])
	for key in keys:
		assert_bool(is_personal_key(key)).override_failure_message("%s looks like a personal characteristic" % key).is_false()
	# The loan it acts on holds none either (BookedLoan: a name, amounts, days, outcome).
	for key: String in SaveGame.resource_to_dict(loan):
		assert_bool(is_personal_key(key)).override_failure_message("BookedLoan.%s looks like a personal characteristic" % key).is_false()
	# Nor does anything the player reads: the hints, the reasons, the explanation, a row.
	var texts: Array[String] = [LoanServicingScreen.FIRST_CASE_TEXT, LoanServicingScreen.row_text(loan, LoanRole.servicing, GameClock.day)]
	for cause: int in LoanServicing.HINTS:
		var pool: Array = LoanServicing.HINTS[cause]
		for text: String in pool:
			texts.append(text)
	for why: int in LoanServicing.REFUSAL_TEXT:
		var line: String = LoanServicing.REFUSAL_TEXT[why]
		texts.append(line)
	var words := RegEx.new()
	words.compile("(?i)\\b(age|aged|sex|gender|race|racial|ethnic|ethnicity|religion|religious|national origin|nationality|marital|married|single mother|citizen|disabled|disability|pregnan\\w*)\\b")
	for text in texts:
		assert_bool(words.search(text) == null).override_failure_message("a personal characteristic in: %s" % text).is_true()

func test_the_cause_hint_and_order_depend_only_on_tier_documents_and_the_seed() -> void:
	var names: Array[String] = ["Abe Adams", "Zed Zimmer", "Maria Chen"]
	var base := case_open_today(HARDSHIP, 0, 9)
	var cause := LoanServicing.cause_of(base)
	var hint := LoanServicing.hint_for(base)
	for person in names:
		base.borrower = person
		base.purpose = "Home" if person == "Zed Zimmer" else "Auto"
		base.made_by = LoanBookManager.PLAYER_MAKER
		assert_int(LoanServicing.cause_of(base)).is_equal(cause)
		assert_dict(LoanServicing.hint_for(base)).is_equal(hint)
	# The list's order: the act-by day, then the loan number, never the name.
	var first := case_open_today(FORGOT, 0, 7)
	var second := case_open_today(CANNOT, 0, 7)
	first.borrower = "Zed Zimmer"
	second.borrower = "Abe Adams"
	var order := LoanServicing.attention_cases(GameClock.day)
	var by_number := [first.loan_id, second.loan_id]
	by_number.sort()
	var seen_numbers: Array[int] = []
	for loan in order:
		if loan == first or loan == second:
			seen_numbers.append(loan.loan_id)
	assert_array(seen_numbers).is_equal(by_number)
