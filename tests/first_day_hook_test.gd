extends "res://tests/support/teller_room_suite.gd"

## The first-day hook (Role Selection session 2, commit 3;
## SlotDayController.first_day_started): once a day has started with its role
## known, if that is the player's first day in the role, the signal says so,
## once for the day. Nothing listens in the game yet (a role's first-day
## scene will); these tests use a fake listener. They run the real path
## (the role select on), where the role is known at Opening.

const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER

## What the fake listener heard: {"role", "today", "running", "day"} per call.
var heard: Array[Dictionary] = []

func before_test() -> void:
	await super()
	RoleSelectScreen.enabled = true
	heard = []

func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func select() -> RoleSelectScreen:
	return slot_day().role_select

## The fake listener, connected to the room's controller.
func listen() -> void:
	slot_day().first_day_started.connect(func(role: PlayerShift.Role) -> void:
		heard.append({"role": role, "today": PlayerShift.role_today, "running": DayFlow.is_running(), "day": GameClock.day}))

func roles_heard() -> Array:
	return heard.map(func(entry: Dictionary) -> int: return entry["role"])

## A room loaded for the career as it stands (as the slot screen loads one),
## with the listener on it. The day the test's first room started is gone
## with it (the slot screen's CareerReset does this in the game; a restore()
## has just done it, and set what the save says, so `day_gone` is false).
func load_room(day_gone: bool = true) -> void:
	room.free()
	get_tree().paused = false # the start screen unpauses before a career loads
	if day_gone:
		DayFlow.reset()
	var fresh := instantiate_room()
	get_tree().root.add_child(fresh)
	get_tree().current_scene = fresh
	adopt_room(fresh)
	await frames(2)
	heard = []
	listen()

func reload_saved_career() -> void:
	assert_bool(SaveGame.save()).is_true()
	var saved := SaveGame.read()
	assert_int(saved.status).is_equal(SaveGame.Status.OK)
	SaveGame.restore(saved.career)
	await load_room(false)

## The save file as it stands (the End of Day's own save), read back and loaded.
func reload_the_saved_file() -> void:
	var saved := SaveGame.read()
	assert_int(saved.status).is_equal(SaveGame.Status.OK)
	SaveGame.restore(saved.career)
	await load_room(false)

func pick(role: PlayerShift.Role) -> void:
	assert_bool(select().is_open()).is_true()
	select().cards.button(role).pressed.emit()

func work_a_teller_day() -> void:
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await run_end_of_day()

func start_next_day() -> void:
	var eod := room.end_of_day_screen
	eod.next_day_button.pressed.emit()
	if eod.is_closure_shown():
		eod.next_day_button.pressed.emit()

# --- when it fires --------------------------------------------------------------------

func test_a_new_careers_first_teller_day_fires_after_the_pick_with_the_role_known() -> void:
	await load_room()
	# Not at the select: the day has not started.
	assert_bool(select().is_open()).is_true()
	assert_array(heard).is_empty()
	pick(TELLER)
	assert_array(roles_heard()).is_equal([TELLER])
	# Called once the day is running and today's role is the Teller's.
	assert_bool(heard[0]["running"]).is_true()
	assert_int(heard[0]["today"]).is_equal(TELLER)
	assert_int(heard[0]["day"]).is_equal(1)

func test_a_role_whose_first_day_is_done_does_not_fire() -> void:
	PlayerShift.first_days_done.assign([TELLER])
	await load_room()
	pick(TELLER)
	assert_array(heard).is_empty()
	assert_bool(DayFlow.is_running()).is_true()

func test_a_loaded_save_fires_for_a_role_not_worked_yet() -> void:
	XPManager.is_loan_officer_unlocked = true
	PlayerShift.choose_role(TELLER)
	PlayerShift.first_days_done.assign([TELLER])
	await reload_saved_career()
	assert_bool(select().is_open()).is_true()
	assert_array(heard).is_empty()
	pick(LOAN)
	assert_array(roles_heard()).is_equal([LOAN])

func test_a_loaded_end_of_day_save_fires_after_start_day_and_the_pick() -> void:
	XPManager.is_loan_officer_unlocked = true
	await load_room()
	pick(TELLER)
	await work_a_teller_day()
	# The End of Day wrote its own save: that is what a later load reads.
	await reload_the_saved_file()
	assert_array(heard).is_empty()
	assert_bool(room.end_of_day_screen.is_summary_shown()).is_true()
	start_next_day()
	assert_bool(select().is_open()).is_true()
	assert_array(heard).is_empty()
	pick(LOAN)
	assert_array(roles_heard()).is_equal([LOAN])
	assert_int(heard[0]["today"]).is_equal(LOAN)

func test_a_normal_next_day_fires_for_a_role_changed_on_the_board() -> void:
	XPManager.is_loan_officer_unlocked = true
	await load_room()
	pick(TELLER)
	assert_array(roles_heard()).is_equal([TELLER])
	PlayerShift.set_next_role(LOAN)
	await work_a_teller_day()
	assert_array(roles_heard()).is_equal([TELLER])
	start_next_day()
	# No select the second time: the day starts and says so at once.
	assert_bool(select().is_open()).is_false()
	assert_array(roles_heard()).is_equal([TELLER, LOAN])
	assert_int(heard[1]["today"]).is_equal(LOAN)
	assert_int(heard[1]["day"]).is_equal(2)

func test_the_next_days_in_the_same_role_do_not_fire_again() -> void:
	await load_room()
	pick(TELLER)
	await work_a_teller_day()
	start_next_day()
	assert_array(roles_heard()).is_equal([TELLER])
	await work_a_teller_day()
	start_next_day()
	assert_array(roles_heard()).is_equal([TELLER])

# --- never twice in a day ---------------------------------------------------------------------

func test_it_never_fires_twice_in_a_day() -> void:
	await load_room()
	pick(TELLER)
	assert_array(roles_heard()).is_equal([TELLER])
	# The controller won't start a running day again, and the hook is once per day anyway.
	slot_day().start_day()
	slot_day().start_day()
	assert_array(roles_heard()).is_equal([TELLER])
	# Even an hour into the day.
	clock_in()
	slot_day().start_day()
	assert_array(roles_heard()).is_equal([TELLER])

func test_a_quit_and_replayed_day_fires_again_because_its_first_day_was_never_marked() -> void:
	await load_room()
	pick(TELLER)
	assert_array(roles_heard()).is_equal([TELLER])
	# Quit mid-day: the career as the Opening save left it, reloaded.
	assert_bool(PlayerShift.is_first_day(TELLER)).is_true()
	await reload_saved_career()
	pick(TELLER)
	assert_array(roles_heard()).is_equal([TELLER])

# --- no role -----------------------------------------------------------------------------------

func test_with_the_select_off_and_no_role_it_does_not_fire() -> void:
	RoleSelectScreen.enabled = false
	await load_room()
	assert_bool(DayFlow.is_running()).is_true()
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.NONE)
	assert_array(heard).is_empty()
	clock_in()
	assert_array(heard).is_empty()
