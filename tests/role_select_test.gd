extends "res://tests/support/teller_room_suite.gd"

## The role select screen (Role Selection, step 5; RoleSelectScreen,
## SlotDayController): every time a career comes into the room, before its
## day starts. A new career: onboarding (letters, lessons, saves), then the
## select, then the day. A loaded save: the select at once, the room behind
## it. A save loaded at its End of Day: the End of Day, then the select
## after "Start Day N+1". The pick is the saved role and today's role.
## The screen is off in every other test (room_suite.gd); these turn it on.

const START_SCREEN := "res://scenes/ui/start_screen.tscn"
const Step := OnboardingManager.Step
const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const SAMPLES := "res://tests/data/old_saves/"

var window_before: Vector2i

func before_test() -> void:
	await super()
	RoleSelectScreen.enabled = true
	window_before = get_tree().root.size
	get_tree().root.size = Vector2i(1152, 648)

func after_test() -> void:
	get_tree().root.size = window_before
	await super()

func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func select() -> RoleSelectScreen:
	return slot_day().role_select

func letters() -> DisciplineLetterScreen:
	return room.letter_screen

## A room loaded for the career as it stands (as the slot screen loads one).
func load_room(keep_onboarding: bool = false) -> void:
	room.free()
	var fresh := instantiate_room()
	get_tree().root.add_child(fresh)
	get_tree().current_scene = fresh
	adopt_room(fresh, keep_onboarding)
	await frames(2)

## The career saved, read back and loaded into a fresh room, as the slot
## screen does.
func reload_saved_career(keep_onboarding: bool = false) -> void:
	assert_bool(SaveGame.save()).is_true()
	var saved := SaveGame.read()
	assert_int(saved.status).is_equal(SaveGame.Status.OK)
	SaveGame.restore(saved.career)
	await load_room(keep_onboarding)

func saved_role() -> String:
	return SaveGame.string_of(SaveGame.dict_of(SaveGame.read().career, "player_role"), "role", "?")

func pick(role: PlayerShift.Role) -> void:
	assert_bool(select().is_open()).is_true()
	select().cards.button(role).pressed.emit()

## Answers every question of the lesson on screen correctly and moves on.
func pass_lesson() -> void:
	var screen := room.onboarding_screen
	assert_bool(screen.visible).is_true()
	for q in screen.lesson.questions.size():
		screen.choose(q, screen.lesson.questions[q].correct)
	screen.action_button.pressed.emit()
	screen.action_button.pressed.emit()

func onboarding_step_saved() -> int:
	return SaveGame.int_of(SaveGame.dict_of(SaveGame.read().career, "onboarding"), "step", -1)

# --- a new career -------------------------------------------------------------------

func test_a_new_career_goes_through_onboarding_then_the_select_then_the_day() -> void:
	use_interview_setting(false)
	room.free()
	var start: StartScreen = (load(START_SCREEN) as PackedScene).instantiate()
	get_tree().root.add_child(start)
	get_tree().current_scene = start
	await get_tree().process_frame
	start.play_button.pressed.emit()
	start.slot_buttons[0].pressed.emit()
	await frames(2)
	var scene := get_tree().current_scene
	assert_object(scene).is_instanceof(TellerRoom)
	adopt_room(scene as TellerRoom, true)
	# Saved at the hire, with no role yet.
	assert_str(saved_role()).is_equal("")

	# Onboarding first: the day hasn't started and the select waits.
	assert_int(OnboardingManager.step).is_equal(Step.BACKGROUND_CHECK)
	assert_bool(DayFlow.is_running()).is_false()
	assert_bool(slot_day().is_role_select_pending()).is_true()
	assert_bool(select().is_open()).is_false()
	assert_str(letters().title_label.text).is_equal(OnboardingData.BACKGROUND_CHECK_TITLE)
	letters().action_button.pressed.emit()
	# Each step is saved (no day running yet, so saving is allowed).
	assert_int(onboarding_step_saved()).is_equal(Step.CONTRACT)
	assert_str(letters().title_label.text).is_equal(OnboardingData.CONTRACT_TITLE)
	letters().action_button.pressed.emit()
	assert_int(onboarding_step_saved()).is_equal(Step.LESSON_ID)
	for i in 4:
		assert_bool(select().is_open()).is_false()
		assert_bool(DayFlow.is_running()).is_false()
		pass_lesson()
	assert_int(onboarding_step_saved()).is_equal(Step.DONE)
	assert_bool(DayFlow.is_running()).is_false()

	# Then the select (a frame later, once the last lesson has closed).
	await frames(1)
	assert_bool(select().is_open()).is_true()
	assert_bool(get_tree().paused).is_true()
	assert_bool(room.onboarding_screen.visible).is_false()
	assert_int(RoleCardsPanel.state_of(TELLER)).is_equal(RoleCardsPanel.CardState.AVAILABLE)
	assert_int(RoleCardsPanel.state_of(LOAN)).is_equal(RoleCardsPanel.CardState.LOCKED)
	assert_bool(select().cards.button(TELLER).has_focus()).is_true()
	assert_str(select().date_label.text).is_equal("Day 1 · Monday 5 January 2026")

	# Then the day, as a Teller, saved at Opening.
	pick(TELLER)
	assert_bool(select().is_open()).is_false()
	assert_bool(get_tree().paused).is_false()
	assert_bool(DayFlow.is_running()).is_true()
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.OPENING)
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	assert_str(saved_role()).is_equal("teller")
	assert_bool(slot_day().is_role_select_pending()).is_false()
	# The first day as a Teller is still to come (marked at End of Day).
	assert_bool(PlayerShift.is_first_day(TELLER)).is_true()

func test_quitting_during_onboarding_resumes_it_then_the_select() -> void:
	OnboardingManager.reset()
	OnboardingManager.step = Step.CONTRACT
	await reload_saved_career(true)
	assert_bool(letters().visible).is_true()
	assert_str(letters().title_label.text).is_equal(OnboardingData.CONTRACT_TITLE)
	assert_bool(select().is_open()).is_false()
	letters().action_button.pressed.emit()
	for i in 4:
		pass_lesson()
	await frames(1)
	assert_bool(select().is_open()).is_true()

# --- loading a save -----------------------------------------------------------------

func test_a_loaded_save_shows_the_select_before_the_day_with_the_room_behind_it() -> void:
	XPManager.is_loan_officer_unlocked = true
	PlayerShift.choose_role(TELLER)
	await reload_saved_career()
	assert_bool(select().is_open()).is_true()
	assert_bool(get_tree().paused).is_true()
	assert_bool(DayFlow.is_running()).is_false()
	# The saved role is highlighted and has the focus.
	assert_int(RoleCardsPanel.state_of(TELLER)).is_equal(RoleCardsPanel.CardState.CURRENT)
	assert_int(RoleCardsPanel.state_of(LOAN)).is_equal(RoleCardsPanel.CardState.AVAILABLE)
	assert_bool(select().cards.button(TELLER).has_focus()).is_true()
	# Picking another role makes it today's, and the saved one.
	pick(LOAN)
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_int(PlayerShift.current_role).is_equal(LOAN)
	assert_str(saved_role()).is_equal("loan_officer")
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.OPENING)

func test_the_select_fits_the_window() -> void:
	XPManager.is_loan_officer_unlocked = true
	await reload_saved_career()
	await frames(2)
	var problems := layout_problems(select().panel)
	assert_array(problems).override_failure_message("\n".join(problems)).is_empty()

func test_the_pick_holds_for_the_next_days_without_the_select() -> void:
	PlayerShift.choose_role(TELLER)
	await reload_saved_career()
	pick(TELLER)
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()
	# Start Day N+1 in the same session: no select, the saved role again.
	assert_bool(select().is_open()).is_false()
	assert_bool(DayFlow.is_running()).is_true()
	assert_int(PlayerShift.role_today).is_equal(TELLER)

func test_a_save_loaded_at_its_end_of_day_shows_the_select_after_start_day() -> void:
	SaveGame.restore(SaveGame.read_file(SAMPLES + "v2_end_of_day.json").career)
	await load_room()
	# Its End of Day first, with no select.
	assert_bool(room.end_of_day_screen.is_summary_shown()).is_true()
	assert_bool(select().is_open()).is_false()
	assert_bool(slot_day().is_role_select_pending()).is_true()
	room.end_of_day_screen.next_day_button.pressed.emit()
	if room.end_of_day_screen.is_closure_shown():
		room.end_of_day_screen.next_day_button.pressed.emit()
	# Then the select, for the next day.
	assert_bool(select().is_open()).is_true()
	assert_bool(DayFlow.is_running()).is_false()
	assert_int(GameClock.day).is_equal(5)
	assert_str(select().date_label.text).starts_with("Day 5 · ")
	pick(TELLER)
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.OPENING)
	assert_int(PlayerShift.role_today).is_equal(TELLER)

func test_an_old_loan_officer_save_loads_as_a_teller_and_can_pick_loan_officer() -> void:
	SaveGame.restore(SaveGame.read_file(SAMPLES + "v2_start_of_day.json").career)
	await load_room()
	assert_int(RoleCardsPanel.state_of(TELLER)).is_equal(RoleCardsPanel.CardState.CURRENT)
	assert_int(RoleCardsPanel.state_of(LOAN)).is_equal(RoleCardsPanel.CardState.AVAILABLE)
	pick(LOAN)
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	# Its Loan first day was done before (an old career that had unlocked it).
	assert_bool(PlayerShift.is_first_day(LOAN)).is_false()

func test_a_branch_manager_can_only_pick_branch_manager() -> void:
	SaveGame.restore(SaveGame.read_file(SAMPLES + "v1_promotion.json").career)
	await load_room()
	assert_int(RoleCardsPanel.state_of(BRANCH_MANAGER)).is_equal(RoleCardsPanel.CardState.CURRENT)
	for role: PlayerShift.Role in [TELLER, LOAN]:
		assert_bool(select().cards.button(role).disabled).is_true()
		assert_str(select().cards.status_label(role).text).is_equal(RoleCardsPanel.NOT_AS_BRANCH_MANAGER_TEXT)
	# A disabled card does nothing even if pressed.
	select().cards.button(TELLER).pressed.emit()
	assert_bool(select().is_open()).is_true()
	pick(BRANCH_MANAGER)
	assert_int(PlayerShift.role_today).is_equal(BRANCH_MANAGER)

func test_the_pause_menu_stays_shut_while_choosing() -> void:
	await reload_saved_career()
	assert_bool(select().is_open()).is_true()
	assert_bool(room.pause_menu.can_open()).is_false()

func test_with_the_screen_off_the_day_starts_at_once() -> void:
	RoleSelectScreen.enabled = false
	await reload_saved_career()
	assert_object(select()).is_null()
	assert_bool(DayFlow.is_running()).is_true()
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.OPENING)
