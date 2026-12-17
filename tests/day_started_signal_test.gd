extends "res://tests/support/teller_room_suite.gd"

## SlotDayController.day_started (Role Selection session 3, commit 2): once a
## day has started with its role known, after the first-day hook, for every
## role and every day; never before the pick, never with no role. Real path
## (the role select on); a fake listener stands for a role's opening.

const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const NO_ROLE := PlayerShift.Role.NONE

## What the listener heard, in order: {"signal", "role", "today", "running", "day"}.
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

func listen() -> void:
	slot_day().first_day_started.connect(func(role: PlayerShift.Role) -> void: _note("first", role))
	slot_day().day_started.connect(func(role: PlayerShift.Role) -> void: _note("day", role))

func _note(which: String, role: PlayerShift.Role) -> void:
	heard.append({"signal": which, "role": role, "today": PlayerShift.role_today, "running": DayFlow.is_running(), "day": GameClock.day})

func signals_heard() -> Array:
	return heard.map(func(entry: Dictionary) -> String: return entry["signal"])

func load_room(day_gone: bool = true) -> void:
	room.free()
	get_tree().paused = false
	if day_gone:
		DayFlow.reset()
	var fresh := instantiate_room()
	get_tree().root.add_child(fresh)
	get_tree().current_scene = fresh
	adopt_room(fresh)
	await frames(2)
	heard = []
	listen()

func pick(role: PlayerShift.Role) -> void:
	assert_bool(select().is_open()).is_true()
	select().cards.button(role).pressed.emit()

func start_next_day() -> void:
	var eod := room.end_of_day_screen
	eod.next_day_button.pressed.emit()
	if eod.is_closure_shown():
		eod.next_day_button.pressed.emit()

func test_a_new_careers_day_is_announced_after_the_pick_and_after_the_first_day_hook() -> void:
	await load_room()
	assert_bool(select().is_open()).is_true()
	assert_array(heard).is_empty()
	pick(TELLER)
	assert_array(signals_heard()).is_equal(["first", "day"])
	assert_int(heard[1]["role"]).is_equal(TELLER)
	assert_int(heard[1]["today"]).is_equal(TELLER)
	assert_bool(heard[1]["running"]).is_true()
	assert_int(heard[1]["day"]).is_equal(1)

func test_it_is_announced_on_a_day_that_is_not_a_first_day_too() -> void:
	PlayerShift.first_days_done.assign([TELLER])
	await load_room()
	pick(TELLER)
	assert_array(signals_heard()).is_equal(["day"])

func test_every_role_is_announced_with_its_own() -> void:
	XPManager.is_loan_officer_unlocked = true
	PlayerShift.first_days_done.assign([TELLER, LOAN])
	await load_room()
	pick(LOAN)
	assert_array(heard.map(func(entry: Dictionary) -> int: return entry["role"])).is_equal([LOAN])

func test_a_normal_next_day_is_announced_once_with_no_select() -> void:
	XPManager.is_loan_officer_unlocked = true
	await load_room()
	pick(TELLER)
	PlayerShift.set_next_role(LOAN)
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await run_end_of_day()
	heard = []
	start_next_day()
	assert_bool(select().is_open()).is_false()
	assert_array(signals_heard()).is_equal(["first", "day"])
	assert_int(heard[1]["role"]).is_equal(LOAN)
	assert_int(heard[1]["day"]).is_equal(2)

func test_a_day_is_announced_once_however_often_start_day_is_called() -> void:
	await load_room()
	pick(TELLER)
	slot_day().start_day()
	slot_day().start_day()
	assert_int(heard.filter(func(entry: Dictionary) -> bool: return entry["signal"] == "day").size()).is_equal(1)

func test_a_day_with_no_role_is_not_announced() -> void:
	# The tests-only fallback: no saved role, so today's has no role at Opening.
	RoleSelectScreen.enabled = false
	listen()
	DayFlow.reset()
	slot_day().start_day()
	assert_bool(DayFlow.is_running()).is_true()
	assert_int(PlayerShift.role_today).is_equal(NO_ROLE)
	assert_array(heard).is_empty()
