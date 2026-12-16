extends HBoxContainer
class_name RoleCardsPanel

## The three roles side by side (Role Selection), for the role select screen
## and later the staff schedule board: Teller, Loan Officer, Branch Manager.
## Each card says what the role is, and is one of:
## - CURRENT: the saved role (PlayerShift.current_role), highlighted;
## - AVAILABLE: unlocked, can be picked;
## - LOCKED: greyed out, with what it needs (XPManager's thresholds);
## - NOT_AS_BRANCH_MANAGER: Teller and Loan Officer once promoted, greyed out
##   (a Branch Manager stays one for now).
## Picking a card emits role_picked; the panel changes nothing itself.
## Built in code; refresh() reads the career again.

signal role_picked(role: PlayerShift.Role)

enum CardState { CURRENT, AVAILABLE, LOCKED, NOT_AS_BRANCH_MANAGER }

const ROLES: Array[PlayerShift.Role] = [
	PlayerShift.Role.TELLER,
	PlayerShift.Role.LOAN_OFFICER,
	PlayerShift.Role.BRANCH_MANAGER,
]
const TITLES: Dictionary[PlayerShift.Role, String] = {
	PlayerShift.Role.TELLER: "Teller",
	PlayerShift.Role.LOAN_OFFICER: "Loan Officer",
	PlayerShift.Role.BRANCH_MANAGER: "Branch Manager",
}
const DESCRIPTIONS: Dictionary[PlayerShift.Role, String] = {
	PlayerShift.Role.TELLER: "Serve customers at the Player Teller Window.",
	PlayerShift.Role.LOAN_OFFICER: "Review loan applications at Loan Desk 1.",
	PlayerShift.Role.BRANCH_MANAGER: "Run the branch from the Manager's Office.",
}
const CURRENT_TEXT: String = "Your current role"
const AVAILABLE_TEXT: String = "Available"
const NOT_AS_BRANCH_MANAGER_TEXT: String = "Not available as Branch Manager yet"
const NEEDS_TEXT: String = "Needs %d XP and %d Reputation"
const HAVE_TEXT: String = "You have %d XP and %d Reputation"
const PICK_TEXT: String = "Work as %s"
const LOCKED_BUTTON_TEXT: String = "Locked"

const CARD_WIDTH: float = 200.0
## Greyed-out cards are drawn at this opacity.
const GREYED_ALPHA: float = 0.45
const HIGHLIGHT_COLOUR: Color = Color(0.95, 0.78, 0.3)

var _cards: Dictionary[PlayerShift.Role, PanelContainer] = {}
var _status_labels: Dictionary[PlayerShift.Role, Label] = {}
var _buttons: Dictionary[PlayerShift.Role, Button] = {}

func _init() -> void:
	name = "RoleCardsPanel"
	add_theme_constant_override("separation", 12)
	alignment = BoxContainer.ALIGNMENT_CENTER
	for role: PlayerShift.Role in ROLES:
		_build_card(role)
	refresh()

# --- what each card shows ------------------------------------------------------------

static func is_unlocked(role: PlayerShift.Role) -> bool:
	match role:
		PlayerShift.Role.TELLER:
			return true
		PlayerShift.Role.LOAN_OFFICER:
			return XPManager.is_loan_officer_unlocked or XPManager.is_branch_manager_unlocked
		PlayerShift.Role.BRANCH_MANAGER:
			return XPManager.is_branch_manager_unlocked
	return false

static func state_of(role: PlayerShift.Role) -> CardState:
	if XPManager.is_branch_manager_unlocked and role != PlayerShift.Role.BRANCH_MANAGER:
		return CardState.NOT_AS_BRANCH_MANAGER
	if not is_unlocked(role):
		return CardState.LOCKED
	if role == PlayerShift.current_role:
		return CardState.CURRENT
	return CardState.AVAILABLE

## What a locked role needs (a demoted player's Branch Manager target included).
static func requirement_text(role: PlayerShift.Role) -> String:
	if role == PlayerShift.Role.BRANCH_MANAGER:
		return NEEDS_TEXT % [XPManager.branch_manager_xp_required(), XPManager.REPUTATION_UNLOCK_FLOOR_BRANCH_MANAGER]
	return NEEDS_TEXT % [XPManager.XP_UNLOCK_THRESHOLD, XPManager.REPUTATION_UNLOCK_FLOOR]

static func status_text(role: PlayerShift.Role) -> String:
	match state_of(role):
		CardState.CURRENT:
			return CURRENT_TEXT
		CardState.AVAILABLE:
			return AVAILABLE_TEXT
		CardState.NOT_AS_BRANCH_MANAGER:
			return NOT_AS_BRANCH_MANAGER_TEXT
	return "%s\n%s" % [requirement_text(role), HAVE_TEXT % [XPManager.total_xp, ReputationManager.reputation]]

static func can_pick(role: PlayerShift.Role) -> bool:
	var state := state_of(role)
	return state == CardState.CURRENT or state == CardState.AVAILABLE

# --- the cards ---------------------------------------------------------------------

func card(role: PlayerShift.Role) -> PanelContainer:
	return _cards[role]

func button(role: PlayerShift.Role) -> Button:
	return _buttons[role]

func status_label(role: PlayerShift.Role) -> Label:
	return _status_labels[role]

## The card the keyboard should start on: the current role, else the first
## that can be picked.
func default_button() -> Button:
	for role: PlayerShift.Role in ROLES:
		if state_of(role) == CardState.CURRENT:
			return _buttons[role]
	for role: PlayerShift.Role in ROLES:
		if can_pick(role):
			return _buttons[role]
	return _buttons[PlayerShift.Role.TELLER]

func refresh() -> void:
	for role: PlayerShift.Role in ROLES:
		var state := state_of(role)
		var greyed := state == CardState.LOCKED or state == CardState.NOT_AS_BRANCH_MANAGER
		_cards[role].modulate.a = GREYED_ALPHA if greyed else 1.0
		_cards[role].add_theme_stylebox_override("panel", _card_style(state == CardState.CURRENT))
		_status_labels[role].text = status_text(role)
		_buttons[role].disabled = greyed
		_buttons[role].text = LOCKED_BUTTON_TEXT if greyed else PICK_TEXT % TITLES[role]

func _build_card(role: PlayerShift.Role) -> void:
	var panel := PanelContainer.new()
	panel.name = "%sCard" % TITLES[role].replace(" ", "")
	panel.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	var title := Label.new()
	title.name = "Title"
	title.text = TITLES[role]
	title.add_theme_font_size_override("font_size", 20)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var description := Label.new()
	description.name = "Description"
	description.text = DESCRIPTIONS[role]
	description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	description.custom_minimum_size = Vector2(CARD_WIDTH - 24, 0)
	box.add_child(description)
	var status := Label.new()
	status.name = "Status"
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(CARD_WIDTH - 24, 0)
	status.add_theme_font_size_override("font_size", 14)
	box.add_child(status)
	var pick := Button.new()
	pick.name = "PickButton"
	pick.pressed.connect(_on_pick_pressed.bind(role))
	box.add_child(pick)
	add_child(panel)
	_cards[role] = panel
	_status_labels[role] = status
	_buttons[role] = pick

func _card_style(highlighted: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.13, 0.15, 0.2, 0.95)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	style.set_border_width_all(3 if highlighted else 1)
	style.border_color = HIGHLIGHT_COLOUR if highlighted else Color(0.35, 0.38, 0.45)
	return style

func _on_pick_pressed(role: PlayerShift.Role) -> void:
	if can_pick(role):
		role_picked.emit(role)
