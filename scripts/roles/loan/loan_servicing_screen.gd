extends Control
class_name LoanServicingScreen

## Loan servicing, part 3 of 4: the screen the Loan Officer works late loans from
## (opened from the "Loans needing attention (N)" button in the Loan Officer
## screen's button row; only with LoanConfig.servicing_enabled on). It lists the
## player's cases, soonest "Act by" day first, and lets them take the four actions
## (LoanServicing.Action) on the selected one. Everything it shows is what the
## Loan Officer would know: who, what loan, how late, by when to act, what they
## have done. After a contact it shows the hint at once (deterministic, never said
## to be right or wrong). It never shows a cause, an outcome, a Score or any effect:
## those come at End of Day (LoanServicing.apply_day()).
##
## The model's rules decide everything it allows (LoanServicing.refusal()), so a
## button is disabled with the model's own reason. Nothing here depends on a
## borrower's name or look. Built in code under the scene's Panel, centred and never
## taller than MAX_PANEL_HEIGHT: the list scrolls inside whatever height is left
## (_fit_list()), clear of the HUD column (x 952) and the controls line (y 598).
## The scene has a Backdrop, so the shared interface motion driver animates it.

signal closed
## An action was recorded (the case's number and the LoanServicing.Action).
signal action_taken(loan_id: int, action: int)

const TITLE_TEXT: String = "Loans needing attention"
const ACTIONS_TODAY_TEXT: String = "Actions today: %d of %d"
const NONE_TEXT: String = "No loans need your attention today."
const CHOOSE_TEXT: String = "Choose a loan first."
const DONE_TEXT: String = "Done. You will see the result at End of Day."
const CONFIRM_PLAN_TEXT: String = "Offer a payment plan on %s's loan? The result shows at End of Day."
const CONFIRM_COLLECTIONS_TEXT: String = "Refer %s's loan to the bank's recovery team? The result shows at End of Day."
const CONTACT_PREFIX: String = "After contacting the borrower: "
## Shown once, the first time the player opens the screen with a case in it.
const FIRST_CASE_TEXT: String = "A loan you made has fallen behind on its payments. You can act on it before it settles.\nContact: hear their side. Reminder: for a missed payment. Payment plan: room to recover. Referral: the bank's recovery team takes over.\nPlans and referrals can't be undone. Two actions a day; results show at End of Day."

const ACTION_ORDER: Array[LoanServicing.Action] = [
	LoanServicing.Action.CONTACT, LoanServicing.Action.REMINDER, LoanServicing.Action.PAYMENT_PLAN, LoanServicing.Action.COLLECTIONS,
]
const ACTION_LABELS: Dictionary = {
	LoanServicing.Action.CONTACT: "Contact the borrower",
	LoanServicing.Action.REMINDER: "Send a reminder",
	LoanServicing.Action.PAYMENT_PLAN: "Offer a payment plan",
	LoanServicing.Action.COLLECTIONS: "Refer to collections",
}

## The panel is centred in the 648 px window: at this height it spans y 74 to 574,
## above the controls line (y 598). 640 px wide, it spans x 256 to 896, left of the
## HUD column (x 952).
const MAX_PANEL_HEIGHT: float = 500.0
const ROW_HEIGHT: float = 50.0
const BODY_FONT_SIZE: int = 13
const TEXT_WIDTH: float = 600.0

@onready var panel: PanelContainer = $Panel
@onready var vbox: VBoxContainer = $Panel/VBox

var title_label: Label
var close_button: Button
var actions_label: Label
var explanation_label: Label
var list_scroll: ScrollContainer
var list_vbox: VBoxContainer
var hint_label: Label
var action_buttons: Dictionary = {}
var notice_label: Label
var reasons_label: Label
var confirm_row: HBoxContainer
var confirm_label: Label
var confirm_yes_button: Button
var confirm_no_button: Button

var _group: ButtonGroup = ButtonGroup.new()
## The case selected (its loan number), 0 for none.
var selected_id: int = 0
## The decisive action waiting for the player's yes, or -1.
var pending_action: int = -1
var _notice: String = ""
## Whether the first-case explanation is showing this visit.
var _explaining: bool = false

func _ready() -> void:
	visible = false
	_build()

# --- building -----------------------------------------------------------------------

func _build() -> void:
	vbox.add_theme_constant_override("separation", 6)
	var header := HBoxContainer.new()
	vbox.add_child(header)
	title_label = Label.new()
	title_label.text = TITLE_TEXT
	title_label.theme_type_variation = &"HeaderLabel"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title_label)
	close_button = Button.new()
	close_button.text = "Close"
	close_button.pressed.connect(_on_close_pressed)
	header.add_child(close_button)
	actions_label = _make_label(true)
	actions_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(actions_label)
	explanation_label = _make_label(true)
	explanation_label.text = FIRST_CASE_TEXT
	explanation_label.visible = false
	vbox.add_child(explanation_label)
	list_scroll = ScrollContainer.new()
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(list_scroll)
	list_vbox = VBoxContainer.new()
	list_vbox.add_theme_constant_override("separation", 4)
	list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(list_vbox)
	hint_label = _make_label(false)
	hint_label.visible = false
	vbox.add_child(hint_label)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 4)
	vbox.add_child(grid)
	for action in ACTION_ORDER:
		var button := Button.new()
		var action_text: String = ACTION_LABELS[action]
		button.text = action_text
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_on_action_pressed.bind(action))
		grid.add_child(button)
		action_buttons[action] = button
	notice_label = _make_label(false)
	notice_label.visible = false
	vbox.add_child(notice_label)
	reasons_label = _make_label(true)
	reasons_label.visible = false
	vbox.add_child(reasons_label)
	confirm_row = HBoxContainer.new()
	confirm_row.visible = false
	vbox.add_child(confirm_row)
	confirm_label = _make_label(false)
	confirm_label.custom_minimum_size.x = TEXT_WIDTH - 170.0
	confirm_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	confirm_row.add_child(confirm_label)
	confirm_yes_button = Button.new()
	confirm_yes_button.text = "Yes, do it"
	confirm_yes_button.pressed.connect(_on_confirm_yes)
	confirm_row.add_child(confirm_yes_button)
	confirm_no_button = Button.new()
	confirm_no_button.text = "No"
	confirm_no_button.pressed.connect(_on_confirm_no)
	confirm_row.add_child(confirm_no_button)
	for label: Label in [actions_label, explanation_label, hint_label, notice_label, reasons_label, confirm_label]:
		label.minimum_size_changed.connect(_fit_list)
	panel.minimum_size_changed.connect(_fit_list)

func _make_label(muted: bool) -> Label:
	var label := Label.new()
	if muted:
		label.theme_type_variation = &"MutedLabel"
	label.add_theme_font_size_override("font_size", BODY_FONT_SIZE)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = TEXT_WIDTH
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label

# --- text (static, so tests and other screens can read it without a screen) ------------

## "Maria Chen — auto loan, $20,000" over "15 days late · Act by Thu 8 Jan · Contacted".
static func row_text(loan: BookedLoan, servicing: LoanServicing, today: int) -> String:
	return "%s — %s loan, %s\n%s · Act by %s · %s" % [
		loan.borrower, loan.purpose.to_lower(), LoanApplication.dollars(loan.amount),
		days_late_text(loan, today), act_by_text(loan), servicing.history_text(loan.loan_id)]

## How late the payment is by the calendar: the days reported at the late notice,
## and every calendar day since.
static func days_late_text(loan: BookedLoan, today: int) -> String:
	var since := maxi(0, GameClock.date_of_day(today) - GameClock.date_of_day(loan.late_day))
	return "%d days late" % (loan.days_late + since)

## The last business day the case can be acted on, as a date ("Thu 8 Jan").
static func act_by_text(loan: BookedLoan) -> String:
	return BankCalendar.short_text(GameClock.date_of_day(LoanServicing.last_day(loan)))

# --- showing -------------------------------------------------------------------------

## Opens the screen on today's cases. The first time it opens with a case in it,
## the explanation shows (once: the flag is saved with the servicing section).
func show_screen() -> void:
	pending_action = -1
	_notice = ""
	var cases := LoanServicing.attention_cases(GameClock.day)
	_explaining = false
	if not cases.is_empty() and not LoanRole.servicing.explained:
		_explaining = true
		LoanRole.servicing.explained = true
	selected_id = 0
	refresh()
	visible = true
	if close_button != null:
		close_button.grab_focus()

func hide_screen() -> void:
	visible = false

func _on_close_pressed() -> void:
	hide_screen()
	closed.emit()

## Rebuilds everything from the model.
func refresh() -> void:
	var servicing := LoanRole.servicing
	var today := GameClock.day
	var cases := LoanServicing.attention_cases(today)
	actions_label.text = ACTIONS_TODAY_TEXT % [servicing.actions_today(today), LoanConfig.SERVICING_DAILY_CAP]
	explanation_label.visible = _explaining and not cases.is_empty()
	# The list: one selectable row per case.
	for child in list_vbox.get_children():
		list_vbox.remove_child(child)
		child.queue_free()
	_group = ButtonGroup.new()
	var found := false
	for loan in cases:
		if loan.loan_id == selected_id:
			found = true
	if not found:
		selected_id = cases[0].loan_id if not cases.is_empty() else 0
	if cases.is_empty():
		var none := _make_label(true)
		none.text = NONE_TEXT if LoanServicing.is_loan_officer_today() else LoanServicing.refusal_text(LoanServicing.Refusal.NOT_LOAN_OFFICER)
		list_vbox.add_child(none)
	for loan in cases:
		var row := Button.new()
		row.toggle_mode = true
		row.button_group = _group
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.add_theme_font_size_override("font_size", 14)
		row.custom_minimum_size.y = ROW_HEIGHT
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.text = row_text(loan, servicing, today)
		row.set_pressed_no_signal(loan.loan_id == selected_id)
		row.pressed.connect(_on_row_pressed.bind(loan.loan_id))
		list_vbox.add_child(row)
	_update_detail()
	_fit_list.call_deferred()

func _selected_loan() -> BookedLoan:
	for loan in LoanServicing.attention_cases(GameClock.day):
		if loan.loan_id == selected_id:
			return loan
	return null

func _on_row_pressed(loan_id: int) -> void:
	selected_id = loan_id
	pending_action = -1
	_notice = ""
	_update_detail()
	_fit_list.call_deferred()

## The hint (after a contact), the buttons with their reasons, and the notice or
## the confirmation.
func _update_detail() -> void:
	var loan := _selected_loan()
	var servicing := LoanRole.servicing
	var today := GameClock.day
	hint_label.visible = false
	if loan != null and servicing.actions_for(loan.loan_id).has(LoanServicing.Action.CONTACT):
		var hint := LoanServicing.hint_for(loan)
		var hint_text: String = hint["text"]
		hint_label.text = CONTACT_PREFIX + hint_text
		hint_label.visible = hint_text != ""
	var confirming := pending_action != -1
	var reasons: Dictionary = {}
	for action in ACTION_ORDER:
		var button: Button = action_buttons[action]
		var reason := ""
		if loan == null:
			reason = CHOOSE_TEXT
		else:
			var why := servicing.refusal(loan, action, today)
			if why != LoanServicing.Refusal.NONE:
				reason = LoanServicing.refusal_text(why)
		button.disabled = reason != "" or confirming
		button.tooltip_text = reason
		if reason != "":
			if not reasons.has(reason):
				reasons[reason] = PackedStringArray()
			var labels: PackedStringArray = reasons[reason]
			var action_name: String = ACTION_LABELS[action]
			labels.append(action_name)
			reasons[reason] = labels
	reasons_label.text = _reason_lines(reasons)
	reasons_label.visible = not confirming and reasons_label.text != ""
	notice_label.text = _notice
	notice_label.visible = not confirming and _notice != ""
	confirm_row.visible = confirming
	if confirming and loan != null:
		var template := CONFIRM_PLAN_TEXT if pending_action == LoanServicing.Action.PAYMENT_PLAN else CONFIRM_COLLECTIONS_TEXT
		confirm_label.text = template % loan.borrower
	elif confirming:
		confirm_label.text = ""

## One line per distinct reason: "Contact the borrower, Send a reminder: reason",
## or just the reason when it is the same for all four.
func _reason_lines(reasons: Dictionary) -> String:
	if reasons.size() == 1:
		for reason: String in reasons:
			var labels: PackedStringArray = reasons[reason]
			if labels.size() == ACTION_ORDER.size():
				return reason
	var lines := PackedStringArray()
	for reason: String in reasons:
		var labels: PackedStringArray = reasons[reason]
		lines.append("%s: %s" % [", ".join(labels), reason])
	return "\n".join(lines)

## The reason an action is disabled for the selected case, or "" if it may be taken.
func reason_for(action: LoanServicing.Action) -> String:
	var button: Button = action_buttons[action]
	return button.tooltip_text

# --- actions ---------------------------------------------------------------------------

func _on_action_pressed(action: LoanServicing.Action) -> void:
	if _selected_loan() == null:
		return
	if LoanServicing.is_decisive(action):
		# They can't be undone: ask first.
		pending_action = action
		_notice = ""
		_update_detail()
		_fit_list.call_deferred()
		return
	_take(action)

func _on_confirm_yes() -> void:
	var action := pending_action as LoanServicing.Action
	pending_action = -1
	_take(action)

func _on_confirm_no() -> void:
	pending_action = -1
	_notice = ""
	_update_detail()
	_fit_list.call_deferred()

## Takes the action through the model; only a neutral line comes back.
func _take(action: LoanServicing.Action) -> void:
	var loan := _selected_loan()
	if loan == null:
		return
	var record := LoanRole.servicing.act(loan, action, GameClock.day)
	if record == null:
		_notice = LoanServicing.refusal_text(LoanRole.servicing.refusal(loan, action, GameClock.day))
	else:
		_notice = DONE_TEXT
		action_taken.emit(loan.loan_id, action)
	refresh()

# --- fitting ---------------------------------------------------------------------------

## The list's area: as tall as its rows, but never so tall that the panel passes
## MAX_PANEL_HEIGHT (at least one row shows); a longer list scrolls inside it.
func _fit_list() -> void:
	if not is_inside_tree() or list_scroll == null:
		return
	var rows_height := list_vbox.get_combined_minimum_size().y
	var without_list := panel.get_combined_minimum_size().y - list_scroll.custom_minimum_size.y
	var room := MAX_PANEL_HEIGHT - without_list
	var height := clampf(rows_height, 0.0, maxf(room, minf(rows_height, ROW_HEIGHT)))
	if not is_equal_approx(list_scroll.custom_minimum_size.y, height):
		list_scroll.custom_minimum_size.y = height

## Every visible line of text on the screen (labels and buttons), for tests.
func visible_text() -> String:
	var found := PackedStringArray()
	_collect_text(panel, found)
	return "\n".join(found)

func _collect_text(node: Node, found: PackedStringArray) -> void:
	if node is Control and not (node as Control).visible:
		return
	if node is Label:
		found.append((node as Label).text)
	elif node is Button:
		found.append((node as Button).text)
	for child in node.get_children():
		_collect_text(child, found)
