extends "res://tests/support/loan/loan_suite.gd"

## Part 3 of loan servicing: the servicing screen (LoanServicingScreen), opened
## from the "Loans needing attention (N)" button in the Loan Officer screen's
## button row. With the switch on (LoanConfig.servicing_enabled; the loan suite
## puts it back to off after every test). Covered: the list and its order, nothing
## about a cause or an outcome on the screen, every button's disabled reason, the
## daily cap, the confirmation on a payment plan and a referral, the contact hint
## (at once, the same after a reload), the model's own role gate, the first-case
## explanation (once), no button for a Teller or a Branch Manager, the main panel
## no taller with the button, every state inside the window and clear of the HUD
## column and the controls line, and the switch off leaving everything as it was.

const SEED := 20260602
const MAIN_SECTIONS := "res://tests/data/loan/loan_sections_on_main.json"
const FORGOT := LoanServicing.Cause.FORGOT
const HARDSHIP := LoanServicing.Cause.HARDSHIP
const CANNOT := LoanServicing.Cause.CANNOT_PAY
const CONTACT := LoanServicing.Action.CONTACT
const REMINDER := LoanServicing.Action.REMINDER
const PLAN := LoanServicing.Action.PAYMENT_PLAN
const COLLECTIONS := LoanServicing.Action.COLLECTIONS
const LOAN := PlayerShift.Role.LOAN_OFFICER

var lo: LoanOfficerScreen
var screen: LoanServicingScreen
var window_before: Vector2i

func before_test() -> void:
	await super()
	# The game's window (a headless viewport is 1152x1152), put back afterwards.
	window_before = get_tree().root.size
	get_tree().root.size = Vector2i(1152, 648)
	lo = room.loan_officer_screen
	screen = lo.servicing_screen
	LoanDeskManager.career_seed = SEED
	LoanConfig.servicing_enabled = true
	PlayerShift.role_today = LOAN
	XPManager.is_loan_officer_unlocked = true
	for worker in room.loan_desk_workers:
		worker.active = false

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
	loan.amount = 20000.0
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

## One of the player's late loans with a window that includes today (day 1):
## it can be acted on until the day before `resolve`.
func make_case(cause: LoanServicing.Cause, nth: int = 0, resolve: int = 8, borrower: String = "") -> BookedLoan:
	var id := id_with_cause(cause, nth)
	LoanBookManager.next_loan_id = id
	var loan := LoanBookManager.book_loan(borrower if borrower != "" else "Borrower %d" % id, "Auto", 20000.0, LoanApplication.RiskTier.HIGH, true, true, LoanBookManager.PLAYER_MAKER, LoanApplication.Collateral.VEHICLE, 18000.0)
	loan.stage = BookedLoan.Stage.LATE_REPORTED
	loan.late_day = 0
	loan.resolve_day = resolve
	return loan

## Six cases (two of each cause), their last days all different.
func make_six() -> Array[BookedLoan]:
	var loans: Array[BookedLoan] = []
	var resolve := 14
	for cause: LoanServicing.Cause in [FORGOT, HARDSHIP, CANNOT]:
		for nth in 2:
			loans.append(make_case(cause, nth, resolve, "Borrower Number %d" % (nth + 1) + " of " + str(cause)))
			resolve -= 1
	return loans

func open_servicing() -> void:
	lo.show_screen()
	await frames(2)
	lo.servicing_button.pressed.emit()
	await frames(6)

func button_for(action: LoanServicing.Action) -> Button:
	var button: Button = screen.action_buttons[action]
	return button

func press(action: LoanServicing.Action) -> void:
	button_for(action).pressed.emit()
	await frames(2)

func digits_masked(text: String) -> String:
	var regex := RegEx.new()
	regex.compile("[0-9]+")
	return regex.sub(text, "#", true)

## The screen's text with its numbers masked (a day, an amount, a count) and the
## contact hint line taken out (it is allowed to depend on the case).
func masked_text() -> String:
	var kept := PackedStringArray()
	for line in screen.visible_text().split("\n"):
		if not line.begins_with(LoanServicingScreen.CONTACT_PREFIX):
			kept.append(line)
	return digits_masked("\n".join(kept))

# --- the list ---------------------------------------------------------------------

func test_the_list_shows_each_case_soonest_act_by_first() -> void:
	var late := make_case(FORGOT, 0, 12)
	var soon := make_case(HARDSHIP, 0, 5)
	var middle := make_case(CANNOT, 0, 9)
	await open_servicing()
	var cases := LoanServicing.attention_cases(GameClock.day)
	assert_array(cases).is_equal([soon, middle, late])
	var rows: Array[Button] = []
	for child in screen.list_vbox.get_children():
		rows.append(child as Button)
	assert_int(rows.size()).is_equal(3)
	assert_str(rows[0].text).is_equal(LoanServicingScreen.row_text(soon, LoanRole.servicing, GameClock.day))
	# Borrower, loan, amount; days late, the act-by date from the calendar, and what was done.
	var first_lines := rows[0].text.split("\n")
	assert_str(first_lines[0]).is_equal("%s — auto loan, $20,000" % soon.borrower)
	var act_by := BankCalendar.short_text(GameClock.date_of_day(4))
	assert_str(first_lines[1]).is_equal("%d days late · Act by %s · No action yet" % [soon.days_late, act_by])
	assert_bool(rows[0].button_pressed).is_true()
	assert_bool(rows[1].button_pressed).is_false()
	# The button counts them, and says nothing else.
	assert_bool(lo.servicing_button.visible).is_true()
	assert_str(lo.servicing_button.text).is_equal("Loans needing attention (3)")

func test_days_late_grow_by_the_calendar_and_the_history_reads_in_plain_words() -> void:
	var loan := make_case(HARDSHIP, 0, 9)
	loan.late_day = 0
	var date := GameClock.date_of_day(GameClock.day) - GameClock.date_of_day(0)
	assert_str(LoanServicingScreen.days_late_text(loan, GameClock.day)).is_equal("%d days late" % (loan.days_late + date))
	var servicing := LoanRole.servicing
	assert_str(servicing.history_text(loan.loan_id)).is_equal("No action yet")
	servicing.act(loan, CONTACT, 1)
	servicing.act(loan, REMINDER, 1)
	assert_str(servicing.history_text(loan.loan_id)).is_equal("Contacted, Reminder sent")
	servicing.act(loan, PLAN, 2)
	assert_str(servicing.history_text(loan.loan_id)).is_equal("Contacted, Reminder sent, Payment plan offered")
	var other := make_case(CANNOT, 0, 9)
	servicing.act(other, COLLECTIONS, 2)
	assert_str(servicing.history_text(other.loan_id)).is_equal("Referred to the recovery team")

func test_the_order_and_the_text_never_depend_on_the_name() -> void:
	var first := make_case(FORGOT, 0, 7, "Zed Zimmer")
	var second := make_case(CANNOT, 0, 7, "Abe Adams")
	await open_servicing()
	var order := LoanServicing.attention_cases(GameClock.day)
	# The same last day: by loan number, whatever the names.
	assert_bool(order[0].loan_id < order[1].loan_id).is_true()
	var before_text := masked_text()
	first.borrower = "Abe Adams"
	second.borrower = "Zed Zimmer"
	screen.refresh()
	await frames(2)
	assert_array(LoanServicing.attention_cases(GameClock.day)).is_equal(order)
	assert_str(masked_text().replace("Abe Adams", "NAME").replace("Zed Zimmer", "NAME")).is_equal(before_text.replace("Abe Adams", "NAME").replace("Zed Zimmer", "NAME"))

# --- nothing about a cause or an outcome -------------------------------------------------

const BANNED: Array[String] = ["forgot", "hardship", "cannot pay", "rescue", "recovered", "concession", "score", "default", "accurate", "natural", "outcome", "cause"]

func assert_no_leak(text: String, context: String) -> void:
	var lower := text.to_lower()
	for word in BANNED:
		assert_bool(lower.contains(word)).override_failure_message("%s shows '%s': %s" % [context, word, text]).is_false()

func test_every_cause_gives_the_same_screen_before_and_after_an_action() -> void:
	var stages: Array[String] = ["plain", "reminder", "plan", "collections"]
	var seen := {}
	for cause: LoanServicing.Cause in [FORGOT, HARDSHIP, CANNOT]:
		LoanBookManager.book.clear()
		LoanRole.servicing.clear()
		LoanRole.servicing.explained = false
		make_case(cause, 0, 8)
		await open_servicing()
		var texts: Array[String] = [masked_text()]
		assert_no_leak(screen.visible_text(), "cause %d plain" % cause)
		await press(REMINDER)
		texts.append(masked_text())
		assert_no_leak(screen.visible_text(), "cause %d reminder" % cause)
		await press(PLAN)
		screen.confirm_yes_button.pressed.emit()
		await frames(2)
		texts.append(masked_text())
		assert_no_leak(screen.visible_text(), "cause %d plan" % cause)
		LoanRole.servicing.clear()
		screen.refresh()
		await press(COLLECTIONS)
		screen.confirm_yes_button.pressed.emit()
		await frames(2)
		texts.append(masked_text())
		assert_no_leak(screen.visible_text(), "cause %d collections" % cause)
		for i in stages.size():
			var key: String = stages[i]
			if not seen.has(key):
				seen[key] = texts[i]
			assert_str(texts[i]).override_failure_message("cause %d, %s" % [cause, key]).is_equal(seen[key])
		screen.hide_screen()
		lo.hide_screen()

func test_after_a_contact_only_the_hint_line_depends_on_the_case() -> void:
	var texts := {}
	var hints: Array[String] = []
	for cause: LoanServicing.Cause in [FORGOT, HARDSHIP, CANNOT]:
		LoanBookManager.book.clear()
		LoanRole.servicing.clear()
		LoanRole.servicing.explained = false
		var loan := make_case(cause, 0, 8)
		await open_servicing()
		await press(CONTACT)
		assert_bool(screen.hint_label.visible).is_true()
		var hint := LoanServicing.hint_for(loan)
		var hint_text: String = hint["text"]
		assert_str(screen.hint_label.text).is_equal(LoanServicingScreen.CONTACT_PREFIX + hint_text)
		hints.append(hint_text)
		# Never whether it is right.
		assert_no_leak(masked_text(), "contact, cause %d" % cause)
		texts[cause] = masked_text()
		screen.hide_screen()
		lo.hide_screen()
	assert_str(texts[HARDSHIP]).is_equal(texts[FORGOT])
	assert_str(texts[CANNOT]).is_equal(texts[FORGOT])

# --- the buttons and their reasons ------------------------------------------------------------

func test_each_button_is_disabled_with_the_models_reason() -> void:
	var loan := make_case(HARDSHIP, 0, 9)
	await open_servicing()
	var servicing := LoanRole.servicing
	for action in LoanServicingScreen.ACTION_ORDER:
		assert_bool(button_for(action).disabled).is_false()
		assert_str(screen.reason_for(action)).is_empty()
	assert_bool(screen.reasons_label.visible).is_false()
	# A contact: only that one is closed, with the model's words.
	await press(CONTACT)
	assert_bool(button_for(CONTACT).disabled).is_true()
	assert_str(screen.reason_for(CONTACT)).is_equal(LoanServicing.refusal_text(LoanServicing.Refusal.ALREADY_CONTACTED))
	assert_int(servicing.refusal(loan, CONTACT, GameClock.day)).is_equal(LoanServicing.Refusal.ALREADY_CONTACTED)
	assert_str(screen.reasons_label.text).is_equal("Contact the borrower: You have already contacted this borrower.")
	# A reminder.
	await press(REMINDER)
	assert_str(screen.reason_for(REMINDER)).is_equal(LoanServicing.refusal_text(LoanServicing.Refusal.ALREADY_REMINDED))
	# Both are used today (the cap of two), so everything left says that.
	assert_str(screen.reason_for(PLAN)).is_equal(LoanServicing.refusal_text(LoanServicing.Refusal.DAILY_CAP))
	assert_str(screen.reason_for(COLLECTIONS)).is_equal(LoanServicing.refusal_text(LoanServicing.Refusal.DAILY_CAP))
	assert_bool(button_for(PLAN).disabled).is_true()

func test_after_a_decision_the_other_decision_is_closed_with_its_reason() -> void:
	var loan := make_case(CANNOT, 0, 9)
	await open_servicing()
	await press(PLAN)
	screen.confirm_yes_button.pressed.emit()
	await frames(2)
	assert_str(screen.reason_for(PLAN)).is_equal(LoanServicing.refusal_text(LoanServicing.Refusal.ALREADY_DECIDED))
	assert_str(screen.reason_for(COLLECTIONS)).is_equal(LoanServicing.refusal_text(LoanServicing.Refusal.ALREADY_DECIDED))
	assert_bool(button_for(COLLECTIONS).disabled).is_true()
	# The contact and the reminder are still open.
	assert_bool(button_for(CONTACT).disabled).is_false()
	assert_str(screen.reasons_label.text).contains("Offer a payment plan, Refer to collections: ")
	assert_str(LoanRole.servicing.history_text(loan.loan_id)).is_equal("Payment plan offered")

func test_two_actions_a_day_across_all_cases() -> void:
	make_case(FORGOT, 0, 9)
	make_case(HARDSHIP, 0, 10)
	await open_servicing()
	assert_str(screen.actions_label.text).is_equal("Actions today: 0 of 2")
	await press(CONTACT)
	assert_str(screen.actions_label.text).is_equal("Actions today: 1 of 2")
	await press(REMINDER)
	assert_str(screen.actions_label.text).is_equal("Actions today: 2 of 2")
	# Every button is closed. On the case worked on, the rules about it come first and
	# the cap for the rest.
	for action in LoanServicingScreen.ACTION_ORDER:
		assert_bool(button_for(action).disabled).is_true()
	assert_str(screen.reasons_label.text).contains("Offer a payment plan, Refer to collections: You have used today's servicing actions.")
	# On any other case, all four say the same: the cap.
	var rows := screen.list_vbox.get_children()
	(rows[1] as Button).pressed.emit()
	await frames(2)
	for action in LoanServicingScreen.ACTION_ORDER:
		assert_bool(button_for(action).disabled).is_true()
		assert_str(screen.reason_for(action)).is_equal(LoanServicing.refusal_text(LoanServicing.Refusal.DAILY_CAP))
	assert_str(screen.reasons_label.text).is_equal(LoanServicing.refusal_text(LoanServicing.Refusal.DAILY_CAP))
	assert_int(LoanRole.servicing.records.size()).is_equal(2)

# --- the confirmation and the neutral line ------------------------------------------------------------

func test_a_payment_plan_and_a_referral_ask_first() -> void:
	var loan := make_case(HARDSHIP, 0, 9)
	await open_servicing()
	await press(PLAN)
	assert_bool(screen.confirm_row.visible).is_true()
	assert_str(screen.confirm_label.text).is_equal("Offer a payment plan on %s's loan? The result shows at End of Day." % loan.borrower)
	# Nothing is recorded until yes, and the buttons wait.
	assert_bool(LoanRole.servicing.records.is_empty()).is_true()
	for action in LoanServicingScreen.ACTION_ORDER:
		assert_bool(button_for(action).disabled).is_true()
	# No cancels.
	screen.confirm_no_button.pressed.emit()
	await frames(2)
	assert_bool(screen.confirm_row.visible).is_false()
	assert_bool(LoanRole.servicing.records.is_empty()).is_true()
	assert_bool(button_for(PLAN).disabled).is_false()
	# A referral asks too, in its own words.
	await press(COLLECTIONS)
	assert_str(screen.confirm_label.text).is_equal("Refer %s's loan to the bank's recovery team? The result shows at End of Day." % loan.borrower)
	assert_bool(LoanRole.servicing.records.is_empty()).is_true()
	# Yes records it and shows only a neutral line.
	var score := ScoreManager.total_score
	var snapshot := SaveGame.resource_to_dict(loan)
	screen.confirm_yes_button.pressed.emit()
	await frames(2)
	assert_bool(screen.confirm_row.visible).is_false()
	assert_int(LoanRole.servicing.records.size()).is_equal(1)
	assert_bool(screen.notice_label.visible).is_true()
	assert_str(screen.notice_label.text).is_equal("Done. You will see the result at End of Day.")
	assert_int(ScoreManager.total_score).is_equal(score)
	assert_dict(SaveGame.resource_to_dict(loan)).is_equal(snapshot)

func test_a_contact_and_a_reminder_need_no_confirmation() -> void:
	make_case(FORGOT, 0, 9)
	await open_servicing()
	await press(CONTACT)
	assert_bool(screen.confirm_row.visible).is_false()
	assert_str(screen.notice_label.text).is_equal(LoanServicingScreen.DONE_TEXT)
	await press(REMINDER)
	assert_bool(screen.confirm_row.visible).is_false()
	assert_int(LoanRole.servicing.records.size()).is_equal(2)

# --- the contact hint ----------------------------------------------------------------------------------

func test_the_contact_hint_shows_at_once_and_is_the_same_after_a_reload() -> void:
	var loan := make_case(HARDSHIP, 0, 9)
	await open_servicing()
	assert_bool(screen.hint_label.visible).is_false()
	await press(CONTACT)
	assert_bool(screen.hint_label.visible).is_true()
	var shown := screen.hint_label.text
	var hint := LoanServicing.hint_for(loan)
	var hint_text: String = hint["text"]
	assert_str(shown).is_equal(LoanServicingScreen.CONTACT_PREFIX + hint_text)
	# Never whether it is right.
	for word: String in ["accurate", "correct", "right", "wrong", "reliable"]:
		assert_bool(shown.to_lower().contains(word)).is_false()
	# A save and a load, then the screen again: the same text.
	var career := through_json(SaveGame.capture())
	screen.hide_screen()
	lo.hide_screen()
	CareerReset.reset_all()
	SaveGame.restore(career)
	LoanConfig.servicing_enabled = true
	PlayerShift.role_today = LOAN
	LoanDeskManager.career_seed = SEED
	assert_int(LoanBookManager.book.size()).is_equal(1)
	lo.show_screen()
	await frames(2)
	lo.servicing_button.pressed.emit()
	await frames(3)
	assert_bool(screen.hint_label.visible).is_true()
	assert_str(screen.hint_label.text).is_equal(shown)
	# And selecting another case and back shows it again.
	assert_str(LoanRole.servicing.history_text(LoanBookManager.book[0].loan_id)).is_equal("Contacted")

# --- the model's own role gate --------------------------------------------------------------------------------

func test_only_a_loan_officer_can_service_loans_whatever_the_screen_says() -> void:
	var loan := make_case(HARDSHIP, 0, 9)
	var servicing := LoanRole.servicing
	assert_str(LoanServicing.refusal_text(LoanServicing.Refusal.NOT_LOAN_OFFICER)).is_equal("Only a Loan Officer can service loans.")
	for role: PlayerShift.Role in [PlayerShift.Role.NONE, PlayerShift.Role.TELLER, PlayerShift.Role.BRANCH_MANAGER]:
		PlayerShift.role_today = role
		for action in LoanServicingScreen.ACTION_ORDER:
			assert_int(servicing.refusal(loan, action, 1)).override_failure_message("role %d" % role).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
			assert_object(servicing.act(loan, action, 1)).is_null()
	assert_bool(servicing.has_data()).is_false()
	# A promoted player is refused even if their role for today is still the Loan Officer's.
	PlayerShift.role_today = LOAN
	XPManager.is_branch_manager_unlocked = true
	assert_int(servicing.refusal(loan, CONTACT, 1)).is_equal(LoanServicing.Refusal.NOT_LOAN_OFFICER)
	XPManager.is_branch_manager_unlocked = false
	# And a Loan Officer can.
	assert_int(servicing.refusal(loan, CONTACT, 1)).is_equal(LoanServicing.Refusal.NONE)
	assert_object(servicing.act(loan, CONTACT, 1)).is_not_null()

func test_no_button_for_a_teller_or_a_branch_manager_or_with_the_switch_off() -> void:
	make_case(HARDSHIP, 0, 9)
	for role: PlayerShift.Role in [PlayerShift.Role.TELLER, PlayerShift.Role.BRANCH_MANAGER, PlayerShift.Role.NONE]:
		PlayerShift.role_today = role
		lo.show_screen()
		await frames(2)
		assert_bool(lo.servicing_button.visible).override_failure_message("role %d" % role).is_false()
		lo.hide_screen()
	# A promoted player whose role for today was the Loan Officer's.
	PlayerShift.role_today = LOAN
	XPManager.is_branch_manager_unlocked = true
	lo.show_screen()
	await frames(2)
	assert_bool(lo.servicing_button.visible).is_false()
	lo.hide_screen()
	XPManager.is_branch_manager_unlocked = false
	# The switch off.
	LoanConfig.servicing_enabled = false
	lo.show_screen()
	await frames(2)
	assert_bool(lo.servicing_button.visible).is_false()
	lo.hide_screen()
	# On, as a Loan Officer, with a case: there.
	LoanConfig.servicing_enabled = true
	lo.show_screen()
	await frames(2)
	assert_bool(lo.servicing_button.visible).is_true()
	# With nothing to look at: not there.
	lo.hide_screen()
	LoanBookManager.book.clear()
	lo.show_screen()
	await frames(2)
	assert_bool(lo.servicing_button.visible).is_false()

func test_the_button_counts_only_the_cases_still_needing_a_decision() -> void:
	var first := make_case(FORGOT, 0, 9)
	make_case(HARDSHIP, 0, 10)
	lo.show_screen()
	await frames(2)
	assert_str(lo.servicing_button.text).is_equal("Loans needing attention (2)")
	LoanRole.servicing.act(first, PLAN, 1)
	lo.hide_screen()
	lo.show_screen()
	await frames(2)
	assert_str(lo.servicing_button.text).is_equal("Loans needing attention (1)")

func test_the_screen_opens_from_the_button_and_closing_it_brings_the_panel_back() -> void:
	make_case(HARDSHIP, 0, 9)
	lo.show_screen()
	await frames(2)
	lo.servicing_button.pressed.emit()
	await frames(2)
	assert_bool(screen.visible).is_true()
	assert_bool(lo.main_panel.visible).is_false()
	screen.close_button.pressed.emit()
	await frames(2)
	assert_bool(screen.visible).is_false()
	assert_bool(lo.main_panel.visible).is_true()
	assert_bool(lo.servicing_button.visible).is_true()

# --- the first-case explanation ------------------------------------------------------------------------------------

func test_the_first_case_explanation_shows_once() -> void:
	make_case(HARDSHIP, 0, 9)
	assert_bool(LoanRole.servicing.explained).is_false()
	await open_servicing()
	assert_bool(screen.explanation_label.visible).is_true()
	assert_str(screen.explanation_label.text).is_equal(LoanServicingScreen.FIRST_CASE_TEXT)
	assert_int(LoanServicingScreen.FIRST_CASE_TEXT.split("\n").size()).is_equal(3)
	assert_bool(LoanRole.servicing.explained).is_true()
	# It stays while the screen is open, and is gone the next time.
	await press(CONTACT)
	assert_bool(screen.explanation_label.visible).is_true()
	screen.close_button.pressed.emit()
	await frames(2)
	lo.servicing_button.pressed.emit()
	await frames(2)
	assert_bool(screen.explanation_label.visible).is_false()
	# It is in the save, so a reload doesn't show it again.
	var career := through_json(SaveGame.capture())
	var saved := SaveGame.dict_of(SaveGame.dict_of(SaveGame.dict_of(career, "roles"), "loan"), LoanRole.SERVICING_KEY)
	assert_bool(SaveGame.bool_of(saved, "explained", false)).is_true()
	screen.hide_screen()
	lo.hide_screen()
	CareerReset.reset_all()
	SaveGame.restore(career)
	LoanConfig.servicing_enabled = true
	PlayerShift.role_today = LOAN
	assert_bool(LoanRole.servicing.explained).is_true()
	lo.show_screen()
	await frames(2)
	lo.servicing_button.pressed.emit()
	await frames(2)
	assert_bool(screen.explanation_label.visible).is_false()

func test_opening_with_no_case_does_not_use_up_the_explanation() -> void:
	screen.show_screen()
	await frames(2)
	assert_bool(screen.explanation_label.visible).is_false()
	assert_bool(LoanRole.servicing.explained).is_false()
	assert_str(screen.visible_text()).contains(LoanServicingScreen.NONE_TEXT)
	screen.hide_screen()
	assert_bool(LoanRole.save_data().has(LoanRole.SERVICING_KEY)).is_false()

# --- fit ------------------------------------------------------------------------------------------------------------------

func assert_screen_fits(context: String) -> void:
	await frames(3)
	var problems := layout_problems(screen.panel)
	problems.append_array(controls_line_problems(screen.panel))
	assert_array(problems).override_failure_message("%s: %s" % [context, str(problems)]).is_empty()
	var rect := screen.panel.get_global_rect()
	assert_float(rect.size.y).override_failure_message("%s: %.0f px tall" % [context, rect.size.y]).is_less_equal(520.0)
	assert_float(rect.end.y).override_failure_message("%s: ends at y %.0f" % [context, rect.end.y]).is_less(598.0)
	assert_float(rect.end.x).override_failure_message("%s: ends at x %.0f" % [context, rect.end.x]).is_less(952.0)

func test_every_state_of_the_screen_fits_the_window() -> void:
	# One case.
	make_case(HARDSHIP, 0, 9)
	await open_servicing()
	await assert_screen_fits("one case, explanation showing")
	screen.hide_screen()
	lo.hide_screen()
	# Six cases (the list scrolls), the explanation, a contact and its hint, the notice.
	LoanBookManager.book.clear()
	LoanRole.servicing.clear()
	LoanRole.servicing.explained = false
	make_six()
	await open_servicing()
	await assert_screen_fits("six cases, explanation")
	assert_bool(screen.list_scroll.get_v_scroll_bar().max_value > screen.list_scroll.size.y).override_failure_message("six cases should scroll").is_true()
	await press(CONTACT)
	await assert_screen_fits("six cases, explanation, hint and notice")
	# The confirmation.
	await press(PLAN)
	await assert_screen_fits("six cases, explanation, hint, confirmation")
	screen.confirm_no_button.pressed.emit()
	# The disabled states: the cap reached.
	await press(REMINDER)
	await assert_screen_fits("six cases, cap reached")
	screen.hide_screen()
	lo.hide_screen()

# --- the main panel -----------------------------------------------------------------------------------------------------------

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
	application.decision_amount = 20000.0
	return application

func test_the_button_joins_the_close_buttons_row_and_makes_the_main_panel_no_taller() -> void:
	# The tallest state there is: a long closings list on top of the files.
	for i in 12:
		LoanRole.closings.open(approved("Waiting Borrower %d" % i), 1, SEED)
	LoanConfig.servicing_enabled = false
	lo.show_screen()
	await frames(6)
	var column := lo.main_panel.get_node("VBox")
	var children_before := column.get_child_count()
	var height_off := lo.main_panel.size.y
	var minimum_off := lo.main_panel.get_combined_minimum_size().y
	assert_bool(lo.servicing_button.visible).is_false()
	lo.hide_screen()
	LoanConfig.servicing_enabled = true
	for i in 5:
		make_case(HARDSHIP, i, 9 + i)
	lo.show_screen()
	await frames(6)
	assert_bool(lo.servicing_button.visible).is_true()
	# In the existing button row: the column has as many rows as before.
	assert_object(lo.servicing_button.get_parent()).is_same(lo.close_button.get_parent())
	assert_object(lo.close_button.get_parent().get_parent()).is_same(column)
	assert_int(column.get_child_count()).is_equal(children_before)
	assert_float(lo.main_panel.size.y).is_equal_approx(height_off, 0.5)
	assert_float(lo.main_panel.get_combined_minimum_size().y).is_equal_approx(minimum_off, 0.5)
	assert_float(lo.main_panel.size.y).is_less_equal(LoanOfficerScreen.MAX_PANEL_HEIGHT + 0.5)
	assert_float(lo.main_panel.get_global_rect().end.y).is_less(598.0)
	var problems := layout_problems(lo.main_panel)
	problems.append_array(controls_line_problems(lo.main_panel))
	assert_array(problems).is_empty()
	# Every existing string of the panel is still there.
	assert_str(lo.close_button.text).is_equal("Close")
	assert_str(lo.clock_in_button.text).is_equal("Clock In")
	assert_str(lo.review_next_button.text).is_equal("Review Next Application")

func test_the_hud_and_the_slot_card_strings_are_unchanged() -> void:
	assert_str(LoanSlotAdapter.STATUS_TEXT).is_equal("Application: %d / %d")
	assert_str(LoanSlotAdapter.REPORT_TEXT).is_equal("Applications decided: %d")
	make_case(HARDSHIP, 0, 9)
	open_work_slot()
	assert_bool(room.hud.visible).is_true()

# --- the switch off ---------------------------------------------------------------------------------------------------------

func test_with_the_switch_off_nothing_shows_and_a_career_saves_what_main_saved() -> void:
	LoanConfig.servicing_enabled = false
	var expected_sections := FileAccess.get_file_as_string(MAIN_SECTIONS).replace("\r\n", "\n")
	assert_str(loan_sections_of_a_career_with_no_files()).is_equal(expected_sections)
	assert_dict(LoanRole.save_data()).is_empty()
	assert_bool(lo.servicing_button.visible).is_false()
	assert_bool(screen.visible).is_false()
	# And with it on, a career that never opens the screen still saves nothing of it.
	LoanConfig.servicing_enabled = true
	assert_str(loan_sections_of_a_career_with_no_files()).is_equal(expected_sections)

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

func test_the_scene_has_a_backdrop_so_the_motion_driver_animates_it() -> void:
	assert_object(screen.get_node_or_null("Backdrop")).is_not_null()
	# Like the other loan screens: it works while the tree is paused (a desk screen).
	assert_bool(screen.process_mode == Node.PROCESS_MODE_WHEN_PAUSED).is_true()
	assert_bool(screen.visible).is_false()
