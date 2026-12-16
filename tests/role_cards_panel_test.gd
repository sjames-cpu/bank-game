extends GdUnitTestSuite

## The role cards (Role Selection, step 4; RoleCardsPanel): three roles,
## locked ones greyed out with what they need, the current one highlighted,
## Teller and Loan Officer greyed out for a Branch Manager.

const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const State := RoleCardsPanel.CardState

var panel: RoleCardsPanel

func before_test() -> void:
	CareerReset.reset_all()
	panel = auto_free(RoleCardsPanel.new())
	add_child(panel)

func after_test() -> void:
	CareerReset.reset_all()

func picks() -> Array[PlayerShift.Role]:
	var heard: Array[PlayerShift.Role] = []
	panel.role_picked.connect(func(role: PlayerShift.Role) -> void: heard.append(role))
	return heard

func test_three_cards_in_order() -> void:
	assert_int(panel.get_child_count()).is_equal(3)
	assert_str((panel.card(TELLER).get_node("Box/Title") as Label).text).is_equal("Teller")
	assert_object(panel.get_child(0)).is_same(panel.card(TELLER))
	assert_object(panel.get_child(1)).is_same(panel.card(LOAN))
	assert_object(panel.get_child(2)).is_same(panel.card(BRANCH_MANAGER))

func test_a_new_career_has_teller_open_and_the_others_locked() -> void:
	assert_int(RoleCardsPanel.state_of(TELLER)).is_equal(State.AVAILABLE)
	assert_int(RoleCardsPanel.state_of(LOAN)).is_equal(State.LOCKED)
	assert_int(RoleCardsPanel.state_of(BRANCH_MANAGER)).is_equal(State.LOCKED)
	assert_bool(panel.button(TELLER).disabled).is_false()
	assert_bool(panel.button(LOAN).disabled).is_true()
	assert_bool(panel.button(BRANCH_MANAGER).disabled).is_true()
	assert_float(panel.card(LOAN).modulate.a).is_equal_approx(RoleCardsPanel.GREYED_ALPHA, 0.001)
	assert_float(panel.card(TELLER).modulate.a).is_equal(1.0)
	assert_object(panel.default_button()).is_same(panel.button(TELLER))

func test_locked_cards_show_what_they_need_and_what_the_player_has() -> void:
	XPManager.total_xp = 320
	panel.refresh()
	assert_str(panel.status_label(LOAN).text).is_equal("Needs 500 XP and 40 Reputation\nYou have 320 XP and 50 Reputation")
	assert_str(panel.status_label(BRANCH_MANAGER).text).is_equal("Needs 1500 XP and 60 Reputation\nYou have 320 XP and 50 Reputation")

func test_a_demoted_players_branch_manager_card_shows_the_higher_target() -> void:
	XPManager.is_loan_officer_unlocked = true
	XPManager.repromotion_xp_target = 2300
	panel.refresh()
	assert_str(panel.status_label(BRANCH_MANAGER).text).starts_with("Needs 2300 XP and 60 Reputation")

func test_the_current_role_is_highlighted() -> void:
	XPManager.is_loan_officer_unlocked = true
	PlayerShift.choose_role(LOAN)
	panel.refresh()
	assert_int(RoleCardsPanel.state_of(LOAN)).is_equal(State.CURRENT)
	assert_int(RoleCardsPanel.state_of(TELLER)).is_equal(State.AVAILABLE)
	assert_str(panel.status_label(LOAN).text).is_equal(RoleCardsPanel.CURRENT_TEXT)
	var style := panel.card(LOAN).get_theme_stylebox("panel") as StyleBoxFlat
	assert_object(style.border_color).is_equal(RoleCardsPanel.HIGHLIGHT_COLOUR)
	assert_int(style.border_width_top).is_equal(3)
	assert_int((panel.card(TELLER).get_theme_stylebox("panel") as StyleBoxFlat).border_width_top).is_equal(1)
	assert_object(panel.default_button()).is_same(panel.button(LOAN))
	assert_str(panel.button(TELLER).text).is_equal("Work as Teller")

func test_a_branch_manager_sees_the_other_roles_greyed_out() -> void:
	XPManager.is_loan_officer_unlocked = true
	XPManager._grant_branch_manager()
	panel.refresh()
	assert_int(RoleCardsPanel.state_of(BRANCH_MANAGER)).is_equal(State.CURRENT)
	for role: PlayerShift.Role in [TELLER, LOAN]:
		assert_int(RoleCardsPanel.state_of(role)).is_equal(State.NOT_AS_BRANCH_MANAGER)
		assert_str(panel.status_label(role).text).is_equal("Not available as Branch Manager yet")
		assert_bool(panel.button(role).disabled).is_true()
	assert_bool(panel.button(BRANCH_MANAGER).disabled).is_false()

func test_picking_an_open_card_emits_the_role_and_changes_nothing_itself() -> void:
	XPManager.is_loan_officer_unlocked = true
	panel.refresh()
	var heard := picks()
	panel.button(LOAN).pressed.emit()
	assert_array(heard).is_equal([LOAN])
	assert_int(PlayerShift.current_role).is_equal(PlayerShift.Role.NONE)

func test_a_locked_card_cannot_be_picked() -> void:
	var heard := picks()
	panel.button(BRANCH_MANAGER).pressed.emit()
	assert_array(heard).is_empty()
