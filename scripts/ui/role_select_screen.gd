extends CanvasLayer
class_name RoleSelectScreen

## The role select screen (Role Selection): shown when a career comes into
## the room, after a save is loaded or a new career's onboarding, before the
## day starts (SlotDayController). The three roles as cards (RoleCardsPanel):
## the saved role highlighted, locked roles greyed out with what they need.
## Picking one emits role_chosen; SlotDayController saves it as the role and
## starts the day with it. There is no way out but to pick.
##
## A screen for the shared motion driver (a CanvasLayer whose Root has a
## Backdrop). It pauses the game while it's open.
##
## `enabled` is off in tests (room_suite.gd) unless a test turns it on, so a
## room starts its day at once and the first clock-in decides the day's role
## (PlayerShift's test-only fallback). It is always on in the game.

signal role_chosen(role: PlayerShift.Role)

static var enabled: bool = true

const TITLE_TEXT: String = "Choose your role"
const SUBTITLE_TEXT: String = "You'll work this role every day until you change it."
const DATE_TEXT: String = "Day %d · %s"

var root: Control
var backdrop: ColorRect
var panel: PanelContainer
var title_label: Label
var date_label: Label
var cards: RoleCardsPanel

func _init() -> void:
	name = "RoleSelectScreen"
	layer = 1
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	_build()

func _build() -> void:
	root = Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	backdrop = ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.color = Color(0, 0, 0, 0.6)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(backdrop)
	var centre := CenterContainer.new()
	centre.name = "Centre"
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(centre)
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
	date_label = Label.new()
	date_label.name = "Date"
	date_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(date_label)
	var subtitle := Label.new()
	subtitle.name = "Subtitle"
	subtitle.text = SUBTITLE_TEXT
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(subtitle)
	cards = RoleCardsPanel.new()
	cards.role_picked.connect(_on_role_picked)
	box.add_child(cards)

## Shows the roles as they stand now, for the day about to start, and pauses
## the game until one is picked.
func open() -> void:
	cards.refresh()
	date_label.text = DATE_TEXT % [GameClock.day, BankCalendar.long_text(GameClock.today_date())]
	visible = true
	get_tree().paused = true
	cards.default_button().grab_focus()

func is_open() -> bool:
	return visible

func _on_role_picked(role: PlayerShift.Role) -> void:
	if not visible:
		return
	visible = false
	get_tree().paused = false
	role_chosen.emit(role)
