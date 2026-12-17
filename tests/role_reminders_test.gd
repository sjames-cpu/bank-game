extends "res://tests/support/teller/teller_suite.gd"

## The role reminders (Role Selection session 2, commit 2): the HUD's
## "Today: ..." line (apart from "Role:", the career rank), the role on the
## slot card, and the role the next day will use on the End of Day panel.

const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const NO_ROLE := PlayerShift.Role.NONE

var window_before: Vector2i

func before_test() -> void:
	await super()
	window_before = get_tree().root.size

## The fit tests lay screens out in the game's 1152x648 window; every test
## puts the window back, as the other suites that resize it do.
func after_test() -> void:
	get_tree().root.size = window_before
	await super()

func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func acknowledge_letters() -> void:
	while room.letter_screen.visible and room.letter_screen.action_button.text == "Acknowledge":
		room.letter_screen.action_button.pressed.emit()

## `role` saved and Opening run again for it, as the room's day does.
func work_as(role: PlayerShift.Role) -> void:
	PlayerShift.choose_role(role)
	PlayerShift.new_day()

# --- the HUD's "Today:" line ------------------------------------------------------------

func test_the_today_line_is_hidden_until_today_has_a_role() -> void:
	await frames(2)
	assert_int(PlayerShift.role_today).is_equal(NO_ROLE)
	assert_bool(room.hud.today_label.visible).is_false()
	assert_str(room.hud.role_label.text).is_equal("Role: Teller")

func test_the_today_line_names_the_role_worked_today() -> void:
	work_as(TELLER)
	await frames(2)
	assert_bool(room.hud.today_label.visible).is_true()
	assert_str(room.hud.today_label.text).is_equal("Today: Teller")
	work_as(LOAN)
	await frames(2)
	assert_str(room.hud.today_label.text).is_equal("Today: Loan Officer")

func test_the_role_line_stays_the_career_rank_while_today_is_another_role() -> void:
	XPManager.is_loan_officer_unlocked = true
	work_as(TELLER)
	await frames(2)
	assert_str(room.hud.role_label.text).is_equal("Role: Loan Officer")
	assert_str(room.hud.today_label.text).is_equal("Today: Teller")

func test_a_pending_change_does_not_touch_the_today_line() -> void:
	XPManager.is_loan_officer_unlocked = true
	work_as(TELLER)
	PlayerShift.set_next_role(LOAN)
	await frames(2)
	assert_str(room.hud.today_label.text).is_equal("Today: Teller")

func test_the_hud_column_still_fits_with_the_today_line_and_every_notification() -> void:
	work_as(TELLER)
	var hud := room.hud
	while hud.current_hint != -1:
		hud.hint_dismiss_button.pressed.emit()
	hud._show_hint(HintManager.Hint.OPENING_HOURS)
	await frames(3)
	var without_notifications := hud.hint_scroll.size.y
	assert_float(without_notifications).is_equal_approx(hud.hint_label.get_minimum_size().y, 0.5)
	# Every notification up, as the existing worst case does, with today's role.
	XPManager._grant_branch_manager()
	acknowledge_letters()
	hud.show_unlock_notification(hud.loan_officer_unlocked_label)
	hud.show_unlock_notification(hud.branch_manager_unlocked_label)
	ReputationManager.add_reputation(-100)
	acknowledge_letters()
	while hud.current_hint != -1:
		hud.hint_dismiss_button.pressed.emit()
	hud._show_hint(HintManager.Hint.OPENING_HOURS)
	await frames(3)
	assert_bool(hud.today_label.visible).is_true()
	assert_float(hud.hint_scroll.size.y).is_less(hud.hint_label.get_minimum_size().y)
	assert_float((hud.get_node("RightColumn") as Control).get_global_rect().end.y).is_less_equal(648.0 - Hud.COLUMN_BOTTOM_MARGIN + 0.5)
	assert_bool(hud.hint_dismiss_button.is_visible_in_tree()).is_true()

# --- the slot card ----------------------------------------------------------------------------

func test_the_slot_card_says_the_role_worked_today() -> void:
	work_as(TELLER)
	clock_in()
	await frames(2)
	var card := slot_card()
	assert_bool(card.visible).is_true()
	assert_bool(card.role_label.visible).is_true()
	assert_str(card.role_label.text).is_equal("Working as: Teller")
	# The card's own lines are as they were.
	assert_str(card.done_label.text).is_equal(SlotTransitionCard.SHIFT_STARTED_TEXT)

func test_the_slot_card_names_a_loan_officer_day() -> void:
	XPManager.is_loan_officer_unlocked = true
	work_as(LOAN)
	room._on_loan_officer_desk_interacted()
	room.loan_officer_screen.clock_in_button.pressed.emit()
	room.loan_officer_screen.hide_screen()
	await frames(2)
	assert_bool(slot_card().visible).is_true()
	assert_str(slot_card().role_label.text).is_equal("Working as: Loan Officer")

func test_the_slot_card_has_no_role_line_while_today_has_no_role() -> void:
	clock_in()
	await frames(2)
	# The tests-only fallback: the clock-in decided today's role.
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	assert_bool(slot_card().role_label.visible).is_true()
	slot_card().continue_button.pressed.emit()
	PlayerShift.role_today = NO_ROLE
	DayFlow.skip_slot()
	await frames(2)
	assert_bool(slot_card().visible).is_true()
	assert_bool(slot_card().role_label.visible).is_false()

func test_the_slot_card_fits_with_the_role_line() -> void:
	get_tree().root.size = Vector2i(1152, 648)
	work_as(TELLER)
	clock_in()
	await frames(3)
	var card := slot_card()
	for i in 3:
		card.continue_button.pressed.emit()
		DayFlow.skip_slot()
		await frames(1)
	await frames(1)
	assert_bool(card.role_label.visible).is_true()
	assert_array(layout_problems(card.card_panel)).is_empty()

# --- the End of Day panel ---------------------------------------------------------------------

func end_of_day_after_a_teller_day() -> void:
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await run_end_of_day()

func test_the_end_of_day_panel_shows_the_saved_role_when_nothing_changes() -> void:
	work_as(TELLER)
	await end_of_day_after_a_teller_day()
	var eod := room.end_of_day_screen
	assert_bool(eod.tomorrow_label.visible).is_true()
	assert_str(eod.tomorrow_label.text).is_equal("Next day you will work as: Teller")
	assert_str(eod.next_day_button.text).is_equal("Start Day %d" % (GameClock.day + 1))

func test_the_end_of_day_panel_shows_a_change_from_the_board() -> void:
	XPManager.is_loan_officer_unlocked = true
	work_as(TELLER)
	PlayerShift.set_next_role(LOAN)
	await end_of_day_after_a_teller_day()
	assert_str(room.end_of_day_screen.tomorrow_label.text).is_equal("Next day you will work as: Loan Officer")
	# Cancelled on the board, it is the saved role again (the panel is read when the summary is built).
	assert_int(PlayerShift.role_for_tomorrow()).is_equal(LOAN)
	PlayerShift.set_next_role(TELLER)
	assert_int(PlayerShift.role_for_tomorrow()).is_equal(TELLER)

func test_the_end_of_day_panel_shows_a_promotion_earned_that_day() -> void:
	work_as(TELLER)
	clock_in()
	ReputationManager.add_reputation(100)
	XPManager.add_shift_xp(ceili(float(XPManager.XP_UNLOCK_THRESHOLD_BRANCH_MANAGER) / XPManager.XP_PER_SCORE_POINT))
	assert_bool(clock_out()).is_true()
	close_desk()
	await run_end_of_day()
	assert_str(room.end_of_day_screen.tomorrow_label.text).is_equal("Next day you will work as: Branch Manager")

func test_the_end_of_day_panel_has_no_role_line_with_no_role_saved() -> void:
	await end_of_day_after_a_teller_day()
	assert_bool(room.end_of_day_screen.tomorrow_label.visible).is_false()

func test_the_end_of_day_panel_fits_with_the_role_line() -> void:
	get_tree().root.size = Vector2i(1152, 648)
	work_as(TELLER)
	await end_of_day_after_a_teller_day()
	await frames(2)
	assert_bool(room.end_of_day_screen.tomorrow_label.visible).is_true()
	assert_array(layout_problems(room.end_of_day_screen.summary_panel)).is_empty()
