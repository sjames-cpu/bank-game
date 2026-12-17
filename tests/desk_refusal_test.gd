extends "res://tests/support/teller/teller_suite.gd"

## Desks refuse the wrong role (Role Selection session 2, commit 4): a desk
## only starts work for today's role (PlayerShift.clock_in_refusal()), at the
## desk (a notice, no screen, a prompt without the interact key) and at the
## clock-in button of each of the three screens. With no role for today yet
## (the tests-only fallback) the first clock-in decides, and a second desk
## then refuses. A role the player hasn't unlocked keeps its own behaviour.

const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const NO_ROLE := PlayerShift.Role.NONE

func before_test() -> void:
	await super()
	XPManager.is_loan_officer_unlocked = true

func refusal_for(today: PlayerShift.Role) -> String:
	return "You're working as a %s today. Change your role on the staff schedule board." % PlayerShift.role_title(today)

## Today's role is `role` (the real path: Opening made the saved role today's).
func work_as(role: PlayerShift.Role) -> void:
	PlayerShift.choose_role(role)
	PlayerShift.new_day()
	room.desk_notice.visible = false

## The Branch Manager desk exists (a promotion earned today; the saved role is
## the Branch Manager's, today's is still the one the day started with).
func promote_keeping_today(today: PlayerShift.Role) -> void:
	XPManager.is_branch_manager_unlocked = true
	room._update_branch_manager_desk_availability()
	PlayerShift.role_today = today

func loan_desk_attempt() -> void:
	room._on_loan_officer_desk_interacted()
	room.loan_officer_screen.clock_in_button.pressed.emit()

func teller_desk_attempt() -> void:
	room._on_teller_desk_interacted()
	room.teller_screen.clock_in_button.pressed.emit()

func manager_desk_attempt() -> void:
	room._on_branch_manager_desk_interacted()
	room.branch_manager_screen.clock_in_button.pressed.emit()

func opening_is_waiting() -> bool:
	return DayFlow.is_running() and not DayFlow.is_between_slots() and DayFlow.current_slot().id == DaySchedule.OPENING

# --- the message ------------------------------------------------------------------------------

func test_the_message_names_todays_role_and_the_board() -> void:
	assert_str(PlayerShift.WRONG_ROLE_TEXT).is_equal("You're working as a %s today. Change your role on the staff schedule board.")
	assert_str(refusal_for(TELLER)).is_equal("You're working as a Teller today. Change your role on the staff schedule board.")

# --- each desk refuses each wrong role ------------------------------------------------------

func test_the_teller_window_refuses_a_loan_officer_day() -> void:
	work_as(LOAN)
	room._on_teller_desk_interacted()
	assert_bool(room.teller_screen.visible).is_false()
	assert_bool(room.desk_notice.visible).is_true()
	assert_str(room.desk_notice_label.text).is_equal(refusal_for(LOAN))
	# The button refuses too, whatever opened the screen.
	room.teller_screen.show_screen(null)
	room.teller_screen.clock_in_button.pressed.emit()
	assert_str(room.teller_screen.error_label.text).is_equal(refusal_for(LOAN))
	assert_int(room.teller_screen.shift_state).is_equal(TellerScreen.ShiftState.CLOCKED_OUT)
	assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)

func test_the_loan_desk_refuses_a_teller_day() -> void:
	work_as(TELLER)
	loan_desk_attempt()
	assert_bool(room.loan_officer_screen.visible).is_false()
	assert_str(room.desk_notice_label.text).is_equal(refusal_for(TELLER))
	assert_str(room.loan_officer_screen.error_label.text).is_equal(refusal_for(TELLER))
	assert_bool(room.loan_officer_screen.is_clocked_in()).is_false()
	assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)

func test_the_branch_manager_desk_refuses_a_teller_day_and_a_loan_officer_day() -> void:
	for today: PlayerShift.Role in [TELLER, LOAN]:
		promote_keeping_today(today)
		room.desk_notice.visible = false
		manager_desk_attempt()
		assert_bool(room.branch_manager_screen.visible).override_failure_message("today %d" % today).is_false()
		assert_str(room.desk_notice_label.text).is_equal(refusal_for(today))
		assert_str(room.branch_manager_screen.error_label.text).is_equal(refusal_for(today))
		assert_bool(room.branch_manager_screen.is_clocked_in()).is_false()
		assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)

func test_a_refused_attempt_does_not_end_opening() -> void:
	work_as(TELLER)
	assert_bool(opening_is_waiting()).is_true()
	loan_desk_attempt()
	assert_bool(opening_is_waiting()).is_true()
	clock_in()
	assert_bool(DayFlow.is_between_slots()).is_true()

# --- the right desk works --------------------------------------------------------------------

func test_the_teller_window_opens_and_clocks_in_on_a_teller_day() -> void:
	work_as(TELLER)
	clock_in()
	assert_int(PlayerShift.on_shift).is_equal(TELLER)
	assert_bool(room.desk_notice.visible).is_false()

func test_the_loan_desk_opens_and_clocks_in_on_a_loan_officer_day() -> void:
	work_as(LOAN)
	loan_desk_attempt()
	assert_bool(room.loan_officer_screen.is_clocked_in()).is_true()
	assert_int(PlayerShift.on_shift).is_equal(LOAN)
	assert_bool(room.desk_notice.visible).is_false()

func test_the_branch_manager_office_opens_on_a_branch_manager_day() -> void:
	XPManager._grant_branch_manager()
	while room.letter_screen.visible and room.letter_screen.action_button.text == "Acknowledge":
		room.letter_screen.action_button.pressed.emit()
	PlayerShift.new_day()
	assert_int(PlayerShift.role_today).is_equal(BRANCH_MANAGER)
	manager_desk_attempt()
	assert_bool(room.branch_manager_screen.is_clocked_in()).is_true()
	assert_int(PlayerShift.on_shift).is_equal(BRANCH_MANAGER)

func test_a_branch_manager_day_still_gets_the_staffed_notices_at_the_other_desks() -> void:
	XPManager._grant_branch_manager()
	while room.letter_screen.visible and room.letter_screen.action_button.text == "Acknowledge":
		room.letter_screen.action_button.pressed.emit()
	PlayerShift.new_day()
	room._on_teller_desk_interacted()
	assert_str(room.desk_notice_label.text).contains("is working this window")
	room._on_loan_officer_desk_interacted()
	assert_str(room.desk_notice_label.text).contains("is working Loan Desk 1")
	assert_bool(room.loan_officer_screen.visible).is_false()

# --- prompts -----------------------------------------------------------------------------------

func test_a_desk_for_another_role_has_a_prompt_without_the_key_and_no_highlight() -> void:
	work_as(LOAN)
	var prompt := room.interaction_prompt_text(room.teller_desk)
	assert_str(prompt).is_equal("Player Teller Window — you're working as a Loan Officer today")
	assert_bool(prompt.begins_with("E — ")).is_false()
	room.teller_desk.player_in_range = true
	room._process(0.0)
	assert_object(room.highlighted).is_null()
	# Today's own desk keeps its prompt and highlight.
	room.teller_desk.player_in_range = false
	room.loan_officer_desk.player_in_range = true
	room._process(0.0)
	assert_str(room.interaction_prompt_text(room.loan_officer_desk)).starts_with("E — ")
	assert_object(room.highlighted).is_same(room.loan_officer_desk)

func test_the_other_desks_prompts_name_the_role_worked_today() -> void:
	work_as(TELLER)
	assert_str(room.interaction_prompt_text(room.loan_officer_desk)).is_equal("Loan Desk 1 — you're working as a Teller today")
	promote_keeping_today(TELLER)
	assert_str(room.interaction_prompt_text(room.branch_manager_desk)).is_equal("Branch Manager desk — you're working as a Teller today")

# --- what keeps its own behaviour --------------------------------------------------------------------

func test_a_locked_loan_desk_says_nothing_about_roles() -> void:
	XPManager.is_loan_officer_unlocked = false
	work_as(TELLER)
	room._on_loan_officer_desk_interacted()
	assert_bool(room.desk_notice.visible).is_false()
	assert_bool(room.loan_officer_screen.visible).is_false()
	assert_str(room.interaction_prompt_text(room.loan_officer_desk)).contains("unlocks at")

func test_the_teller_recount_is_exempt() -> void:
	# A recount is the same shift's own: it goes on whatever today's role says.
	work_as(TELLER)
	room.teller_screen.awaiting_opening_recount = true
	PlayerShift.role_today = LOAN
	room.teller_screen.show_screen(null)
	room.teller_screen.clock_in_button.pressed.emit()
	assert_str(room.teller_screen.error_label.text).is_not_equal(refusal_for(LOAN))
	assert_bool(room.teller_screen.drawer_count_screen.visible).is_true()

# --- the tests-only fallback (no role saved) ----------------------------------------------------

func test_with_no_role_the_first_clock_in_decides_and_a_second_desk_refuses() -> void:
	assert_int(PlayerShift.role_today).is_equal(NO_ROLE)
	# With no role yet, any desk opens.
	loan_desk_attempt()
	assert_bool(room.loan_officer_screen.is_clocked_in()).is_true()
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	room.loan_officer_screen.hide_screen()
	# Today is a Loan Officer day now: the teller window stays shut (the old
	# two-desks loophole). The desk says its cover teller has it; the screen's
	# own button refuses on the role too.
	teller_desk_attempt()
	assert_bool(room.teller_screen.visible).is_false()
	assert_str(room.desk_notice_label.text).contains("is covering this window")
	room.teller_screen.show_screen(null)
	room.teller_screen.clock_in_button.pressed.emit()
	assert_int(room.teller_screen.shift_state).is_equal(TellerScreen.ShiftState.CLOCKED_OUT)
	assert_str(room.teller_screen.error_label.text).is_equal(refusal_for(LOAN))
	assert_int(PlayerShift.on_shift).is_equal(LOAN)

func test_with_no_role_every_desk_opens() -> void:
	assert_str(PlayerShift.clock_in_refusal(TELLER)).is_empty()
	assert_str(PlayerShift.clock_in_refusal(LOAN)).is_empty()
	assert_str(PlayerShift.clock_in_refusal(BRANCH_MANAGER)).is_empty()
	assert_str(PlayerShift.clock_in_refusal(NO_ROLE)).is_empty()

func test_the_next_day_starts_clean_for_any_desk() -> void:
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()
	# A new day with no saved role: the Loan Desk is allowed again.
	loan_desk_attempt()
	assert_bool(room.loan_officer_screen.is_clocked_in()).is_true()
