extends Control
class_name BranchManagerScreen

## Branch Manager desk task screen (Phase 5f). Mirrors
## loan_officer_screen.gd's clock-in/out + shift-summary shell — no drawer
## to count, so clocking in starts the shift immediately — but instead of
## one repeated task, the shift's "work" is a menu of three independent
## screens from 5c/5d/5e, each instanced once here and reopened as many
## times as the player wants during the shift:
##
## - StaffSchedulingScreen (5c) has no Score/Reputation/XP consequence yet
##   (scheduling doesn't affect anything else yet — a later step once
##   scheduling connects to actual shift outcomes), so there's nothing to
##   tally from it. This screen just notes whether a schedule was
##   confirmed this shift, read directly off ScheduleManager's own
##   schedule_confirmed signal rather than adding a redundant one just for
##   that.
## - ApprovalsScreen (5d) emits review_completed once per override/flag
##   action — potentially several times in one visit. It grades itself
##   (its own _selected_record gets consumed to null right after applying
##   consequences, so a stray repeat signal can't reapply them).
## - VaultReconciliationScreen (5e) emits count_submitted(total) once per
##   Submit press — this screen does NOT grade itself (same "just count
##   and report" shape as DrawerCountScreen); this hub owns grading via
##   _on_vault_count_submitted() below, guarded by
##   _awaiting_vault_reconciliation_result the same way teller_screen.gd's
##   pending_drawer_count_purpose one-shot-consumes DrawerCountScreen's
##   count_submitted. Without that guard, repeatedly pressing Submit on an
##   already-open VaultReconciliationScreen would reapply Score/
##   Reputation/XP every single click.
##
## HiringScreen (NPC coworkers, step 5) gets its "Hire Staff" button only
## while a desk is vacant (HiringManager.vacancies()); clock-in has
## HiringManager generate candidates (begin_shift()), and its hire_completed
## points join the shift total like review_completed's.
##
## review_completed/_on_vault_count_submitted plus each screen's closed
## signal (needed here for the first time — a caller now exists to react
## to it) are how this hub tallies a running shift total and knows when to
## bring its own menu back, the same way loan_officer_screen.gd reacts to
## LoanReviewScreen's decision_graded/closed.

## teller_room.gd shows the one-time orientation letter off this.
signal shift_clocked_in
## After the clock-out summary is ready; teller_room.gd saves the career.
signal shift_clocked_out

@onready var main_panel: PanelContainer = $Panel
@onready var schedule_staff_button: Button = $Panel/VBox/ScheduleStaffButton
@onready var review_staff_button: Button = $Panel/VBox/ReviewStaffButton
## Only shown while a desk is vacant (HiringManager.vacancies()), naming it.
@onready var hire_staff_button: Button = $Panel/VBox/HireStaffButton
@onready var review_approvals_button: Button = $Panel/VBox/ReviewApprovalsButton
@onready var vault_reconciliation_button: Button = $Panel/VBox/VaultReconciliationButton
## Cash orders from the Federal Reserve Bank (CashOrdersScreen, VaultManager).
@onready var cash_orders_button: Button = $Panel/VBox/CashOrdersButton
@onready var cash_orders_screen: CashOrdersScreen = $CashOrdersScreen
@onready var clock_in_button: Button = $Panel/VBox/ClockInButton
@onready var clock_out_button: Button = $Panel/VBox/ClockOutButton
@onready var error_label: Label = $Panel/VBox/ErrorLabel
@onready var close_button: Button = $Panel/VBox/CloseButton

@onready var staff_scheduling_screen: StaffSchedulingScreen = $StaffSchedulingScreen
@onready var approvals_screen: ApprovalsScreen = $ApprovalsScreen
@onready var vault_reconciliation_screen: VaultReconciliationScreen = $VaultReconciliationScreen
@onready var staff_review_screen: StaffReviewScreen = $StaffReviewScreen
@onready var hiring_screen: HiringScreen = $HiringScreen

@onready var shift_summary_panel: PanelContainer = $ShiftSummaryPanel
@onready var shift_start_time_label: Label = $ShiftSummaryPanel/VBox/StartTimeLabel
@onready var shift_end_time_label: Label = $ShiftSummaryPanel/VBox/EndTimeLabel
@onready var shift_actions_completed_label: Label = $ShiftSummaryPanel/VBox/ActionsCompletedLabel
@onready var shift_schedule_label: Label = $ShiftSummaryPanel/VBox/ScheduleLabel
@onready var shift_score_label: Label = $ShiftSummaryPanel/VBox/PointsHBox/ShiftScoreLabel
@onready var shift_total_score_label: Label = $ShiftSummaryPanel/VBox/TotalsHBox/TotalScoreLabel
@onready var shift_reputation_label: Label = $ShiftSummaryPanel/VBox/ReputationLabel
@onready var shift_xp_label: Label = $ShiftSummaryPanel/VBox/PointsHBox/ShiftXPLabel
@onready var shift_total_xp_label: Label = $ShiftSummaryPanel/VBox/TotalsHBox/TotalXPLabel
## Branch and Staff Review sit side by side so the summary stays within the
## 648px window.
@onready var shift_branch_label: Label = $ShiftSummaryPanel/VBox/SectionsHBox/BranchVBox/BranchLabel
@onready var shift_staff_review_label: Label = $ShiftSummaryPanel/VBox/SectionsHBox/StaffReviewVBox/StaffReviewLabel
@onready var shift_summary_done_button: Button = $ShiftSummaryPanel/VBox/DoneButton

enum ShiftState { CLOCKED_OUT, CLOCKED_IN }

var shift_state: ShiftState = ShiftState.CLOCKED_OUT

var shift_start_time: String = ""

## Set right before opening VaultReconciliationScreen, consumed (reset to
## false) the moment its first count_submitted after that is graded — the
## same one-shot pattern teller_screen.gd's pending_drawer_count_purpose
## uses for DrawerCountScreen. See _on_vault_count_submitted(). Guards
## against spamming Submit within a single visit.
var _awaiting_vault_reconciliation_result: bool = false

## Separate from the one-shot guard above — that one stops a rapid-click
## spam within a single visit, but nothing stopped closing and reopening
## VaultReconciliationScreen repeatedly across the same shift, resubmitting
## the same always-correct expected-vault answer for another full
## Score/Reputation/XP grant each time (a real bank only reconciles its
## vault once per shift, not on demand). This is that per-shift cap: set
## true the moment a vault count is actually graded, reset false at the
## start of the next shift in _begin_shift(). Checked before a visit is
## even allowed to start (_on_vault_reconciliation_button_pressed()), not
## just before grading, so a second visit doesn't get a false "not yet
## graded" read on _awaiting_vault_reconciliation_result.
var _vault_reconciled_this_shift: bool = false

## Dual control (VaultDualControl): the reconciliation opens at the vault
## door, from teller_room.gd (open_vault_reconciliation()), once a witness
## is there; this is who. Closing it closes this screen and emits
## vault_visit_closed, so the witness walks back.
var _vault_witness: String = ""
var _vault_opened_at_door: bool = false
signal vault_visit_closed

## Game minutes staff spent away at the vault this shift, by name
## (VaultDualControl.witness_returned): the Branch summary's last line.
var shift_vault_minutes: Dictionary[String, float] = {}

var actions_completed: int = 0
var schedule_confirmed_this_shift: bool = false
var shift_score_total: int = 0
var shift_reputation_total: int = 0
var shift_xp_total: int = 0

## Every staff history record (HistoryManager.staff_record_added) made
## between this shift's clock-in and clock-out — the "Branch" section of
## the summary is built from these. Collected as they arrive rather than
## filtered from HistoryManager.records afterwards, so its staff-record cap
## can't drop part of a long shift.
var shift_staff_records: Array[DecisionRecord] = []

## This shift's staff reviews for the summary's "Staff Review" section:
## reviewed / fair / unfair_reports / ignored counts and the points they
## earned or cost (score, reputation, xp — ignored items' penalty included).
var shift_review_stats: Dictionary = {}

func _ready() -> void:
	HistoryManager.staff_record_added.connect(_on_staff_record_added)
	visible = false
	close_button.pressed.connect(_on_close_button_pressed)
	clock_in_button.pressed.connect(_on_clock_in_button_pressed)
	clock_out_button.pressed.connect(_on_clock_out_button_pressed)
	schedule_staff_button.pressed.connect(_on_schedule_staff_button_pressed)
	review_staff_button.pressed.connect(_on_review_staff_button_pressed)
	hire_staff_button.pressed.connect(_on_hire_staff_button_pressed)
	review_approvals_button.pressed.connect(_on_review_approvals_button_pressed)
	vault_reconciliation_button.pressed.connect(_on_vault_reconciliation_button_pressed)
	cash_orders_button.pressed.connect(_on_cash_orders_button_pressed)
	shift_summary_done_button.pressed.connect(_on_shift_summary_done_pressed)

	staff_scheduling_screen.closed.connect(_on_sub_screen_closed)
	staff_review_screen.closed.connect(_on_sub_screen_closed)
	hiring_screen.closed.connect(_on_sub_screen_closed)
	approvals_screen.closed.connect(_on_sub_screen_closed)
	vault_reconciliation_screen.closed.connect(_on_sub_screen_closed)
	cash_orders_screen.closed.connect(_on_sub_screen_closed)

	approvals_screen.review_completed.connect(_on_activity_completed)
	staff_review_screen.review_completed.connect(_on_activity_completed)
	hiring_screen.hire_completed.connect(_on_activity_completed)
	StaffReviewManager.review_decided.connect(_on_staff_review_decided)
	_reset_review_stats()
	vault_reconciliation_screen.count_submitted.connect(_on_vault_count_submitted)
	ScheduleManager.schedule_confirmed.connect(_on_schedule_confirmed)

	_update_shift_controls()

func show_screen() -> void:
	visible = true
	get_tree().paused = true
	_show_main_panel()

func hide_screen() -> void:
	visible = false
	get_tree().paused = false

func _on_close_button_pressed() -> void:
	hide_screen()

func _show_main_panel() -> void:
	shift_summary_panel.visible = false
	main_panel.visible = true
	# A sub-screen may have opened or filled a vacancy (Hire Staff).
	_update_shift_controls()

## No new shifts from Closing (BusinessDay.can_start_shift()).
func _on_clock_in_button_pressed() -> void:
	# A desk only starts work for today's role (PlayerShift.clock_in_refusal()).
	var role_refusal := PlayerShift.clock_in_refusal(PlayerShift.Role.BRANCH_MANAGER)
	if role_refusal != "":
		error_label.text = role_refusal
		error_label.visible = true
		return
	if not BusinessDay.can_start_shift():
		error_label.text = BusinessDay.CLOCK_IN_REFUSED_TEXT
		error_label.visible = true
		return
	error_label.visible = false
	_begin_shift()

func _begin_shift() -> void:
	shift_state = ShiftState.CLOCKED_IN
	shift_start_time = GameClock.timestamp()
	_awaiting_vault_reconciliation_result = false
	_vault_reconciled_this_shift = false
	shift_vault_minutes.clear()
	actions_completed = 0
	schedule_confirmed_this_shift = false
	shift_score_total = 0
	shift_reputation_total = 0
	shift_xp_total = 0
	shift_staff_records.clear()
	_reset_review_stats()
	# Rejected vacancies get new candidates; every vacancy has some waiting.
	HiringManager.begin_shift()
	_update_shift_controls()
	shift_clocked_in.emit()

func _reset_review_stats() -> void:
	shift_review_stats = {"reviewed": 0, "fair": 0, "unfair_reports": 0, "ignored": 0, "score": 0, "reputation": 0, "xp": 0}

func _on_staff_record_added(record: DecisionRecord) -> void:
	if shift_state == ShiftState.CLOCKED_IN:
		shift_staff_records.append(record)

## Counts for the summary; the points themselves reach the shift totals
## through staff_review_screen.review_completed (_on_activity_completed()).
func _on_staff_review_decided(result: Dictionary) -> void:
	if shift_state != ShiftState.CLOCKED_IN:
		return
	shift_review_stats["reviewed"] += 1
	if result["fair"]:
		shift_review_stats["fair"] += 1
	if result["unfair_report"]:
		shift_review_stats["unfair_reports"] += 1
	shift_review_stats["score"] += result["score"]
	shift_review_stats["reputation"] += result["reputation"]
	shift_review_stats["xp"] += result["xp"]

func _on_schedule_staff_button_pressed() -> void:
	main_panel.visible = false
	staff_scheduling_screen.show_screen()

func _on_review_staff_button_pressed() -> void:
	main_panel.visible = false
	staff_review_screen.show_screen()

func _on_hire_staff_button_pressed() -> void:
	main_panel.visible = false
	hiring_screen.show_screen()

func _on_review_approvals_button_pressed() -> void:
	main_panel.visible = false
	approvals_screen.show_screen()

func _on_cash_orders_button_pressed() -> void:
	main_panel.visible = false
	cash_orders_screen.show_screen()

## Blocks starting a new visit at all once this shift's one allowed
## reconciliation has already been graded — see
## _vault_reconciled_this_shift's doc comment. The button itself is also
## disabled for the same reason (_update_shift_controls()), but this
## explicit check is the authoritative guard, the same "don't just trust
## the UI state" approach _on_teller_desk_interacted() etc. use in
## teller_room.gd.
##
## Under dual control the hub's button only points to the vault door (it's
## disabled); the count itself opens there, with a witness
## (open_vault_reconciliation()).
func _on_vault_reconciliation_button_pressed() -> void:
	if _vault_reconciled_this_shift or _vault_witness == "":
		return
	main_panel.visible = false
	_awaiting_vault_reconciliation_result = true
	vault_reconciliation_screen.show_screen()

## Opens the vault count at the vault door, witnessed by `witness`
## (teller_room.gd, once both are there). Once a shift, on shift only.
func open_vault_reconciliation(witness: String) -> void:
	if not is_clocked_in() or _vault_reconciled_this_shift or witness.strip_edges() == "":
		return
	_vault_witness = witness
	_vault_opened_at_door = true
	visible = true
	get_tree().paused = true
	shift_summary_panel.visible = false
	_on_vault_reconciliation_button_pressed()

## Staff time away at the vault (VaultDualControl.witness_returned), counted
## while this shift is on.
func note_staff_vault_time(staff_name: String, minutes: float) -> void:
	if is_clocked_in():
		var so_far: float = shift_vault_minutes.get(staff_name, 0.0)
		shift_vault_minutes[staff_name] = so_far + minutes

## Shared by ApprovalsScreen's review_completed and this hub's own
## _on_vault_count_submitted() below — both hand it (score_delta,
## reputation_delta, xp_delta) in the same shape loan_review_screen.gd's
## decision_graded does, so one handler covers both. Each screen stays
## open after firing this (the player may keep working), so `closed`
## below is what actually returns to this hub's menu.
func _on_activity_completed(score_delta: int, reputation_delta: int, xp_delta: int) -> void:
	actions_completed += 1
	shift_score_total += score_delta
	shift_reputation_total += reputation_delta
	shift_xp_total += xp_delta

## Fires every time Submit is pressed on VaultReconciliationScreen, but
## _awaiting_vault_reconciliation_result makes sure only the first press
## after opening it actually grades anything — VaultReconciliationScreen
## itself never disables its own Submit button, so without this guard
## every subsequent click would reapply Score/Reputation/XP for the same
## already-submitted count. Owns its own categorization (mirroring
## teller_screen.gd's _categorize_discrepancy() for DrawerCountScreen)
## rather than trusting VaultReconciliationScreen's own — that screen's
## copy exists only to decide its own status_label text.
func _on_vault_count_submitted(total_cents: int) -> void:
	if not _awaiting_vault_reconciliation_result:
		return
	_awaiting_vault_reconciliation_result = false
	_vault_reconciled_this_shift = true
	_update_shift_controls()

	var discrepancy_cents := total_cents - VaultManager.expected_cents
	var excess_bills := vault_reconciliation_screen.get_excess_bill_count()
	var discrepancy_result := _categorize_vault_discrepancy(discrepancy_cents, excess_bills)
	var result_label := _vault_discrepancy_result_label(discrepancy_result)

	var score := _vault_score_for_result(discrepancy_result)
	var reputation_delta := _vault_reputation_for_result(discrepancy_result)
	var xp := score * XPManager.XP_PER_SCORE_POINT

	ScoreManager.add_shift_score(score)
	ReputationManager.add_reputation(reputation_delta)
	XPManager.add_shift_xp(score)

	HistoryManager.add_record(DecisionRecord.Role.BRANCH_MANAGER, "Vault reconciliation: %s (discrepancy %s) — dual control: you and %s" % [result_label, MoneyMath.format(discrepancy_cents), _vault_witness], result_label)
	# The Regional Manager's review counts the days the vault was reconciled.
	RegionalManager.note_vault_result(discrepancy_result)

	_on_activity_completed(score, reputation_delta, xp)

## Mirrors VaultReconciliationScreen._categorize_discrepancy() exactly —
## kept as its own copy here (rather than calling into the screen) the
## same way teller_screen.gd owns its own copy for DrawerCountScreen
## rather than reading DrawerCountScreen's.
func _categorize_vault_discrepancy(discrepancy_cents: int, excess_bills: int) -> VaultReconciliationScreen.DiscrepancyResult:
	if discrepancy_cents == 0 and excess_bills <= VaultReconciliationScreen.PERFECT_BILL_COUNT_TOLERANCE:
		return VaultReconciliationScreen.DiscrepancyResult.PERFECT
	elif absi(discrepancy_cents) <= VaultReconciliationScreen.MINOR_DISCREPANCY_THRESHOLD_CENTS and excess_bills <= VaultReconciliationScreen.MINOR_BILL_COUNT_TOLERANCE:
		return VaultReconciliationScreen.DiscrepancyResult.MINOR
	else:
		return VaultReconciliationScreen.DiscrepancyResult.MAJOR

func _vault_discrepancy_result_label(discrepancy_result: VaultReconciliationScreen.DiscrepancyResult) -> String:
	match discrepancy_result:
		VaultReconciliationScreen.DiscrepancyResult.PERFECT:
			return "Perfect"
		VaultReconciliationScreen.DiscrepancyResult.MINOR:
			return "Minor"
		_:
			return "Major"

## Reuses TellerScreen's exact Perfect/Minor/Major point values, same as
## VaultReconciliationScreen used to before it stopped grading itself —
## the vault's higher stakes are already expressed through
## VaultReconciliationScreen.MINOR_DISCREPANCY_THRESHOLD_CENTS (a "Major" vault
## discrepancy takes a much bigger dollar miss to earn than a "Major"
## drawer one), so inflating the point values on top of that would tune
## the same thing twice.
func _vault_score_for_result(discrepancy_result: VaultReconciliationScreen.DiscrepancyResult) -> int:
	match discrepancy_result:
		VaultReconciliationScreen.DiscrepancyResult.PERFECT:
			return TellerScreen.PERFECT_COUNT_SCORE
		VaultReconciliationScreen.DiscrepancyResult.MINOR:
			return TellerScreen.MINOR_DISCREPANCY_SCORE
		_:
			return TellerScreen.MAJOR_DISCREPANCY_SCORE

func _vault_reputation_for_result(discrepancy_result: VaultReconciliationScreen.DiscrepancyResult) -> int:
	match discrepancy_result:
		VaultReconciliationScreen.DiscrepancyResult.PERFECT:
			return TellerScreen.PERFECT_COUNT_REPUTATION
		VaultReconciliationScreen.DiscrepancyResult.MINOR:
			return TellerScreen.MINOR_DISCREPANCY_REPUTATION
		_:
			return TellerScreen.MAJOR_DISCREPANCY_REPUTATION

func _on_schedule_confirmed(_schedule: Dictionary) -> void:
	schedule_confirmed_this_shift = true

## The vault count opened at the vault door closes the whole screen (the
## player is at the vault, not at their desk) and lets the witness go.
func _on_sub_screen_closed() -> void:
	if _vault_opened_at_door:
		_vault_opened_at_door = false
		_vault_witness = ""
		hide_screen()
		vault_visit_closed.emit()
		return
	_show_main_panel()

## Gated on work, not time: the shift only ends once the vault has been
## reconciled (the old 45-second wall-clock minimum could just be waited out
## inside this paused screen). Scheduling and approvals stay optional.
func _on_clock_out_button_pressed() -> void:
	# Time slots: the shift runs until Closing (shared with every desk).
	var refusal := ShiftSlotAdapter.clock_out_refusal()
	if refusal != "":
		error_label.text = "Can't clock out yet — %s." % refusal
		error_label.visible = true
		return
	if not _vault_reconciled_this_shift:
		error_label.text = "Can't clock out yet — the vault hasn't been reconciled this shift."
		error_label.visible = true
		return
	error_label.visible = false
	_prepare_shift_summary()

func _prepare_shift_summary() -> void:
	var shift_end_time := GameClock.timestamp()

	# Serious staff mistakes left unreviewed are closed as ignored, at a
	# Reputation cost; minor/acceptable items carry over to the next shift.
	var ignored := StaffReviewManager.close_ignored_serious()
	var ignored_items: Array[StaffReviewItem] = ignored["items"]
	RegionalManager.note_serious_ignored(ignored_items)
	shift_review_stats["ignored"] = ignored["count"]
	shift_review_stats["reputation"] += ignored["reputation"]
	shift_reputation_total += ignored["reputation"]

	shift_start_time_label.text = "Start Time: %s" % shift_start_time
	shift_end_time_label.text = "End Time: %s" % shift_end_time
	shift_actions_completed_label.text = "Actions Completed: %d" % actions_completed
	shift_schedule_label.text = "Schedule Confirmed: %s" % ("Yes" if schedule_confirmed_this_shift else "No (no scoring impact either way)")
	shift_score_label.text = "Shift Score: %+d" % shift_score_total
	shift_total_score_label.text = "Total Score: %d" % ScoreManager.total_score
	shift_reputation_label.text = "Reputation: %+d (now %d)" % [shift_reputation_total, ReputationManager.reputation]
	shift_xp_label.text = "Shift XP: %+d" % shift_xp_total
	shift_total_xp_label.text = "Total XP: %d" % XPManager.total_xp
	shift_branch_label.text = branch_summary_text(shift_staff_records) + vault_time_summary(shift_vault_minutes)
	shift_staff_review_label.text = staff_review_summary_text(shift_review_stats, StaffReviewManager.queue.size())

	shift_state = ShiftState.CLOCKED_OUT
	main_panel.visible = false
	shift_summary_panel.visible = true
	_update_shift_controls()
	shift_clocked_out.emit()

## The Branch section's last line: staff time away at the vault, e.g.
## "At the vault: Walter Higgins 6 min" on a line of its own, or "" with
## none.
static func vault_time_summary(minutes_by_name: Dictionary[String, float]) -> String:
	if minutes_by_name.is_empty():
		return ""
	var parts: PackedStringArray = []
	for staff_name: String in minutes_by_name:
		parts.append("%s %d min" % [staff_name, roundi(minutes_by_name[staff_name])])
	return "\nAt the vault: %s" % ", ".join(parts)

## The summary's "Branch" section — report only, no points. One line per
## (desk, staff member) in desk order: customers served and mistakes for a
## teller window, decisions and how many were correct for a loan desk.
## Whoever is assigned to a desk is listed even with no work this shift; a
## desk reassigned mid-shift gets a line per person who worked it. The
## totals line keeps teller mistakes and wrong loan decisions separate.
## A loan decision is "correct" only when NpcLoanDeskWorker graded it BEST
## (the record's "Correct" label) — a PARTIAL call counts as wrong, the
## same definition as the worker's decision_made `correct` flag.
static func branch_summary_text(records: Array[DecisionRecord]) -> String:
	var slot_order: Array[String] = []
	for slot in ScheduleManager.get_desk_slots():
		slot_order.append(slot["name"])
	for record in records:
		if not slot_order.has(record.staff_slot):
			slot_order.append(record.staff_slot)

	var lines: PackedStringArray = []
	var total_served := 0
	var teller_mistakes := 0
	var wrong_loans := 0
	for slot_name in slot_order:
		var names: Array[String] = []
		var assigned := ScheduleManager.get_assigned(slot_name)
		if assigned != null:
			names.append(assigned.staff_name)
		for record in records:
			if record.staff_slot == slot_name and not names.has(record.staff_name):
				names.append(record.staff_name)
		if names.is_empty():
			# e.g. its staff member was terminated — the desk is closed.
			lines.append("%s — Unassigned" % slot_name)
		for staff_name in names:
			var done := 0
			var mistakes := 0
			var own: Array[DecisionRecord] = []
			for record in records:
				if record.staff_slot == slot_name and record.staff_name == staff_name:
					own.append(record)
					done += 1
					if record.grade_label == "Mistake":
						mistakes += 1
			if ScheduleManager.is_loan_slot(slot_name):
				wrong_loans += mistakes
				lines.append("%s — %s: %d decision%s, %d correct" % [slot_name, staff_name, done, "" if done == 1 else "s", done - mistakes])
			else:
				var ids := id_check_counts(own)
				# A customer refused for a bad ID wasn't served.
				var caught: int = ids["caught"]
				var served := done - caught
				total_served += served
				teller_mistakes += mistakes
				lines.append("%s — %s: %d served, %d mistake%s" % [slot_name, staff_name, served, mistakes, "" if mistakes == 1 else "s"])
				var needed: int = ids["needed"]
				if needed > 0:
					lines.append("IDs: %d checked, %d caught, %d skipped, %d missed" % [ids["checked"], ids["caught"], ids["skipped"], ids["missed"]])
	lines.append("Total: %d customer%s served by staff, %d teller mistake%s, %d wrong loan decision%s" % [
		total_served, "" if total_served == 1 else "s",
		teller_mistakes, "" if teller_mistakes == 1 else "s",
		wrong_loans, "" if wrong_loans == 1 else "s",
	])
	return "\n".join(lines)

## A staff teller's ID checks in `records` (KycPolicy.StaffCheck): needed
## (customers who had to show ID), checked (asked to see it: CHECKED, CAUGHT,
## MISSED), caught (bad IDs refused), skipped (SKIPPED, SKIPPED_BAD) and
## missed (bad IDs served either way: MISSED, SKIPPED_BAD).
static func id_check_counts(records: Array[DecisionRecord]) -> Dictionary:
	var counts := {"needed": 0, "checked": 0, "caught": 0, "skipped": 0, "missed": 0}
	for record in records:
		var check := record.staff_id_check
		if check == KycPolicy.StaffCheck.NOT_NEEDED:
			continue
		counts["needed"] += 1
		if check == KycPolicy.StaffCheck.CHECKED or check == KycPolicy.StaffCheck.CAUGHT or check == KycPolicy.StaffCheck.MISSED:
			counts["checked"] += 1
		if check == KycPolicy.StaffCheck.CAUGHT:
			counts["caught"] += 1
		if check == KycPolicy.StaffCheck.SKIPPED or check == KycPolicy.StaffCheck.SKIPPED_BAD:
			counts["skipped"] += 1
		if KycPolicy.is_bad_id_served(check):
			counts["missed"] += 1
	return counts

## The summary's "Staff Review" section.
static func staff_review_summary_text(stats: Dictionary, still_waiting: int) -> String:
	var lines: PackedStringArray = [
		"Reviewed: %d" % stats["reviewed"],
		"Fair calls: %d" % stats["fair"],
		"Unfair reports: %d" % stats["unfair_reports"],
		"Serious ignored: %d (still waiting: %d)" % [stats["ignored"], still_waiting],
		"Score %+d · Reputation %+d · XP %+d" % [stats["score"], stats["reputation"], stats["xp"]],
	]
	return "\n".join(lines)

func _on_shift_summary_done_pressed() -> void:
	_show_main_panel()

func _update_shift_controls() -> void:
	var clocked_in := shift_state == ShiftState.CLOCKED_IN
	clock_in_button.visible = not clocked_in
	clock_out_button.visible = clocked_in
	schedule_staff_button.disabled = not clocked_in
	review_staff_button.disabled = not clocked_in
	var vacancies := HiringManager.vacancies()
	hire_staff_button.visible = not vacancies.is_empty()
	hire_staff_button.disabled = not clocked_in
	hire_staff_button.text = hire_button_text(vacancies)
	review_approvals_button.disabled = not clocked_in
	cash_orders_button.disabled = not clocked_in
	vault_reconciliation_button.disabled = true
	vault_reconciliation_button.text = "Vault Reconciliation (Done This Shift)" if _vault_reconciled_this_shift else VAULT_AT_DOOR_TEXT

## The hub's (disabled) vault button until the count is done.
const VAULT_AT_DOOR_TEXT: String = "Vault Reconciliation — at the vault door, with a witness"

## "Hire Staff — Teller Window 2, Loan Desk".
static func hire_button_text(vacancies: Array[String]) -> String:
	return "Hire Staff — %s" % ", ".join(vacancies)

## For the room's HUD (teller_room.gd).
func is_clocked_in() -> bool:
	return shift_state == ShiftState.CLOCKED_IN

func is_vault_reconciled() -> bool:
	return _vault_reconciled_this_shift
