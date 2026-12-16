extends "res://tests/support/teller_room_suite.gd"

## Save and load (SaveGame, start_screen.gd): a round trip restores every
## saved value, a hire saves, the room saves at clock-outs, promotions and
## the orientation letter; the main menu and its three save slots (each
## saved and loaded on its own, with nothing of one career left in the
## next), the old single save moving into Slot 1, unreadable slots, and
## termination clearing only the slot being played. Every test uses the
## test save files (TEST_PREFIX, see teller_room_suite.gd), never the real
## saves.

const START_SCREEN := "res://scenes/ui/start_screen.tscn"
const INTERVIEW_SCENE := "res://scenes/ui/interview_screen.tscn"

var letters: DisciplineLetterScreen

func before_test() -> void:
	await super()
	# A time-slot day at Opening, as the room starts it.
	start_slots_day()
	letters = room.get_node("UI/DisciplineLetterScreen")

# --- helpers -------------------------------------------------------------------

func acknowledge_letters() -> void:
	while letters.visible and letters.action_button.text == "Acknowledge":
		letters.action_button.pressed.emit()

func roster_member(staff_name: String) -> StaffMember:
	for member in StaffRosterData.get_staff():
		if member.staff_name == staff_name:
			return member
	return null

## Replaces the room with the start screen, as launching the game would.
func open_start_screen() -> StartScreen:
	if is_instance_valid(room):
		room.free()
	var screen: StartScreen = (load(START_SCREEN) as PackedScene).instantiate()
	get_tree().root.add_child(screen)
	get_tree().current_scene = screen
	await get_tree().process_frame
	return screen

## Waits for a change_scene_to_file() and returns the new scene. A new room
## becomes `room`, so after_test() frees it.
func await_scene_change() -> Node:
	await get_tree().process_frame
	await get_tree().process_frame
	var scene := get_tree().current_scene
	if scene is TellerRoom:
		adopt_room(scene as TellerRoom)
	return scene

func write_save_text(text: String) -> void:
	var file := FileAccess.open(SaveGame.path, FileAccess.WRITE)
	file.store_string(text)
	file.close()

## A career with a non-default value in everything the save holds.
func build_full_career() -> void:
	ScoreManager.add_shift_score(137)
	ReputationManager.add_reputation(13)
	XPManager.total_xp = 1234
	XPManager.is_loan_officer_unlocked = true
	XPManager.is_branch_manager_promotion_pending = true
	XPManager.has_seen_branch_orientation = true

	InterviewManager.is_on_probation = true

	# One report (and its letter), plus one mistake not yet rolled into one.
	for i in ReportManager.MISTAKES_PER_REPORT + 1:
		ReportManager.record_mistake(DecisionRecord.Role.TELLER, "Customer %d" % i)
	acknowledge_letters()
	ReportManager.reports_cleared_on_promotion = 2
	# Set after the report, which starts the count over.
	InterviewManager.probation_clean_shifts = 2

	var teller := HistoryManager.add_record(DecisionRecord.Role.TELLER, "Drawer count: Minor", "Minor")
	teller.reviewed = true
	var loan_record := HistoryManager.add_loan_record("Loan decision", "BEST", LoanApplication.RiskTier.HIGH, LoanApplication.DecisionType.COUNTER_OFFER, "Avery Stone", 12345.67)
	loan_record.nothing_affordable = true
	loan_record.documents_problem = true
	HistoryManager.add_staff_record("Derek Voss", ScheduleManager.SLOT_TELLER_WINDOW_1, "Deposit $40", "Mistake")
	HistoryManager.add_record(DecisionRecord.Role.DRAWER_VARIANCE, "Opening count off by $10", "Minor")
	HistoryManager.add_record(DecisionRecord.Role.BRANCH_MANAGER, "Override", "Justified")

	AccountManager.deposit(AccountManager.get_accounts()[0], 2550)
	AccountManager.create_account("Rosa Diaz", 123456)
	var customer := AccountManager.create_account("Sam Chen", 4210)
	customer.is_customer_account = true
	var staff_line := AccountManager.create_account("Sam Chen", 990)
	staff_line.is_customer_account = true
	staff_line.is_staff_line_account = true

	ScheduleManager.open_teller_window_3()
	ScheduleManager.dismiss_staff("Walter Higgins")
	ScheduleManager.confirm_schedule({
		ScheduleManager.SLOT_TELLER_WINDOW_1: roster_member("Nina Ortiz"),
		ScheduleManager.SLOT_TELLER_WINDOW_3: roster_member("Derek Voss"),
		ScheduleManager.SLOT_LOAN_DESK_1: roster_member("Sana Malik"),
	})

	var teller_item := StaffReviewItem.new()
	teller_item.kind = StaffReviewItem.Kind.TELLER
	teller_item.severity = StaffReviewItem.Severity.SERIOUS
	teller_item.staff_name = "Derek Voss"
	teller_item.staff_slot = ScheduleManager.SLOT_TELLER_WINDOW_3
	teller_item.timestamp = "Day 2, 9:30 AM"
	teller_item.customer_name = "Sam Chen"
	teller_item.request_type = ShiftTransaction.Type.WITHDRAWAL
	teller_item.request_amount_cents = 20000
	teller_item.teller_mistake = StaffReviewItem.TellerMistake.WRONG_ACCOUNT
	teller_item.mistake_detail = "used the wrong account"
	var loan_item := StaffReviewItem.new()
	loan_item.kind = StaffReviewItem.Kind.LOAN
	loan_item.severity = StaffReviewItem.Severity.ACCEPTABLE
	loan_item.staff_name = "Sana Malik"
	loan_item.staff_slot = ScheduleManager.SLOT_LOAN_DESK_1
	loan_item.timestamp = "Day 2, 9:31 AM"
	loan_item.applicant_name = "Avery Stone"
	loan_item.requested_amount = 25000.5
	loan_item.loan_purpose = "Car"
	loan_item.credit_score = 702
	loan_item.annual_income = 61234.25
	loan_item.monthly_debt_payments = 812.4
	loan_item.has_worksheet = true
	loan_item.monthly_housing_payment = 1150.0
	loan_item.new_payment = 495.12
	loan_item.term_months = 60
	loan_item.annual_rate = 0.07
	loan_item.front_end_dti = 0.2254
	loan_item.total_dti = 0.4817
	loan_item.employment_months = 30
	loan_item.affordable_amount = 9800.0
	loan_item.decision = LoanApplication.DecisionType.COUNTER_OFFER
	loan_item.decision_amount = 20000.75
	loan_item.grade = LoanApplication.Grade.PARTIAL
	loan_item.documents_text = "ID: none shown\nPay stub: Avery Stone · $5,103 gross/mo\nStatement: none"
	loan_item.docs_missed = true
	loan_item.docs_problem_text = "there was no bank statement"
	loan_item.collateral_text = "Collateral: home $400,000 · appraised $370,000 · down $48,000 (12.0%) · LTV 95.1% · mortgage insurance $293/mo"
	loan_item.credit_report_text = "Credit report: on time 91% · late (2 yrs) 2 × 30-day, 1 × 90-day · utilization 82% · 5 accounts · 3 inquiries · marks: None"
	StaffReviewManager.queue.append(teller_item)
	StaffReviewManager.queue.append(loan_item)
	StaffReviewManager.staff_reports["Derek Voss"] = PackedStringArray(["late", "short"])
	StaffReviewManager.staff_feedbacks["Nina Ortiz"] = 2

	# Day 3, 10:42 AM and a bit (the clock keeps fractions of a minute),
	# saved at its End of Day (a career is saved at the end or start of a
	# day: an ended day loads as it was saved).
	GameClock.day = 3
	BusinessDay.stats_day = 3
	GameClock.minutes = 642.75
	DayFlow.end_of_day_due = true
	HintManager.mark_shown(HintManager.Hint.FIRST_CLOCK_OUT)
	HintManager.mark_shown(HintManager.Hint.LOAN_OFFICER_UNLOCKED)
	# Part-way through onboarding.
	OnboardingManager.step = OnboardingManager.Step.LESSON_VAULT

	# The loan desk: its own seed, past the first teaching case (one decided),
	# a generated applicant queued behind the others, and today's names.
	LoanDeskManager.career_seed = 987654321
	LoanDeskManager.player_decided(LoanDeskManager.current_player_application())
	LoanDeskManager.next_staff_application()
	# The next teaching case on the desk, with its documents.
	LoanDeskManager.current_player_application()

	# The loan book: the player's loan on documents that didn't check out (late
	# already), a staff member's, the period's figures and today's events.
	var late_loan := LoanBookManager.book_loan("Kira Ibarra", "Auto", 18500.0, LoanApplication.RiskTier.MEDIUM, false, true, "You")
	late_loan.stage = BookedLoan.Stage.LATE_REPORTED
	LoanBookManager.book_loan("Tom Walsh", "Home", 250000.0, LoanApplication.RiskTier.LOW, true, false, "Priya Anand", LoanApplication.Collateral.HOUSE, 312500.0)
	LoanBookManager.period_first_day = 2
	LoanBookManager.last_closed_day = 2
	var player_stats: Dictionary = LoanBookManager.period_stats[LoanBookManager.PLAYER]
	player_stats["turned_away"] = 1.0
	player_stats["turned_away_amount"] = 12500.0
	player_stats["losses"] = 7400.5
	LoanBookManager.today_events.append({"text": "Kira Ibarra's auto loan: payment 30 days late", "by_player": true})

	# Hiring: a hire, a vacancy's candidates part-way through their
	# interviews, and a rejected vacancy.
	var hire := StaffCandidate.new()
	hire.staff_name = "Harper Quinn"
	hire.role = "Teller"
	hire.background = "2 years as a teller at a credit union"
	hire.skill = 8
	hire.reliability = 7
	hire.speed = 9
	hire.customer_service = 6
	assert_bool(ScheduleManager.hire_staff(hire.to_staff_member(), ScheduleManager.SLOT_TELLER_WINDOW_2)).is_true()
	var waiting := HiringManager.generate_candidates("Loan Officer")
	waiting[0].questions_asked = 3
	waiting[2].questions_asked = 1
	HiringManager.candidates[ScheduleManager.SLOT_LOAN_DESK_1] = waiting
	HiringManager.rejected_slots.append(ScheduleManager.SLOT_TELLER_WINDOW_1)

	# The Regional Manager: warnings, a demotion's XP target and the review
	# window's data (this career isn't a Branch Manager right now, so it has
	# no window open).
	XPManager.repromotion_xp_target = 2100
	RegionalManager.warnings = 2
	RegionalManager.counted_through_day = 2
	RegionalManager.vault_by_day[2] = VaultReconciliationScreen.DiscrepancyResult.MINOR
	RegionalManager.serious_reviewed = 3
	RegionalManager.serious_ignored = 1
	RegionalManager.serious_excused = 1
	RegionalManager.reviews = 5
	RegionalManager.unfair_reports = 2
	RegionalManager.staff_work = 30
	RegionalManager.staff_mistakes = 4
	RegionalManager.staff_line_served = 25
	RegionalManager.staff_line_abandoned = 2
	RegionalManager.vacant_desk_minutes = 75.5
	RegionalManager.hire_verdicts.assign([HiringManager.Verdict.MIDDLE])

	# The vault's cash supply: a total moved by transfers and closes, an order
	# on its way, a day out of range, and today's movements so far.
	VaultManager.expected_cents = 18765432
	VaultManager.last_closed_day = 2
	VaultManager.last_close = {"day": 2, "delivered": 0, "shipped": 2000000, "staff_net": -4321, "atm_restock": 0, "expected": 18765432, "in_range": true, "order": {"placed_day": 2, "delivery_day": 3, "cents": 3000000}, "truck": "Armored truck: 2 of 2 bags accepted."}
	assert_str(VaultManager.place_order(3 * VaultManager.STRAP_CENTS, 3)).is_empty()
	VaultManager.out_of_range_days.append(1)
	VaultManager.delivered_today_cents = 1000000
	VaultManager.shipped_today_cents = 2000000
	BusinessDay.staff_net_cash_cents = -4321
	# The armored truck: today's visit built (a problem bag among them), a
	# rescheduled shipment, and the Regional review's record of visits.
	VaultManager.pending_orders.append({"placed_day": 1, "delivery_day": 3, "cents": 7 * VaultManager.STRAP_CENTS})
	VaultManager.fake_crew_chance = 1.0
	VaultManager.prepare_visit(3)
	var visit_bags: Array = VaultManager.today_visit["bags"]
	var spoiled: Dictionary = visit_bags[1]
	VaultManager._spoil(spoiled, VaultManager.BagProblem.SEAL_MISMATCH)
	VaultManager.visit_note = "Armored truck: missed; shipment rescheduled for Day 3."
	RegionalManager.shipment_verdicts.assign([VaultManager.ShipmentVerdict.SERIOUS, VaultManager.ShipmentVerdict.CORRECT])

# --- round trip ------------------------------------------------------------------

func test_save_then_load_restores_every_saved_value() -> void:
	build_full_career()
	var saved_career := SaveGame.capture()
	assert_bool(SaveGame.save()).is_true()

	CareerReset.reset_all()
	assert_dict(SaveGame.capture()).is_not_equal(saved_career)

	var result := SaveGame.read()
	assert_int(result.status).is_equal(SaveGame.Status.OK)
	SaveGame.restore(result.career)
	# capture() reads every saved field, every exported property of the saved
	# resources included, so this compares all of them.
	assert_dict(SaveGame.capture()).is_equal(saved_career)

	# And the live state, field by field where it matters most.
	assert_int(ScoreManager.total_score).is_equal(137)
	assert_int(ReputationManager.reputation).is_equal(ReputationManager.STARTING_REPUTATION + 13)
	assert_int(XPManager.total_xp).is_equal(1234)
	assert_bool(XPManager.is_loan_officer_unlocked).is_true()
	assert_bool(XPManager.is_branch_manager_unlocked).is_false()
	assert_bool(XPManager.is_branch_manager_promotion_pending).is_true()
	assert_bool(XPManager.has_seen_branch_orientation).is_true()
	assert_bool(InterviewManager.is_on_probation).is_true()
	assert_int(InterviewManager.probation_clean_shifts).is_equal(2)
	assert_int(ReportManager.get_report_count()).is_equal(1)
	assert_array(Array(ReportManager.reports[0].items)).is_equal(["Customer 0", "Customer 1"])
	var pending: PackedStringArray = ReportManager._pending_mistakes[DecisionRecord.Role.TELLER]
	assert_array(Array(pending)).is_equal(["Customer 2"])
	assert_bool(ReportManager.is_exempt).is_false()
	assert_int(ReportManager.reports_cleared_on_promotion).is_equal(2)
	var loan_record: DecisionRecord = HistoryManager.records.filter(func(r: DecisionRecord) -> bool: return r.has_loan_context)[0]
	assert_float(loan_record.decision_amount).is_equal(12345.67)
	assert_int(loan_record.risk_assessment).is_equal(LoanApplication.RiskTier.HIGH)
	assert_int(HistoryManager._staff_record_count).is_equal(1)
	assert_int(AccountManager.get_accounts()[0].balance_cents).is_equal(AccountManager.DEMO_ACCOUNT_START_CENTS + 2550)
	assert_object(AccountManager.find_account_by_name("Sam Chen", true)).is_not_null()
	assert_int(AccountManager.find_account_by_name("Sam Chen", true).balance_cents).is_equal(990)
	assert_int(AccountManager.find_account_by_name("Sam Chen").balance_cents).is_equal(4210)
	assert_bool(ScheduleManager.is_teller_window_3_open).is_true()
	assert_array(ScheduleManager.dismissed_staff).is_equal(["Walter Higgins"])
	assert_str(ScheduleManager.get_assigned(ScheduleManager.SLOT_TELLER_WINDOW_1).staff_name).is_equal("Nina Ortiz")
	assert_str(ScheduleManager.get_assigned(ScheduleManager.SLOT_TELLER_WINDOW_2).staff_name).is_equal("Harper Quinn")
	assert_int(ScheduleManager.get_assigned(ScheduleManager.SLOT_TELLER_WINDOW_2).speed).is_equal(9)
	# Their uniform look, chosen when hired.
	assert_str(ScheduleManager.get_assigned(ScheduleManager.SLOT_TELLER_WINDOW_2).look).is_equal(StaffLooks.HIRE_LOOKS[0])
	assert_int(ScheduleManager.hired_staff.size()).is_equal(1)
	var waiting: Array[StaffCandidate] = HiringManager.candidates[ScheduleManager.SLOT_LOAN_DESK_1]
	assert_int(waiting.size()).is_equal(3)
	assert_int(waiting[0].questions_asked).is_equal(3)
	assert_int(waiting[2].questions_asked).is_equal(1)
	assert_array(HiringManager.rejected_slots).is_equal([ScheduleManager.SLOT_TELLER_WINDOW_1])
	assert_str(ScheduleManager.get_assigned(ScheduleManager.SLOT_TELLER_WINDOW_3).staff_name).is_equal("Derek Voss")
	assert_int(StaffReviewManager.queue.size()).is_equal(2)
	assert_float(StaffReviewManager.queue[1].annual_income).is_equal(61234.25)
	assert_int(StaffReviewManager.reports_for("Derek Voss")).is_equal(2)
	assert_int(StaffReviewManager.feedbacks_for("Nina Ortiz")).is_equal(2)
	assert_bool(HintManager.has_shown(HintManager.Hint.FIRST_CLOCK_OUT)).is_true()
	assert_int(GameClock.day).is_equal(3)
	assert_float(GameClock.minutes).is_equal(642.75)
	assert_str(GameClock.hud_text()).is_equal("Wed, Day 3 · 10:42 AM")
	assert_bool(HintManager.has_shown(HintManager.Hint.FIRST_CUSTOMER)).is_false()
	assert_int(XPManager.repromotion_xp_target).is_equal(2100)
	assert_int(RegionalManager.warnings).is_equal(2)
	assert_int(RegionalManager.vault_by_day[2]).is_equal(VaultReconciliationScreen.DiscrepancyResult.MINOR)
	assert_float(RegionalManager.vacant_desk_minutes).is_equal(75.5)
	assert_int(VaultManager.expected_cents).is_equal(18765432)
	assert_int(VaultManager.pending_orders.size()).is_equal(2) # the order, and the rescheduled shipment
	assert_int(VaultManager.pending_orders[0]["delivery_day"]).is_equal(4)
	assert_array(Array(VaultManager.out_of_range_days)).is_equal([1])
	assert_int(VaultManager.last_order_day).is_equal(3)
	assert_int(VaultManager.last_closed_day).is_equal(2)
	assert_int(VaultManager.delivered_today_cents).is_equal(1000000)
	assert_int(BusinessDay.staff_net_cash_cents).is_equal(-4321)
	assert_int(VaultManager.today_visit["day"]).is_equal(3)
	assert_bool(VaultManager.today_visit["fake"]).is_true()
	var loaded_bags: Array = VaultManager.today_visit["bags"]
	var loaded_bag: Dictionary = loaded_bags[1]
	assert_int(VaultManager.bag_problem(loaded_bag)).is_equal(VaultManager.BagProblem.SEAL_MISMATCH)
	assert_array(RegionalManager.shipment_verdicts).is_equal([VaultManager.ShipmentVerdict.SERIOUS, VaultManager.ShipmentVerdict.CORRECT])
	assert_int(LoanDeskManager.career_seed).is_equal(987654321)
	assert_int(LoanDeskManager.generated_count).is_equal(2)
	assert_int(LoanDeskManager.player_queue.size()).is_equal(3)
	assert_str(LoanDeskManager.player_queue[0].applicant_name).is_equal("Marcus Webb")
	assert_int(LoanDeskManager.player_queue[2].risk_assessment).is_equal(LoanDeskManager.player_queue[2].risk_tier)
	assert_int(LoanDeskManager.names_today.size()).is_equal(4)
	# The pile's documents: the teaching case on the desk has them (and they
	# check out), the next not yet, the generated applicant's from the start.
	var pile := LoanDeskManager.player_queue
	assert_bool(pile[0].documents_issued).is_true()
	assert_bool(pile[0].documents_check_out()).is_true()
	assert_str(pile[0].stub_name).is_equal("Marcus Webb")
	assert_bool(pile[1].documents_issued).is_false()
	assert_bool(pile[2].documents_issued).is_true()
	var loaded_loan: DecisionRecord = HistoryManager.records.filter(func(r: DecisionRecord) -> bool: return r.has_loan_context)[0]
	assert_bool(loaded_loan.documents_problem).is_true()
	assert_bool(loaded_loan.nothing_affordable).is_true()
	assert_bool(StaffReviewManager.queue[1].docs_missed).is_true()
	assert_int(LoanBookManager.book.size()).is_equal(2)
	assert_str(LoanBookManager.book[0].borrower).is_equal("Kira Ibarra")
	assert_bool(LoanBookManager.book[0].documents_ok).is_false()
	assert_int(LoanBookManager.book[0].stage).is_equal(BookedLoan.Stage.LATE_REPORTED)
	assert_str(LoanBookManager.book[1].made_by).is_equal("Priya Anand")
	assert_int(LoanBookManager.next_loan_id).is_equal(3)
	assert_int(LoanBookManager.period_first_day).is_equal(2)
	var loaded_player: Dictionary = LoanBookManager.period_stats[LoanBookManager.PLAYER]
	var loaded_branch: Dictionary = LoanBookManager.period_stats[LoanBookManager.BRANCH]
	assert_float(LoanBookManager.stat(loaded_player, "losses")).is_equal(7400.5)
	assert_float(LoanBookManager.stat(loaded_branch, "lent")).is_equal(268500.0)
	assert_int(LoanBookManager.today_events.size()).is_equal(1)
	assert_str(StaffReviewManager.queue[1].docs_problem_text).is_equal("there was no bank statement")
	assert_str(StaffReviewManager.queue[1].credit_report_text).contains("1 × 90-day · utilization 82%")
	assert_str(StaffReviewManager.queue[1].collateral_text).contains("appraised $370,000")
	var secured: BookedLoan = LoanBookManager.book.filter(func(loan: BookedLoan) -> bool: return loan.borrower == "Tom Walsh")[0]
	assert_int(secured.collateral_kind).is_equal(LoanApplication.Collateral.HOUSE)
	assert_float(secured.collateral_value).is_equal(312500.0)

## Game time builds up from frame deltas, so it can be any float; a value
## the JSON parser can't read back exactly once made a CI round trip fail
## (510.06136363636364 came back as 510.0613636363637). Both clock-driven
## floats must survive a real save whatever they are.
func test_clock_driven_times_survive_the_save_exactly() -> void:
	XPManager._grant_branch_manager() # the review window holds vacant_desk_minutes
	acknowledge_letters()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var values: Array[float] = [510.06136363636364, 1e-9, 0.1 + 0.2]
	for i in 200:
		values.append(rng.randf_range(0.0, GameClock.MINUTES_PER_DAY - 1.0))
	for value in values:
		GameClock.minutes = value
		RegionalManager.vacant_desk_minutes = value * 3.7
		var saved_career := SaveGame.capture()
		assert_bool(SaveGame.save()).is_true()
		SaveGame.restore(SaveGame.read().career)
		assert_dict(SaveGame.capture()).override_failure_message("%s didn't survive the save" % value).is_equal(saved_career)
		# Within a game second of the live value.
		assert_float(GameClock.minutes).is_equal_approx(value, 1.0 / 60.0)

func test_saved_resources_cover_every_exported_field() -> void:
	# A field added to a saved resource must reach the file without changes
	# to SaveGame: every exported property is written.
	for resource: Resource in [Account.new(), DecisionRecord.new(), DisciplinaryReport.new(), StaffReviewItem.new(), StaffMember.new(), StaffCandidate.new(), LoanApplication.new(), BookedLoan.new()]:
		var saved := SaveGame.resource_to_dict(resource)
		var script: Script = resource.get_script()
		for property in resource.get_property_list():
			var usage: int = property["usage"]
			if usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
				assert_bool(saved.has(property["name"])).override_failure_message("%s.%s isn't saved" % [script.get_global_name(), property["name"]]).is_true()

func test_staff_record_cap_holds_on_load() -> void:
	var career := {"history": {"records": []}}
	var records: Array = career["history"]["records"]
	for i in HistoryManager.MAX_STAFF_RECORDS + 5:
		records.append({"role": DecisionRecord.Role.STAFF, "description": "Staff %d" % i})
	records.append({"role": DecisionRecord.Role.TELLER, "description": "Teller"})
	SaveGame.restore(career)
	assert_int(HistoryManager.records.size()).is_equal(HistoryManager.MAX_STAFF_RECORDS + 1)
	assert_str(HistoryManager.records[0].description).is_equal("Staff 5") # oldest 5 dropped
	assert_int(HistoryManager._staff_record_count).is_equal(HistoryManager.MAX_STAFF_RECORDS)

func test_save_file_is_versioned_json() -> void:
	assert_bool(SaveGame.save()).is_true()
	assert_str(SaveGame.path).is_equal(TEST_SAVE_PATH)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE_PATH))
	assert_int(SaveGame.int_of(data, "format_version", -1)).is_equal(SaveGame.FORMAT_VERSION)
	assert_bool(data["career"] is Dictionary).is_true()
	assert_bool(FileAccess.file_exists(TEST_SAVE_PATH + ".tmp")).is_false()

# --- the real save is the real game's only -----------------------------------------

func test_only_the_real_game_writes_the_real_save() -> void:
	# The real save files are stand-ins here, so even a broken guard can't
	# touch the player's careers; the real ones are user://career_slot_<n>.json
	# and the old single save user://career.json.
	assert_str(SaveGame.real_prefix).is_equal("user://career")
	var stand_in := "user://test_real_career_guard"
	SaveGame.real_prefix = stand_in
	SaveGame.prefix = stand_in
	var stand_in_files: Array[String] = [SaveGame.legacy_path()]
	for slot in range(1, SaveGame.SLOT_COUNT + 1):
		stand_in_files.append(SaveGame.slot_path(slot))
	for file in stand_in_files:
		for leftover: String in [file, file + ".tmp", file + ".bad"]:
			if FileAccess.file_exists(leftover):
				DirAccess.remove_absolute(leftover)
	SaveGame.use_slot(2)
	var slot_2 := SaveGame.slot_path(2)

	# Outside the real game flow, nothing writes, deletes or moves a real slot.
	assert_bool(SaveGame.real_save_allowed).is_false()
	assert_bool(SaveGame.save()).is_false()
	assert_bool(FileAccess.file_exists(slot_2)).is_false()
	write_save_text("{\"format_version\": 1, \"career\": {}}")
	SaveGame.delete()
	assert_bool(FileAccess.file_exists(slot_2)).is_true()
	SaveGame.set_aside()
	assert_bool(FileAccess.file_exists(slot_2)).is_true()
	assert_bool(FileAccess.file_exists(slot_2 + ".bad")).is_false()
	# A clock-out in the room doesn't write it either.
	clock_in()
	for i in CustomerQueue.CUSTOMERS_PER_SHIFT_CAP:
		abandon(spawn())
	assert_bool(clock_out()).is_true()
	assert_str(FileAccess.get_file_as_string(slot_2)).is_equal("{\"format_version\": 1, \"career\": {}}")
	# Nor is the old single save moved into Slot 1.
	SaveGame.path = SaveGame.legacy_path()
	write_save_text("{\"format_version\": 1, \"career\": {}}")
	assert_bool(SaveGame.migrate_legacy_save()).is_false()
	assert_bool(FileAccess.file_exists(SaveGame.legacy_path())).is_true()
	# No slot chosen: nothing is written anywhere.
	SaveGame.leave_slot()
	assert_bool(SaveGame.save()).is_false()

	# Any other path is fine (the tests' own, a scratch script's).
	SaveGame.path = TEST_SAVE_PATH
	assert_bool(SaveGame.save()).is_true()

	# The start screen starts the real game: from then on it may, and the old
	# single save moves into Slot 1 there.
	await open_start_screen()
	assert_bool(SaveGame.real_save_allowed).is_true()
	assert_bool(FileAccess.file_exists(SaveGame.legacy_path())).is_false()
	assert_bool(FileAccess.file_exists(SaveGame.slot_path(1))).is_true()
	SaveGame.use_slot(2)
	assert_bool(SaveGame.save()).is_true()
	assert_bool(SaveGame.read().status == SaveGame.Status.OK).is_true()
	SaveGame.delete()
	assert_bool(FileAccess.file_exists(slot_2)).is_false()
	# The old single save itself is never written, even in the real game.
	SaveGame.path = SaveGame.legacy_path()
	assert_bool(SaveGame.save()).is_false()
	assert_bool(FileAccess.file_exists(SaveGame.legacy_path())).is_false()

	for file in stand_in_files:
		for leftover: String in [file, file + ".tmp", file + ".bad"]:
			if FileAccess.file_exists(leftover):
				DirAccess.remove_absolute(leftover)

func test_the_guard_knows_the_real_saves_however_they_are_spelled() -> void:
	# Only the guard's checks run here (nothing is written), so the real
	# files are safe even if a check is wrong.
	var real_files: Array[String] = ["user://career.json"]
	for slot in range(1, SaveGame.SLOT_COUNT + 1):
		real_files.append("user://career_slot_%d.json" % slot)
	for file in real_files:
		var spellings: Array[String] = [file, file.replace("user://", "user://./"), ProjectSettings.globalize_path(file)]
		if OS.get_name() == "Windows":
			spellings.append(file.to_upper().replace("USER://", "user://"))
		for spelling in spellings:
			assert_bool(SaveGame._is_real(spelling)).override_failure_message("%s isn't guarded" % spelling).is_true()
			SaveGame.path = spelling
			assert_bool(SaveGame._may_write("write")).override_failure_message("%s may be written in a test" % spelling).is_false()
	# The real files stay guarded even with real_prefix pointed elsewhere
	# (the guard's own test stands files in for them).
	SaveGame.real_prefix = "user://test_real_career_guard"
	for file in real_files:
		assert_bool(SaveGame._is_real(file)).is_true()
	assert_bool(SaveGame._is_real("user://test_real_career_guard_slot_3.json")).is_true()
	# Test and scratch files are not real.
	for file: String in [TEST_SAVE_PATH, "user://scratch_shots_career_slot_1.json", "user://career_slot_4.json", "user://career_slot_1.json.tmp"]:
		assert_bool(SaveGame._is_real(file)).override_failure_message("%s counted as real" % file).is_false()

func test_scripts_keep_every_slot_to_their_own_files() -> void:
	# What the scratch screenshot scripts do: every slot the slot screen can
	# pick is then theirs, and none is real, even once the real game is allowed.
	SaveGame.use_saves_named("user://scratch_shots_career")
	assert_str(SaveGame.path).is_equal("user://scratch_shots_career_slot_1.json")
	SaveGame.allow_real_save()
	for slot in range(1, SaveGame.SLOT_COUNT + 1):
		SaveGame.use_slot(slot)
		assert_bool(SaveGame._is_real(SaveGame.path)).is_false()
	assert_bool(SaveGame._is_real(SaveGame.legacy_path())).is_false()
	# And the tests' own files, which every room-driving suite uses.
	use_test_save_path()
	assert_str(SaveGame.path).is_equal(TEST_SAVE_PATH)
	assert_str(SaveGame.prefix).is_equal(TEST_PREFIX)
	assert_bool(SaveGame.real_save_allowed).is_false()

# --- when the room saves -------------------------------------------------------------

## A teller's day is saved at its End of Day, which follows the clock-out
## at Closing (the clock-out itself saves nothing: SlotSavePolicy).
func test_teller_clock_out_saves() -> void:
	clock_in()
	assert_bool(SaveGame.exists()).is_false()
	serve_correctly(spawn())
	for i in CustomerQueue.CUSTOMERS_PER_SHIFT_CAP - 1:
		abandon(spawn())
	assert_bool(clock_out()).is_true()
	assert_bool(SaveGame.exists()).is_false()
	close_desk()
	await run_end_of_day()
	assert_bool(SaveGame.exists()).is_true()
	var saved := SaveGame.read()
	assert_int(SaveGame.int_of(SaveGame.dict_of(saved.career, "score"), "total_score", -999)).is_equal(ScoreManager.total_score)

func test_loan_desk_clock_out_saves() -> void:
	XPManager.is_loan_officer_unlocked = true
	var lo := room.loan_officer_screen
	room._on_loan_officer_desk_interacted()
	lo.clock_in_button.pressed.emit()
	lo.hide_screen()
	assert_bool(SaveGame.exists()).is_false()
	to_closing()
	room._on_loan_officer_desk_interacted()
	lo.clock_out_button.pressed.emit()
	assert_bool(lo.is_clocked_in()).is_false()
	assert_bool(SaveGame.exists()).is_false()
	lo.hide_screen()
	await run_end_of_day()
	assert_bool(SaveGame.exists()).is_true()

func test_promotion_orientation_and_branch_manager_clock_out_save() -> void:
	XPManager._grant_branch_manager()
	assert_bool(SaveGame.exists()).is_true()
	assert_bool(SaveGame.dict_of(SaveGame.read().career, "xp")["is_branch_manager_unlocked"]).is_true()
	acknowledge_letters()

	SaveGame.delete()
	var bm := room.branch_manager_screen
	bm.show_screen()
	bm.clock_in_button.pressed.emit()
	assert_bool(SaveGame.exists()).is_true() # the orientation letter
	assert_bool(SaveGame.dict_of(SaveGame.read().career, "xp")["has_seen_branch_orientation"]).is_true()
	acknowledge_letters()

	SaveGame.delete()
	to_closing()
	reconcile_vault()
	assert_bool(SaveGame.exists()).is_false() # nothing saved mid-day
	bm.clock_out_button.pressed.emit()
	assert_bool(bm.is_clocked_in()).is_false()
	bm.hide_screen()
	await run_end_of_day()
	assert_bool(SaveGame.exists()).is_true()

## Replaces the room with the interview and ends it with `score` points.
func finish_interview(score: int) -> InterviewScreen:
	room.free()
	var interview: InterviewScreen = (load(INTERVIEW_SCENE) as PackedScene).instantiate()
	get_tree().root.add_child(interview)
	get_tree().current_scene = interview
	await get_tree().process_frame
	interview.running_score = score
	interview._finish_interview()
	return interview

func test_rejection_saves_nothing() -> void:
	var interview: InterviewScreen = await finish_interview(InterviewManager.PROBATION_THRESHOLD - 1)
	assert_int(interview.last_outcome).is_equal(InterviewManager.Outcome.REJECTED)
	assert_bool(SaveGame.exists()).is_false()

func test_being_hired_saves() -> void:
	var interview: InterviewScreen = await finish_interview(InterviewManager.HIRE_THRESHOLD)
	assert_int(interview.last_outcome).is_equal(InterviewManager.Outcome.HIRED)
	assert_bool(SaveGame.exists()).is_true()
	assert_bool(SaveGame.dict_of(SaveGame.read().career, "interview")["is_on_probation"]).is_false()

func test_quitting_after_a_probation_hire_continues_on_probation() -> void:
	var interview: InterviewScreen = await finish_interview(InterviewManager.PROBATION_THRESHOLD)
	assert_int(interview.last_outcome).is_equal(InterviewManager.Outcome.HIRED_ON_PROBATION)
	# Saved (into the slot being played) before "Start Shift" is even
	# pressed: quit right here.
	assert_bool(SaveGame.exists()).is_true()
	CareerReset.reset_all()

	# Relaunch: the slot continues the career rather than offering the
	# interview again, and the probation comes with it.
	interview.free()
	var screen: StartScreen = await open_slots()
	assert_str(screen.slot_buttons[0].text).contains("Slot 1 — Teller")
	var scene := await press_slot(screen, 1)
	assert_object(scene).is_instanceof(TellerRoom)
	assert_bool(InterviewManager.is_on_probation).is_true()
	assert_int(InterviewManager.probation_clean_shifts).is_equal(0)
	assert_int(InterviewManager.report_limit()).is_equal(InterviewManager.PROBATION_REPORTS_FOR_TERMINATION)
	assert_str(room.describe_shift_status()).is_equal("Off shift")

# --- main menu and save slots -----------------------------------------------------

## Saves the current career into slot `slot` (which is then the one played).
func save_in_slot(slot: int) -> void:
	SaveGame.use_slot(slot)
	assert_bool(SaveGame.save()).override_failure_message("save in slot %d" % slot).is_true()

## Opens the start screen (as launching the game would) and presses Play.
func open_slots() -> StartScreen:
	var screen: StartScreen = await open_start_screen()
	screen.play_button.pressed.emit()
	return screen

## Clicks slot `slot` and waits for the scene it leads to.
func press_slot(screen: StartScreen, slot: int) -> Node:
	screen.slot_buttons[slot - 1].pressed.emit()
	return await await_scene_change()

func slot_file_text(slot: int) -> String:
	return FileAccess.get_file_as_string(SaveGame.slot_path(slot))

## A fresh career's saved data, without the clock (the room runs it on),
## hints (the room shows its arrival hint) and onboarding (skipped in rooms
## these tests load; onboarding_test.gd covers it), which tests check on
## their own.
func fresh_career_without_clock() -> Dictionary:
	CareerReset.reset_all()
	return current_career_without_clock()

func current_career_without_clock() -> Dictionary:
	var career := without_loan_seed(SaveGame.capture())
	for key: String in ["clock", "hints", "onboarding"]:
		career.erase(key)
	return career

## `career` without its loan desk seed: every new career draws its own
## (LoanDeskManager), so two fresh careers differ only there.
func without_loan_seed(career: Dictionary) -> Dictionary:
	var loan_desk: Dictionary = career.get("loan_desk", {})
	loan_desk.erase("career_seed")
	return career

## Nothing of an earlier career (build_full_career()) or its room is left.
func assert_nothing_left_over(fresh: Dictionary) -> void:
	assert_dict(current_career_without_clock()).is_equal(fresh)
	assert_int(ScoreManager.total_score).is_equal(0)
	assert_int(ReputationManager.reputation).is_equal(ReputationManager.STARTING_REPUTATION)
	assert_int(XPManager.total_xp).is_equal(0)
	assert_bool(XPManager.is_loan_officer_unlocked).is_false()
	assert_bool(XPManager.is_branch_manager_promotion_pending).is_false()
	assert_array(XPManager._desks_on_shift).is_empty()
	assert_int(ReportManager.get_report_count()).is_equal(0)
	assert_bool(ReportManager.is_terminated).is_false()
	assert_bool(InterviewManager.is_on_probation).is_false()
	assert_int(RegionalManager.warnings).is_equal(0)
	assert_int(AccountManager.get_accounts().size()).is_equal(1)
	assert_int(StaffReviewManager.queue.size()).is_equal(0)
	assert_bool(ScheduleManager.is_dismissed("Walter Higgins")).is_false()
	assert_bool(HintManager.has_shown(HintManager.Hint.FIRST_CLOCK_OUT)).is_false()
	assert_int(GameClock.day).is_equal(GameClock.START_DAY)
	assert_float(GameClock.minutes).is_less(GameClock.START_MINUTES + 5.0)
	assert_bool(get_tree().paused).is_false()
	assert_str(room.describe_shift_status()).is_equal("Off shift")
	assert_int(room.customer_queue.queue.size()).is_equal(0)

func test_launch_shows_the_main_menu_and_play_shows_the_slots() -> void:
	assert_str(str(ProjectSettings.get_setting("application/run/main_scene"))).is_equal(START_SCREEN)
	var screen: StartScreen = await open_start_screen()
	assert_bool(screen.menu_panel.visible).is_true()
	assert_bool(screen.slot_panel.visible).is_false()
	assert_str(screen.play_button.text).is_equal("Play")
	assert_str(screen.quit_button.text).is_equal("Quit")
	# Nothing was chosen or started just by opening the menu.
	assert_int(SaveGame.current_slot).is_equal(0)
	assert_object(get_tree().current_scene).is_same(screen)

	screen.play_button.pressed.emit()
	assert_bool(screen.slot_panel.visible).is_true()
	assert_bool(screen.menu_panel.visible).is_false()
	assert_int(screen.slot_buttons.size()).is_equal(SaveGame.SLOT_COUNT)
	assert_int(SaveGame.SLOT_COUNT).is_equal(3)
	screen.back_button.pressed.emit()
	assert_bool(screen.menu_panel.visible).is_true()
	assert_bool(screen.slot_panel.visible).is_false()

func test_empty_slots_show_new_game() -> void:
	var screen: StartScreen = await open_slots()
	for slot in range(1, SaveGame.SLOT_COUNT + 1):
		assert_str(screen.slot_buttons[slot - 1].text).is_equal("Slot %d\nNew Game" % slot)

func test_a_filled_slot_shows_its_role_date_and_last_played() -> void:
	XPManager.is_loan_officer_unlocked = true
	GameClock.day = 3
	BusinessDay.stats_day = 3
	GameClock.minutes = 642.0 # 10:42 AM
	save_in_slot(2)
	var screen: StartScreen = await open_slots()
	var text := screen.slot_buttons[1].text
	assert_str(text).starts_with("Slot 2 — Loan Officer\n")
	# A day saved before it ended picks up at its start.
	assert_str(text).contains("Day 3 · Wednesday 7 January 2026 · Start of day")
	assert_str(text).contains("\nLast played ")
	assert_str(StartScreen.last_played_text("2026-10-21T14:05:33")).is_equal("2026-10-21 14:05")
	# The other slots are still empty.
	assert_str(screen.slot_buttons[0].text).is_equal("Slot 1\nNew Game")
	assert_str(screen.slot_buttons[2].text).is_equal("Slot 3\nNew Game")

## The interview switch off (InterviewManager.INTERVIEW_ENABLED): a new game
## in an empty slot starts in the room as a regular hired Teller, with no
## probation, already saved in that slot (and only there).
func test_new_game_with_the_interview_off_starts_as_a_teller_without_probation() -> void:
	use_interview_setting(false)
	# Left over from an earlier career; a new one must not inherit it.
	InterviewManager.is_on_probation = true
	var screen: StartScreen = await open_slots()
	var scene := await press_slot(screen, 2)

	assert_object(scene).is_instanceof(TellerRoom)
	assert_str(Hud.role_name()).is_equal("Teller")
	room.hud.refresh()
	assert_str(room.hud.role_label.text).is_equal("Role: Teller")
	assert_bool(XPManager.is_loan_officer_unlocked).is_false()
	assert_bool(InterviewManager.is_on_probation).is_false()
	assert_int(InterviewManager.report_limit()).is_equal(ReportManager.REPORTS_FOR_TERMINATION)
	assert_bool(room.hud.probation_label.visible).is_false()
	assert_str(room.describe_shift_status()).is_equal("Off shift")
	# Saved straight away, like an interview hire, in slot 2 only.
	assert_int(SaveGame.current_slot).is_equal(2)
	assert_int(SaveGame.read_slot(2).status).is_equal(SaveGame.Status.OK)
	assert_int(SaveGame.read_slot(1).status).is_equal(SaveGame.Status.MISSING)
	assert_int(SaveGame.read_slot(3).status).is_equal(SaveGame.Status.MISSING)
	var career := SaveGame.read_slot(2).career
	assert_bool(SaveGame.dict_of(career, "interview")["is_on_probation"]).is_false()
	assert_int(SaveGame.int_of(SaveGame.dict_of(career, "score"), "total_score", -1)).is_equal(0)

func test_new_game_with_the_interview_on_goes_to_the_interview() -> void:
	use_interview_setting(true)
	var screen: StartScreen = await open_slots()
	var scene := await press_slot(screen, 3)
	assert_str(scene.scene_file_path).is_equal(INTERVIEW_SCENE)
	# The interview's hire will save into the slot chosen.
	assert_int(SaveGame.current_slot).is_equal(3)
	assert_str(SaveGame.path).is_equal(SaveGame.slot_path(3))
	assert_bool(SaveGame.exists()).is_false()

func test_each_slot_saves_and_loads_independently() -> void:
	ScoreManager.add_shift_score(11)
	save_in_slot(1)
	CareerReset.reset_all()
	ScoreManager.add_shift_score(22)
	XPManager.is_loan_officer_unlocked = true
	save_in_slot(2)
	CareerReset.reset_all()

	var screen: StartScreen = await open_slots()
	assert_str(screen.slot_buttons[0].text).contains("Slot 1 — Teller")
	assert_str(screen.slot_buttons[1].text).contains("Slot 2 — Loan Officer")
	assert_str(screen.slot_buttons[2].text).is_equal("Slot 3\nNew Game")
	var slot_1_text := slot_file_text(1)

	await press_slot(screen, 2)
	assert_int(SaveGame.current_slot).is_equal(2)
	assert_int(ScoreManager.total_score).is_equal(22)
	assert_bool(XPManager.is_loan_officer_unlocked).is_true()
	# Playing slot 2 saves to slot 2 only.
	ScoreManager.add_shift_score(5)
	room.save_career()
	assert_int(SaveGame.int_of(SaveGame.dict_of(SaveGame.read_slot(2).career, "score"), "total_score", -1)).is_equal(27)
	assert_str(slot_file_text(1)).is_equal(slot_1_text)
	assert_int(SaveGame.read_slot(3).status).is_equal(SaveGame.Status.MISSING)

	# And slot 1 still loads as it was.
	room.pause_menu.go_to_main_menu(false)
	var menu := await await_scene_change() as StartScreen
	menu.play_button.pressed.emit()
	await press_slot(menu, 1)
	assert_int(SaveGame.current_slot).is_equal(1)
	assert_int(ScoreManager.total_score).is_equal(11)
	assert_bool(XPManager.is_loan_officer_unlocked).is_false()

## Slot 1 holds a career with something in everything, and is played mid-
## shift; then, via the pause menu, slot 2 (a fresh career) is loaded: none
## of slot 1's career, nor its room's shift, may be left.
func test_loading_slot_2_after_slot_1_leaves_no_leftover_state() -> void:
	var fresh := fresh_career_without_clock()
	save_in_slot(2) # a fresh career
	build_full_career()
	# A day that hadn't ended (build_full_career() saves at its End of Day),
	# so the loaded room starts it at Opening instead of ending it.
	BusinessDay.stats_day = GameClock.day
	DayFlow.end_of_day_due = false
	save_in_slot(1)
	CareerReset.reset_all()

	var screen: StartScreen = await open_slots()
	await press_slot(screen, 1)
	assert_int(ScoreManager.total_score).is_equal(137)
	assert_bool(get_tree().paused).is_false()
	# Mid-shift: clocked in at Loan Desk 1 (this career has Teller Window 3
	# staffed, so the teller window isn't the player's), with customers in
	# the staff lines and the cover teller's.
	room._on_loan_officer_desk_interacted()
	room.loan_officer_screen.clock_in_button.pressed.emit()
	room.loan_officer_screen.close_button.pressed.emit()
	assert_bool(room.is_player_on_shift()).is_true()
	assert_array(XPManager._desks_on_shift).is_not_empty()

	# Esc -> Back to Main Menu -> (on shift: confirm) -> slot 2.
	room.pause_menu.open()
	room.pause_menu.main_menu_button.pressed.emit()
	room.pause_menu.confirm_button.pressed.emit()
	var menu := await await_scene_change() as StartScreen
	assert_object(menu).is_not_null()
	assert_int(SaveGame.current_slot).is_equal(0)
	menu.play_button.pressed.emit()
	await press_slot(menu, 2)

	assert_int(SaveGame.current_slot).is_equal(2)
	assert_nothing_left_over(fresh)
	# Slot 1 kept its last save (the shift was never saved).
	assert_int(SaveGame.int_of(SaveGame.dict_of(SaveGame.read_slot(1).career, "score"), "total_score", -1)).is_equal(137)

func test_a_new_game_after_another_slot_leaves_no_leftover_state() -> void:
	var fresh := fresh_career_without_clock()
	build_full_career()
	save_in_slot(1)
	CareerReset.reset_all()
	use_interview_setting(false)

	var screen: StartScreen = await open_slots()
	await press_slot(screen, 1)
	assert_int(ScoreManager.total_score).is_equal(137)
	room.pause_menu.go_to_main_menu(true)
	var menu := await await_scene_change() as StartScreen
	menu.play_button.pressed.emit()
	await press_slot(menu, 3)

	assert_int(SaveGame.current_slot).is_equal(3)
	assert_nothing_left_over(fresh)

# --- the old single save --------------------------------------------------------------

func test_the_old_single_save_moves_into_slot_1() -> void:
	ScoreManager.add_shift_score(64)
	XPManager.is_loan_officer_unlocked = true
	SaveGame.path = SaveGame.legacy_path()
	assert_bool(SaveGame.save()).is_true()
	var old_text := FileAccess.get_file_as_string(SaveGame.legacy_path())
	CareerReset.reset_all()

	var screen: StartScreen = await open_slots()
	assert_bool(FileAccess.file_exists(SaveGame.legacy_path())).is_false()
	assert_str(slot_file_text(1)).is_equal(old_text)
	assert_str(screen.slot_buttons[0].text).contains("Slot 1 — Loan Officer")
	assert_str(screen.slot_buttons[1].text).is_equal("Slot 2\nNew Game")
	assert_str(screen.slot_buttons[2].text).is_equal("Slot 3\nNew Game")
	await press_slot(screen, 1)
	assert_int(ScoreManager.total_score).is_equal(64)

	# Only once: with no old save left, nothing more happens.
	assert_bool(SaveGame.migrate_legacy_save()).is_false()

func test_the_old_single_save_never_overwrites_slot_1() -> void:
	ScoreManager.add_shift_score(1)
	save_in_slot(1)
	var slot_1_text := slot_file_text(1)
	ScoreManager.add_shift_score(1)
	SaveGame.path = SaveGame.legacy_path()
	assert_bool(SaveGame.save()).is_true()

	assert_bool(SaveGame.migrate_legacy_save()).is_false()
	assert_str(slot_file_text(1)).is_equal(slot_1_text)
	assert_bool(FileAccess.file_exists(SaveGame.legacy_path())).is_true()

# --- unreadable slots ------------------------------------------------------------------

func write_slot_text(slot: int, text: String) -> void:
	var file := FileAccess.open(SaveGame.slot_path(slot), FileAccess.WRITE)
	file.store_string(text)
	file.close()

func test_a_damaged_slot_offers_a_new_game_and_keeps_the_file() -> void:
	use_interview_setting(false)
	write_slot_text(2, "{\"format_version\": 1, \"career\": {\"score\": ")
	write_slot_text(3, JSON.stringify({"format_version": SaveGame.FORMAT_VERSION + 1, "career": {}}))
	var screen: StartScreen = await open_slots()
	assert_str(screen.slot_buttons[1].text).is_equal("Slot 2\nDamaged save (can't be loaded)")
	assert_str(screen.slot_buttons[2].text).is_equal("Slot 3\nSaved by another version of BankSim (can't be loaded)")

	screen.slot_buttons[2].pressed.emit()
	assert_bool(screen.message_panel.visible).is_true()
	assert_str(screen.message_label.text).is_equal(StartScreen.WRONG_VERSION_MESSAGE % 3)
	screen.message_back_button.pressed.emit()
	assert_bool(screen.slot_panel.visible).is_true()

	screen.slot_buttons[1].pressed.emit()
	assert_str(screen.message_label.text).is_equal(StartScreen.DAMAGED_MESSAGE % 2)
	screen.message_new_game_button.pressed.emit()
	var scene := await await_scene_change()
	assert_object(scene).is_instanceof(TellerRoom)
	assert_int(SaveGame.current_slot).is_equal(2)
	assert_bool(FileAccess.file_exists(SaveGame.slot_path(2) + ".bad")).is_true()
	assert_int(SaveGame.read_slot(2).status).is_equal(SaveGame.Status.OK)
	assert_int(SaveGame.read_slot(3).status).is_equal(SaveGame.Status.WRONG_VERSION)

# --- unreadable saves -------------------------------------------------------------

func test_unreadable_saves_are_reported() -> void:
	var cases := {
		"{not json": SaveGame.Status.CORRUPT,
		"": SaveGame.Status.CORRUPT,
		"[1, 2, 3]": SaveGame.Status.CORRUPT,
		"{\"career\": {}}": SaveGame.Status.CORRUPT,
		"{\"format_version\": \"1\", \"career\": {}}": SaveGame.Status.CORRUPT,
		"{\"format_version\": 1, \"career\": []}": SaveGame.Status.CORRUPT,
		"{\"format_version\": 4, \"career\": {}}": SaveGame.Status.WRONG_VERSION,
		"{\"format_version\": 3, \"career\": {}}": SaveGame.Status.OK,
		"{\"format_version\": 2, \"career\": {}}": SaveGame.Status.OK,
		"{\"format_version\": 0}": SaveGame.Status.WRONG_VERSION,
		"{\"format_version\": 1, \"career\": {}}": SaveGame.Status.OK,
	}
	for text: String in cases:
		write_save_text(text)
		assert_int(SaveGame.read().status).override_failure_message("read of %s" % text).is_equal(cases[text])
	SaveGame.delete()
	assert_int(SaveGame.read().status).is_equal(SaveGame.Status.MISSING)

func test_mistyped_values_load_as_new_game_defaults() -> void:
	CareerReset.reset_all()
	var fresh := without_loan_seed(SaveGame.capture())
	SaveGame.restore({
		"score": "lots",
		"reputation": {"reputation": "high"},
		"xp": [],
		"interview": null,
		"reports": {"reports": "none", "pending_mistakes": {"0": 5, "x": ["a"]}, "is_exempt": 1},
		"history": {"records": [1, "two", null]},
		"accounts": {"accounts": 3},
		"schedule": {"schedule": "everyone", "dismissed_staff": "all", "is_teller_window_3_open": "yes"},
		"staff_review": {"queue": {}, "staff_reports": {"Derek Voss": "bad"}, "staff_feedbacks": {"Nina Ortiz": "two"}},
		"hints": {"shown": ["ARRIVAL", 99, -1]},
	})
	# A save without onboarding (from before it existed) counts it as done,
	# and one without a saved role (from before role selection) is a Teller
	# whose Teller first day is done; everything else is a new game's.
	assert_bool(OnboardingManager.is_complete()).is_true()
	assert_int(PlayerShift.current_role).is_equal(PlayerShift.Role.TELLER)
	assert_bool(PlayerShift.is_first_day(PlayerShift.Role.TELLER)).is_false()
	var loaded := without_loan_seed(SaveGame.capture())
	for section: String in ["onboarding", "player_role"]:
		loaded.erase(section)
		fresh.erase(section)
	assert_dict(loaded).is_equal(fresh)

	# Inside a saved resource, a mistyped field keeps its default and the rest load.
	SaveGame.restore({"accounts": {"accounts": [{"customer_name": 7, "balance_cents": 500}, {"customer_name": "Rosa", "balance_cents": "x"}]}})
	assert_int(AccountManager.get_accounts().size()).is_equal(2)
	assert_str(AccountManager.get_accounts()[0].customer_name).is_equal("")
	assert_int(AccountManager.get_accounts()[0].balance_cents).is_equal(500)
	assert_str(AccountManager.get_accounts()[1].customer_name).is_equal("Rosa")
	assert_int(AccountManager.get_accounts()[1].balance_cents).is_equal(0)

	# An unknown desk or staff member in a schedule leaves that desk unassigned
	# (a current save: an older one also fills Loan Desks 2 and 3).
	SaveGame.restore({"schedule": {"slots_version": ScheduleManager.SLOTS_VERSION, "schedule": {ScheduleManager.SLOT_TELLER_WINDOW_1: 42, "Nowhere": "Derek Voss", ScheduleManager.SLOT_LOAN_DESK_1: "Nobody"}}})
	assert_dict(ScheduleManager.schedule).is_empty()

# --- deleting the save --------------------------------------------------------------

## With the interview on (the off case, game over to the start screen, is in
## reports_test.gd; the save is deleted the same way).
func test_termination_deletes_the_save() -> void:
	use_interview_setting(true)
	assert_bool(SaveGame.save()).is_true()
	for i in ReportManager.MISTAKES_PER_REPORT * ReportManager.REPORTS_FOR_TERMINATION:
		ReportManager.record_mistake(DecisionRecord.Role.TELLER, "Customer %d" % i)
		acknowledge_letters()
	assert_bool(ReportManager.is_terminated).is_true()
	assert_str(letters.action_button.text).is_equal("Apply for a new job")
	# Deleted as soon as the letter comes up, and never saved again.
	assert_bool(SaveGame.exists()).is_false()
	assert_bool(SaveGame.save()).is_false()
	assert_bool(SaveGame.exists()).is_false()

	# "Apply for a new job" deletes it too (here, one written behind its back).
	write_save_text("{}")
	letters.action_button.pressed.emit()
	assert_bool(SaveGame.exists()).is_false()
	var scene := await await_scene_change()
	assert_str(scene.scene_file_path).is_equal(INTERVIEW_SCENE)

## With the interview off: fired while playing slot 2, the letter clears
## slot 2 only; its button wipes the career and lands on the slot screen,
## where slot 2 offers New Game and slots 1 and 3 are exactly as they were.
## Starting slot 2 again begins a career with nothing of the fired one.
func test_firing_in_slot_2_clears_only_slot_2() -> void:
	use_interview_setting(false)
	var fresh := fresh_career_without_clock()
	ScoreManager.add_shift_score(11)
	save_in_slot(1)
	CareerReset.reset_all()
	ScoreManager.add_shift_score(33)
	XPManager.is_loan_officer_unlocked = true
	save_in_slot(3)
	CareerReset.reset_all()
	var slot_1_text := slot_file_text(1)
	var slot_3_text := slot_file_text(3)

	# Play slot 2: a career with progress, saved, then fired.
	var screen: StartScreen = await open_slots()
	await press_slot(screen, 2)
	letters = room.get_node("UI/DisciplineLetterScreen")
	ScoreManager.add_shift_score(77)
	room.save_career()
	assert_int(SaveGame.read_slot(2).status).is_equal(SaveGame.Status.OK)
	for i in ReportManager.MISTAKES_PER_REPORT * ReportManager.REPORTS_FOR_TERMINATION:
		ReportManager.record_mistake(DecisionRecord.Role.TELLER, "Customer %d" % i)
		acknowledge_letters()
	assert_bool(ReportManager.is_terminated).is_true()
	assert_str(letters.title_label.text).is_equal("Notice of Termination")
	assert_str(letters.action_button.text).is_equal(DisciplineLetterScreen.GAME_OVER_BUTTON_TEXT)
	# Cleared as soon as the letter is up (quitting here can't undo it), and
	# only slot 2.
	assert_int(SaveGame.read_slot(2).status).is_equal(SaveGame.Status.MISSING)
	assert_str(slot_file_text(1)).is_equal(slot_1_text)
	assert_str(slot_file_text(3)).is_equal(slot_3_text)

	letters.action_button.pressed.emit()
	var menu := await await_scene_change() as StartScreen
	assert_object(menu).is_not_null()
	assert_bool(menu.slot_panel.visible).is_true()
	assert_str(menu.slot_buttons[1].text).is_equal("Slot 2\nNew Game")
	assert_str(menu.slot_buttons[0].text).contains("Slot 1 — Teller")
	assert_str(menu.slot_buttons[2].text).contains("Slot 3 — Loan Officer")
	assert_str(slot_file_text(1)).is_equal(slot_1_text)
	assert_str(slot_file_text(3)).is_equal(slot_3_text)
	assert_int(SaveGame.read_slot(2).status).is_equal(SaveGame.Status.MISSING)
	assert_int(SaveGame.current_slot).is_equal(0)
	assert_bool(ReportManager.is_terminated).is_false()
	assert_int(ScoreManager.total_score).is_equal(0)

	# A new career in slot 2 starts clean.
	await press_slot(menu, 2)
	assert_int(SaveGame.current_slot).is_equal(2)
	assert_nothing_left_over(fresh)
	assert_str(slot_file_text(1)).is_equal(slot_1_text)
	assert_str(slot_file_text(3)).is_equal(slot_3_text)

## The slot screen's Delete: only on filled slots, asks first (Cancel keeps
## the save), and deletes slot 2 only: slots 1 and 3 stay exactly as they were.
func test_deleting_slot_2_leaves_slots_1_and_3_untouched() -> void:
	for slot in range(1, SaveGame.SLOT_COUNT + 1):
		CareerReset.reset_all()
		ScoreManager.add_shift_score(slot * 10)
		save_in_slot(slot)
	var slot_1_text := slot_file_text(1)
	var slot_3_text := slot_file_text(3)

	var screen: StartScreen = await open_slots()
	for button in screen.delete_buttons:
		assert_bool(button.visible).is_true()

	# Cancel keeps it.
	screen.delete_buttons[1].pressed.emit()
	assert_bool(screen.delete_panel.visible).is_true()
	assert_str((screen.get_node("DeletePanel/VBox/DeleteLabel") as Label).text).is_equal("Delete this save? This cannot be undone.")
	screen.cancel_delete_button.pressed.emit()
	assert_bool(screen.slot_panel.visible).is_true()
	assert_int(SaveGame.read_slot(2).status).is_equal(SaveGame.Status.OK)

	# Delete removes slot 2 only.
	screen.delete_buttons[1].pressed.emit()
	screen.confirm_delete_button.pressed.emit()
	assert_bool(screen.slot_panel.visible).is_true()
	assert_int(SaveGame.read_slot(2).status).is_equal(SaveGame.Status.MISSING)
	assert_str(screen.slot_buttons[1].text).is_equal("Slot 2\nNew Game")
	assert_bool(screen.delete_buttons[1].visible).is_false()
	assert_str(slot_file_text(1)).is_equal(slot_1_text)
	assert_str(slot_file_text(3)).is_equal(slot_3_text)
	assert_bool(screen.delete_buttons[0].visible).is_true()
	assert_bool(screen.delete_buttons[2].visible).is_true()
	assert_int(SaveGame.current_slot).is_equal(0)
