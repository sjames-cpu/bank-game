extends "res://tests/support/teller/teller_suite.gd"

## The staff schedule board (Role Selection session 2, commit 1): the
## conference room's whiteboard opens the role cards. Picking a role sets the
## role for the NEXT morning (PlayerShift.next_role), never today's; picking
## the saved role again cancels a change waiting.

const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const NO_ROLE := PlayerShift.Role.NONE

func board() -> ScheduleBoardScreen:
	return room.schedule_board_screen

func open_board() -> void:
	room.schedule_board.interacted.emit()

func pick(role: PlayerShift.Role) -> void:
	board().cards.button(role).pressed.emit()

func acknowledge_letters() -> void:
	while room.letter_screen.visible and room.letter_screen.action_button.text == "Acknowledge":
		room.letter_screen.action_button.pressed.emit()

## A Teller career with Loan Officer unlocked, today started at Opening.
func teller_day_with_loan_unlocked() -> void:
	XPManager.is_loan_officer_unlocked = true
	PlayerShift.choose_role(TELLER)
	# The room's day began before the pick: Opening applies the role again.
	PlayerShift.new_day()

# --- the board in the room --------------------------------------------------------------

func test_the_board_is_at_the_conference_whiteboard_and_is_an_interactable() -> void:
	assert_vector(room.schedule_board.global_position).is_equal(Vector2(490, 96))
	var whiteboard := room.get_node("Decor/ConferenceWhiteboard") as Node2D
	assert_vector(whiteboard.global_position).is_equal(Vector2(490, 62))
	assert_bool(room._interactables().has(room.schedule_board)).is_true()
	assert_object(room.schedule_board.highlight).is_not_null()

func test_pressing_the_key_at_the_board_opens_the_cards_and_pauses_the_room() -> void:
	assert_bool(board().visible).is_false()
	room.schedule_board.player_in_range = true
	var prompt := room.interaction_prompt_text(room.schedule_board)
	assert_bool(prompt.begins_with("E — ")).override_failure_message(prompt).is_true()
	room._process(0.0)
	assert_object(room.highlighted).is_same(room.schedule_board)
	open_board()
	assert_bool(board().visible).is_true()
	assert_bool(get_tree().paused).is_true()
	# Pressing it again does nothing more.
	open_board()
	assert_bool(board().visible).is_true()
	board().close_button.pressed.emit()
	assert_bool(board().visible).is_false()
	assert_bool(get_tree().paused).is_false()

func test_the_board_works_off_shift_and_on_shift() -> void:
	open_board()
	assert_bool(board().visible).is_true()
	board().hide_screen()
	clock_in()
	open_board()
	assert_bool(board().visible).is_true()
	board().hide_screen()

# --- picking ------------------------------------------------------------------------------

func test_picking_a_role_sets_the_role_for_tomorrow_not_today() -> void:
	teller_day_with_loan_unlocked()
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	open_board()
	assert_str(board().pending_label.text).is_equal(ScheduleBoardScreen.NO_CHANGE_TEXT)
	pick(LOAN)
	assert_int(PlayerShift.next_role).is_equal(LOAN)
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	assert_str(board().pending_label.text).is_equal("From tomorrow: Loan Officer")
	assert_int(PlayerShift.role_for_tomorrow()).is_equal(LOAN)
	# The cards still show the role worked now.
	assert_int(RoleCardsPanel.state_of(TELLER)).is_equal(RoleCardsPanel.CardState.CURRENT)

func test_the_pending_choice_shows_again_when_the_board_reopens() -> void:
	teller_day_with_loan_unlocked()
	open_board()
	pick(LOAN)
	board().hide_screen()
	open_board()
	assert_str(board().pending_label.text).is_equal("From tomorrow: Loan Officer")

func test_picking_the_current_role_again_cancels_the_change() -> void:
	teller_day_with_loan_unlocked()
	open_board()
	pick(LOAN)
	pick(TELLER)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)
	assert_str(board().pending_label.text).is_equal(ScheduleBoardScreen.NO_CHANGE_TEXT)
	assert_int(PlayerShift.role_for_tomorrow()).is_equal(TELLER)

func test_the_last_pick_wins() -> void:
	teller_day_with_loan_unlocked()
	XPManager.is_branch_manager_unlocked = false
	open_board()
	pick(LOAN)
	pick(TELLER)
	pick(LOAN)
	assert_int(PlayerShift.next_role).is_equal(LOAN)

# --- locked roles and the Branch Manager --------------------------------------------------------

func test_a_locked_role_is_greyed_out_with_what_it_needs_from_day_one() -> void:
	PlayerShift.choose_role(TELLER)
	start_slots_day()
	open_board()
	assert_bool(board().cards.button(LOAN).disabled).is_true()
	assert_bool(board().cards.button(BRANCH_MANAGER).disabled).is_true()
	assert_bool(board().cards.button(TELLER).disabled).is_false()
	assert_str(board().cards.status_label(LOAN).text).contains("Needs 500 XP and 40 Reputation")
	assert_str(board().cards.status_label(BRANCH_MANAGER).text).contains("Needs")
	# A greyed-out card changes nothing, even if it's pressed.
	pick(LOAN)
	pick(BRANCH_MANAGER)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)

func test_unlocking_loan_officer_makes_it_pickable_without_switching_the_role() -> void:
	PlayerShift.choose_role(TELLER)
	start_slots_day()
	XPManager.is_loan_officer_unlocked = true
	open_board()
	assert_bool(board().cards.button(LOAN).disabled).is_false()
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)

func test_a_branch_manager_sees_the_other_two_greyed_out() -> void:
	XPManager._grant_branch_manager()
	acknowledge_letters()
	assert_int(PlayerShift.current_role).is_equal(BRANCH_MANAGER)
	open_board()
	for role: PlayerShift.Role in [TELLER, LOAN]:
		assert_bool(board().cards.button(role).disabled).is_true()
		assert_str(board().cards.status_label(role).text).is_equal(RoleCardsPanel.NOT_AS_BRANCH_MANAGER_TEXT)
		pick(role)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)
	# Picking Branch Manager (the current role) changes nothing.
	pick(BRANCH_MANAGER)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)

# --- the next morning, saving ---------------------------------------------------------------------

func test_the_next_morning_uses_the_new_role() -> void:
	teller_day_with_loan_unlocked()
	open_board()
	pick(LOAN)
	board().hide_screen()
	clock_in()
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.OPENING)
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_int(PlayerShift.current_role).is_equal(LOAN)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)

func test_a_change_is_saved_at_end_of_day() -> void:
	teller_day_with_loan_unlocked()
	open_board()
	pick(LOAN)
	board().hide_screen()
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await run_end_of_day()
	var saved := SaveGame.dict_of(SaveGame.read().career, "player_role")
	assert_str(SaveGame.string_of(saved, "next_role", "")).is_equal("loan_officer")
	assert_str(SaveGame.string_of(saved, "role", "")).is_equal("teller")

func test_quitting_mid_day_loses_the_change() -> void:
	teller_day_with_loan_unlocked()
	# What a save holds mid-day is the one made when the day started.
	var saved_at_opening := SaveGame.capture()
	open_board()
	pick(LOAN)
	board().hide_screen()
	assert_int(PlayerShift.next_role).is_equal(LOAN)
	var parsed: Variant = JSON.parse_string(JSON.stringify(saved_at_opening))
	var career: Dictionary = parsed
	SaveGame.restore(career)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)
	assert_int(PlayerShift.current_role).is_equal(TELLER)
