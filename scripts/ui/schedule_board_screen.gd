extends Control
class_name ScheduleBoardScreen

## The staff schedule board's screen (Role Selection): the three role cards
## (RoleCardsPanel, the same as the role select) and what is planned.
## Picking a role sets the role for the NEXT morning (PlayerShift.next_role),
## never today's: "From tomorrow: Loan Officer". Picking the saved role again
## cancels a change waiting. Locked roles are greyed out with what they need;
## a Branch Manager sees the other two greyed out.
##
## A screen for the shared motion driver (it has a Backdrop). It pauses the
## game while open, and only unpauses what it paused itself.

const TITLE_TEXT: String = "Staff schedule"
const SUBTITLE_TEXT: String = "Choose the role you will work from tomorrow. Your role today does not change."
const PENDING_TEXT: String = "From tomorrow: %s"
const NO_CHANGE_TEXT: String = "No change planned. Pick your current role again to cancel a change."
const CLOSE_TEXT: String = "Close"

var backdrop: ColorRect
var panel: PanelContainer
var title_label: Label
var subtitle_label: Label
var pending_label: Label
var cards: RoleCardsPanel
var close_button: Button

var _paused_by_self: bool = false

func _init() -> void:
	name = "ScheduleBoardScreen"
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build()

func _build() -> void:
	backdrop = ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0, 0, 0, 0.6)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(centre)
	panel = PanelContainer.new()
	panel.name = "Panel"
	centre.add_child(panel)
	var box := VBoxContainer.new()
	box.name = "Box"
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	title_label = Label.new()
	title_label.name = "Title"
	title_label.text = TITLE_TEXT
	title_label.add_theme_font_size_override("font_size", 24)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title_label)
	subtitle_label = Label.new()
	subtitle_label.name = "Subtitle"
	subtitle_label.text = SUBTITLE_TEXT
	subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle_label)
	pending_label = Label.new()
	pending_label.name = "Pending"
	pending_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pending_label.add_theme_color_override("font_color", RoleCardsPanel.HIGHLIGHT_COLOUR)
	box.add_child(pending_label)
	cards = RoleCardsPanel.new()
	cards.role_picked.connect(_on_role_picked)
	box.add_child(cards)
	close_button = Button.new()
	close_button.name = "CloseButton"
	close_button.text = CLOSE_TEXT
	close_button.pressed.connect(hide_screen)
	box.add_child(close_button)

## What the board says is planned, for the career as it stands now.
static func pending_text() -> String:
	if PlayerShift.next_role == PlayerShift.Role.NONE:
		return NO_CHANGE_TEXT
	return PENDING_TEXT % PlayerShift.role_title(PlayerShift.next_role)

func refresh() -> void:
	cards.refresh()
	pending_label.text = pending_text()

func show_screen() -> void:
	refresh()
	visible = true
	if not get_tree().paused:
		get_tree().paused = true
		_paused_by_self = true
	cards.default_button().grab_focus()

func hide_screen() -> void:
	if not visible:
		return
	visible = false
	if _paused_by_self:
		get_tree().paused = false
		_paused_by_self = false

func _on_role_picked(role: PlayerShift.Role) -> void:
	PlayerShift.set_next_role(role)
	refresh()
