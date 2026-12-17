extends Node

## Autoload singleton: the player's shift, whatever the role. Every desk's
## clock-in and clock-out is reported here (teller_room.gd connects each
## role screen's own shift_clocked_in/out signals to report_clock_in/out()),
## so shared code like ShiftSlotAdapter listens to one signal with the role
## in it instead of to each role's screen.
##
## Role selection (Role_Selection_Design.md): the player's role is SAVED
## (current_role) and sticks every day until they change it. Each Opening
## (new_day()) makes it today's role (role_today); a change waiting for the
## next morning (next_role) is applied first. Clocking in never changes the
## saved role. A promotion to Branch Manager sets it to Branch Manager and a
## demotion to Loan Officer. The roles whose first day has been worked are
## saved too (first_days_done, marked at End of Day).
##
## Test-only fallback: with no role saved (current_role NONE, as in a fresh
## test career), today's role is the first role clocked in at since
## new_day(), as before role selection. In the real game a role is always
## chosen before the room's day starts (the role select screen).
##
## on_shift and role_today are mid-day state; current_role, next_role and
## first_days_done are career state (save_data()/load_data(), CareerReset).

enum Role { NONE, TELLER, LOAN_OFFICER, BRANCH_MANAGER }

signal clocked_in(role: Role)
signal clocked_out(role: Role)

## The names roles are saved by (never the enum's numbers).
const ROLE_NAMES: Dictionary[Role, String] = {
	Role.TELLER: "teller",
	Role.LOAN_OFFICER: "loan_officer",
	Role.BRANCH_MANAGER: "branch_manager",
}

## The roles by their names on screen (the cards, the HUD, the notices).
const ROLE_TITLES: Dictionary[Role, String] = {
	Role.TELLER: "Teller",
	Role.LOAN_OFFICER: "Loan Officer",
	Role.BRANCH_MANAGER: "Branch Manager",
}

## Said when a desk is not for today's role (the room's notice, a clock-in
## button's error). %s: today's role.
const WRONG_ROLE_TEXT: String = "You're working as a %s today. Change your role on the staff schedule board."

## Today's role: the saved role from Opening (or, with none saved, the first
## role clocked in at today).
var role_today: Role = Role.NONE
## The role the player is clocked in as now (NONE off shift).
var on_shift: Role = Role.NONE
## The saved role, worked every day until changed (NONE: none chosen yet).
var current_role: Role = Role.NONE
## A role change waiting for the next morning (NONE: no change).
var next_role: Role = Role.NONE
## The roles whose first day has been worked (marked at End of Day).
var first_days_done: Array[Role] = []

func _ready() -> void:
	# The other autoloads exist from the start, before any is in the tree, so
	# these connect once for the whole game: loading a save never changes them.
	XPManager.branch_manager_unlocked.connect(_on_branch_manager_unlocked)
	XPManager.branch_manager_demoted.connect(_on_branch_manager_demoted)
	DayFlow.day_ended.connect(_on_day_ended)

func reset() -> void:
	role_today = Role.NONE
	on_shift = Role.NONE
	current_role = Role.NONE
	next_role = Role.NONE
	first_days_done.clear()

## A new day (Opening): a change waiting for the morning is applied, and the
## saved role is today's. With no role saved, today's role is chosen again
## at the next clock-in (the test-only fallback).
func new_day() -> void:
	if next_role != Role.NONE:
		current_role = next_role
		next_role = Role.NONE
	role_today = current_role

## The role select screen's pick: the saved role from now on (any change
## waiting for the morning is dropped). The day being started takes it at
## Opening (new_day()).
func choose_role(role: Role) -> void:
	current_role = role
	next_role = Role.NONE

## The staff schedule board's pick: the role from the next morning. Picking
## the saved role again cancels a change waiting (next_role NONE). Today's
## role and the saved one don't change; Opening applies it (new_day()).
func set_next_role(role: Role) -> void:
	next_role = Role.NONE if role == current_role else role

## The role the next day will use: a change waiting for the morning, else
## the saved role (NONE with none saved).
func role_for_tomorrow() -> Role:
	return next_role if next_role != Role.NONE else current_role

func role_title(role: Role) -> String:
	return ROLE_TITLES.get(role, "")

## Whether the player has yet to work a day as `role`.
func is_first_day(role: Role) -> bool:
	return role != Role.NONE and not first_days_done.has(role)

## Why the player may not start work as `role` today ("" when they may): a
## desk only starts work for today's role (WRONG_ROLE_TEXT), which also keeps
## a second desk from being clocked in on the same day. Never refused with no
## role for today yet (the tests-only fallback: the first clock-in decides),
## nor for a role the player has not unlocked (that desk says what it needs).
func clock_in_refusal(role: Role) -> String:
	if role_today == Role.NONE or role_today == role or not _is_unlocked(role):
		return ""
	return WRONG_ROLE_TEXT % role_title(role_today)

func _is_unlocked(role: Role) -> bool:
	match role:
		Role.TELLER:
			return true
		Role.LOAN_OFFICER:
			return XPManager.is_loan_officer_unlocked or XPManager.is_branch_manager_unlocked
		Role.BRANCH_MANAGER:
			return XPManager.is_branch_manager_unlocked
	return false

func is_on_shift() -> bool:
	return on_shift != Role.NONE

## Clocking in starts work; it never changes the saved role. Only with no
## role saved does the first clock-in of the day decide today's role.
func report_clock_in(role: Role) -> void:
	on_shift = role
	if role_today == Role.NONE:
		role_today = role
	clocked_in.emit(role)

func report_clock_out(role: Role) -> void:
	if on_shift == role:
		on_shift = Role.NONE
	clocked_out.emit(role)

# --- promotion, demotion and the end of the day ----------------------------------

## A promotion makes the player a Branch Manager from now on (the branch is
## rebuilt around it at once, so no other role has a desk).
func _on_branch_manager_unlocked() -> void:
	current_role = Role.BRANCH_MANAGER
	next_role = Role.NONE

## A demotion (only at End of Day) makes them a Loan Officer from the next day.
func _on_branch_manager_demoted() -> void:
	current_role = Role.LOAN_OFFICER
	next_role = Role.NONE

## The day's role has had its first day (saved with the End of Day).
func _on_day_ended() -> void:
	if is_first_day(role_today):
		first_days_done.append(role_today)

# --- saving --------------------------------------------------------------------

static func role_name(role: Role) -> String:
	return ROLE_NAMES.get(role, "")

static func role_from_name(text: String) -> Role:
	for role: Role in ROLE_NAMES:
		if ROLE_NAMES[role] == text:
			return role
	return Role.NONE

func save_data() -> Dictionary:
	var done: Array[String] = []
	for role: Role in first_days_done:
		done.append(role_name(role))
	return {
		"role": role_name(current_role),
		"next_role": role_name(next_role),
		"first_days_done": done,
	}

## A career saved before role selection (no section, format version 1 or 2)
## gets one from its unlocks: a Branch Manager stays one, anyone else is a
## Teller, and every role the career had unlocked has had its first day.
## Called by SaveGame.restore() after XPManager's flags are loaded.
func load_data(data: Dictionary) -> void:
	first_days_done.clear()
	if data.is_empty():
		current_role = Role.BRANCH_MANAGER if XPManager.is_branch_manager_unlocked else Role.TELLER
		next_role = Role.NONE
		first_days_done.append(Role.TELLER)
		if XPManager.is_loan_officer_unlocked or XPManager.is_branch_manager_unlocked:
			first_days_done.append(Role.LOAN_OFFICER)
		if XPManager.is_branch_manager_unlocked:
			first_days_done.append(Role.BRANCH_MANAGER)
		return
	current_role = role_from_name(SaveGame.string_of(data, "role", ""))
	next_role = role_from_name(SaveGame.string_of(data, "next_role", ""))
	for value: Variant in SaveGame.array_of(data, "first_days_done"):
		var role := role_from_name(str(value)) if value is String else Role.NONE
		if role != Role.NONE and not first_days_done.has(role):
			first_days_done.append(role)
