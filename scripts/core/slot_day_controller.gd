extends Node
class_name SlotDayController

## Starts and drives the room's time-slot day, so the room itself holds no
## slot code (placed by SlotWiring):
## - starts today's slots at Opening when the room is ready, and the next
##   day's after "Start Day N+1", waiting between slots for the card;
## - the entrance doormat: going home early is on the card between slots;
## - the debug skip-slot key (F3, DEBUG_SKIP_SLOT_ACTION; decision 4),
##   debug builds only (TellerRoom.debug_cheats_enabled);
## - the role select screen (RoleSelectScreen, Role Selection): once each time
##   a career comes into the room (a loaded save, or a new career), before
##   its first day here starts. A new career's comes after onboarding; a save
##   loaded at its End of Day gets it after "Start Day N+1". The pick is the
##   saved role (PlayerShift.choose_role()), the day starts with it, and the
##   career is saved at Opening. Off in tests unless a test turns it on;
## - the first-day hook (first_day_started): once a day has started, if its
##   role has not had its first day yet (PlayerShift.is_first_day()), the
##   signal says so. Nothing listens yet: a role's first-day scene will
##   connect here from its own folder (Teller or Loan) and call
##   Cutscenes.play(); this shared code never plays one itself;
## - day_started(role): after that hook, every started day with a role, for a
##   role's own opening (the Teller's security entry connects to it).

## A day has started (Opening, today's role known) and this is the player's
## first day in that role. Emitted once per day, never for a day with no role.
signal first_day_started(role: PlayerShift.Role)

## A day has started (Opening, today's role known), whether or not it is the
## player's first in the role. Emitted once per started day, after
## first_day_started, and never for a day with no role (the tests-only
## fallback). A role's own code connects here to open its day (the Teller's
## security entry); this shared code plays nothing itself.
signal day_started(role: PlayerShift.Role)

const DEBUG_SKIP_SLOT_ACTION: StringName = &"debug_skip_slot"
## The doormat's notice when pressed, and its prompt (TellerRoom builds the
## prompts and reads this one).
const GO_HOME_BETWEEN_SLOTS_TEXT: String = "You can go home early between slots, from the slot card."
const GO_HOME_SLOTS_PROMPT: String = "Going home early is on the card between slots"

var room: TellerRoom
## The role select screen (null while RoleSelectScreen.enabled is off).
var role_select: RoleSelectScreen
## The role still has to be picked before the next day starts here.
var _role_select_pending: bool = false
## The business day the first-day hook last ran for (-1: none yet).
var _first_day_hook_day: int = -1

func _ready() -> void:
	room.exit_door.interacted.connect(_on_exit_door_interacted)
	# After the room's own handler (BusinessDay.start_next_day() and the save).
	room.end_of_day_screen.next_day_requested.connect(start_day)
	if RoleSelectScreen.enabled:
		role_select = RoleSelectScreen.new()
		role_select.role_chosen.connect(_on_role_chosen)
		add_child(role_select)
		_role_select_pending = true
	start_day()

func _exit_tree() -> void:
	if OnboardingManager.completed.is_connected(_on_onboarding_completed):
		OnboardingManager.completed.disconnect(_on_onboarding_completed)

## Starts today's time slots at Opening, waiting between slots for the
## card. Never while a day is running or its End of Day is due, so a day
## never starts twice or straight from an End of Day: the next one starts
## from "Start Day N+1". A career loaded from a save whose day had ended has
## its End of Day due already (DayFlow.load_data()), so it comes back to that
## End of Day.
## With the role still to pick, the day waits for it: for onboarding to
## finish first, then the role select screen.
func start_day() -> void:
	if DayFlow.is_running() or DayFlow.end_of_day_due:
		return
	if _role_select_pending:
		if not OnboardingManager.is_complete():
			# Deferred: onboarding's last screen closes (and unpauses) first.
			if not OnboardingManager.completed.is_connected(_on_onboarding_completed):
				OnboardingManager.completed.connect(_on_onboarding_completed, CONNECT_DEFERRED)
			return
		if not role_select.is_open():
			role_select.open()
		return
	DayFlow.pause_between_slots = true
	DayFlow.start_day()
	_run_first_day_hook()
	_announce_day_started()

## After the day has started (Opening has made the saved role today's): if
## it is the first day in that role, says so, once for the day.
func _run_first_day_hook() -> void:
	if not DayFlow.is_running() or _first_day_hook_day == GameClock.day:
		return
	var role := PlayerShift.role_today
	if not PlayerShift.is_first_day(role):
		return
	_first_day_hook_day = GameClock.day
	first_day_started.emit(role)

## After the first-day hook: says the day has started with today's role.
func _announce_day_started() -> void:
	if not DayFlow.is_running() or PlayerShift.role_today == PlayerShift.Role.NONE:
		return
	day_started.emit(PlayerShift.role_today)

## Whether the role select screen is still to be answered before the day.
func is_role_select_pending() -> bool:
	return _role_select_pending

func _on_onboarding_completed() -> void:
	if OnboardingManager.completed.is_connected(_on_onboarding_completed):
		OnboardingManager.completed.disconnect(_on_onboarding_completed)
	start_day()

## The pick is the saved role; the day starts with it (Opening makes it
## today's role) and the career is saved there.
func _on_role_chosen(role: PlayerShift.Role) -> void:
	PlayerShift.choose_role(role)
	_role_select_pending = false
	start_day()
	room.save_career()

func _on_exit_door_interacted() -> void:
	if room.end_of_day_screen.visible or room.is_player_on_shift():
		return
	room.show_timed_notice(GO_HOME_BETWEEN_SLOTS_TEXT, TellerRoom.DESK_NOTICE_SECONDS)

func _unhandled_input(event: InputEvent) -> void:
	if room.debug_cheats_enabled and event.is_action_pressed(DEBUG_SKIP_SLOT_ACTION) and not event.is_echo():
		debug_skip_slot()
		get_viewport().set_input_as_handled()

## F3: skips the current time slot (debug builds). Returns whether it did.
func debug_skip_slot() -> bool:
	if not room.debug_cheats_enabled or not DayFlow.is_running() or DayFlow.is_between_slots():
		return false
	return DayFlow.skip_slot()
