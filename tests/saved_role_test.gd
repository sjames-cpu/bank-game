extends "res://tests/support/teller_room_suite.gd"

## The saved role (Role Selection, step 3; PlayerShift): the role the player
## works every day until they change it, a change waiting for the morning,
## the roles whose first day is done, and save format version 3 with old
## saves given a role from their unlocks.

const SAMPLES := "res://tests/data/old_saves/"
const TELLER := PlayerShift.Role.TELLER
const LOAN := PlayerShift.Role.LOAN_OFFICER
const BRANCH_MANAGER := PlayerShift.Role.BRANCH_MANAGER
const NO_ROLE := PlayerShift.Role.NONE

func loan_clock_in() -> void:
	XPManager.is_loan_officer_unlocked = true
	room._on_loan_officer_desk_interacted()
	room.loan_officer_screen.clock_in_button.pressed.emit()
	room.loan_officer_screen.hide_screen()

## Today worked as a Teller to its End of Day, then the next day at Opening.
func next_day_after_a_teller_day() -> void:
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.OPENING)

## `career` as a save file would hold it (written as JSON and read back).
func through_json(career: Dictionary) -> Dictionary:
	var parsed: Variant = JSON.parse_string(JSON.stringify(career))
	var copy: Dictionary = parsed
	return copy

func sample_career(file_name: String) -> Dictionary:
	var saved := SaveGame.read_file(SAMPLES + file_name)
	assert_int(saved.status).is_equal(SaveGame.Status.OK)
	return saved.career

# --- the role across days ----------------------------------------------------------

func test_a_fresh_career_has_no_role_saved() -> void:
	assert_int(PlayerShift.current_role).is_equal(NO_ROLE)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)
	assert_array(PlayerShift.first_days_done).is_empty()
	assert_bool(PlayerShift.is_first_day(TELLER)).is_true()
	assert_bool(PlayerShift.is_first_day(NO_ROLE)).is_false()

func test_opening_makes_the_saved_role_todays_role_before_any_clock_in() -> void:
	PlayerShift.choose_role(LOAN)
	await next_day_after_a_teller_day()
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_bool(PlayerShift.is_on_shift()).is_false()

func test_clocking_in_never_changes_the_saved_role() -> void:
	PlayerShift.choose_role(TELLER)
	await next_day_after_a_teller_day()
	# Another role's desk refuses (desk refusal, session 2): nothing changes.
	loan_clock_in()
	assert_int(PlayerShift.on_shift).is_equal(NO_ROLE)
	assert_str(room.desk_notice_label.text).is_equal(PlayerShift.WRONG_ROLE_TEXT % "Teller")
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	assert_int(PlayerShift.current_role).is_equal(TELLER)

func test_a_change_for_the_morning_waits_for_the_next_opening() -> void:
	PlayerShift.choose_role(TELLER)
	PlayerShift.next_role = LOAN
	clock_in()
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()
	assert_int(PlayerShift.role_today).is_equal(LOAN)
	assert_int(PlayerShift.current_role).is_equal(LOAN)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)

func test_choosing_a_role_drops_a_change_waiting_for_the_morning() -> void:
	PlayerShift.choose_role(TELLER)
	PlayerShift.next_role = LOAN
	PlayerShift.choose_role(TELLER)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)

# --- promotion and demotion --------------------------------------------------------

func test_a_promotion_makes_the_saved_role_branch_manager() -> void:
	PlayerShift.choose_role(TELLER)
	PlayerShift.next_role = LOAN
	XPManager._grant_branch_manager()
	assert_int(PlayerShift.current_role).is_equal(BRANCH_MANAGER)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)

## PlayerShift connects to XPManager once, when the game starts (both are
## autoloads, and loading a save never replaces them), so there is no moment
## after a load when a promotion could be missed.
func test_a_promotion_right_after_loading_a_save_still_sets_the_role() -> void:
	PlayerShift.choose_role(TELLER)
	var career := SaveGame.capture()
	SaveGame.restore(career)
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	assert_bool(XPManager.branch_manager_unlocked.is_connected(PlayerShift._on_branch_manager_unlocked)).is_true()
	# At once, in the same frame as the load.
	XPManager._grant_branch_manager()
	assert_int(PlayerShift.current_role).is_equal(BRANCH_MANAGER)

func test_a_promotion_earned_on_a_teller_day_takes_effect_the_next_day() -> void:
	PlayerShift.choose_role(TELLER)
	await next_day_after_a_teller_day()
	clock_in()
	ReputationManager.add_reputation(100)
	XPManager.add_shift_xp(ceili(float(XPManager.XP_UNLOCK_THRESHOLD_BRANCH_MANAGER) / XPManager.XP_PER_SCORE_POINT))
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	# Granted at the clock-out (held while on shift): today stays a Teller day.
	assert_bool(clock_out()).is_true()
	assert_int(PlayerShift.current_role).is_equal(BRANCH_MANAGER)
	assert_int(PlayerShift.role_today).is_equal(TELLER)
	close_desk()
	await go_to_next_day()
	assert_int(PlayerShift.role_today).is_equal(BRANCH_MANAGER)

func test_a_demotion_makes_the_saved_role_loan_officer() -> void:
	XPManager._grant_branch_manager()
	XPManager.demote_branch_manager()
	assert_int(PlayerShift.current_role).is_equal(LOAN)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)

# --- the first day in a role -------------------------------------------------------

func test_a_roles_first_day_is_marked_at_end_of_day() -> void:
	PlayerShift.choose_role(TELLER)
	await next_day_after_a_teller_day()
	# That first day ended and was marked; the next one isn't a first day.
	assert_bool(PlayerShift.is_first_day(TELLER)).is_false()
	assert_bool(PlayerShift.is_first_day(LOAN)).is_true()

func test_the_first_day_is_not_marked_before_the_day_ends() -> void:
	PlayerShift.choose_role(TELLER)
	clock_in()
	open_work_slot()
	assert_bool(PlayerShift.is_first_day(TELLER)).is_true()
	# The clock-out at Closing ends the day (DayFlow.day_ended): End of Day.
	assert_bool(clock_out()).is_true()
	assert_bool(DayFlow.end_of_day_due).is_true()
	close_desk()
	await run_end_of_day()
	assert_bool(PlayerShift.is_first_day(TELLER)).is_false()
	# Saved with the End of Day.
	var saved := SaveGame.dict_of(SaveGame.read().career, "player_role")
	assert_array(SaveGame.array_of(saved, "first_days_done")).is_equal(["teller"])

func test_a_day_with_no_role_marks_no_first_day() -> void:
	await run_end_of_day_without_working()
	assert_array(PlayerShift.first_days_done).is_empty()

func run_end_of_day_without_working() -> void:
	to_closing()
	DayFlow.skip_slot() # Opening, which waits for a clock-in
	to_closing()
	if DayFlow.is_running() and DayFlow.current_slot().id == DaySchedule.CLOSING:
		DayFlow.skip_slot()
	await run_end_of_day()

# --- saving ------------------------------------------------------------------------

func test_the_role_is_saved_by_name_and_loads_back() -> void:
	PlayerShift.choose_role(LOAN)
	PlayerShift.next_role = TELLER
	PlayerShift.first_days_done.assign([TELLER, LOAN])
	var data := PlayerShift.save_data()
	assert_dict(data).is_equal({"role": "loan_officer", "next_role": "teller", "first_days_done": ["teller", "loan_officer"]})
	var career := SaveGame.capture()
	assert_dict(SaveGame.dict_of(career, "player_role")).is_equal(data)
	SaveGame.restore(through_json(career))
	assert_int(PlayerShift.current_role).is_equal(LOAN)
	assert_int(PlayerShift.next_role).is_equal(TELLER)
	assert_array(PlayerShift.first_days_done).is_equal([TELLER, LOAN])

func test_a_career_with_no_role_yet_saves_and_loads_none() -> void:
	PlayerShift.reset()
	SaveGame.restore(through_json(SaveGame.capture()))
	assert_int(PlayerShift.current_role).is_equal(NO_ROLE)
	assert_array(PlayerShift.first_days_done).is_empty()

func test_mistyped_role_values_load_as_no_role() -> void:
	PlayerShift.load_data({"role": 5, "next_role": "chef", "first_days_done": ["teller", 3, "x", "teller", null]})
	assert_int(PlayerShift.current_role).is_equal(NO_ROLE)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)
	assert_array(PlayerShift.first_days_done).is_equal([TELLER])

func test_a_save_is_written_as_version_3_with_the_role() -> void:
	PlayerShift.choose_role(TELLER)
	assert_int(SaveGame.FORMAT_VERSION).is_equal(3)
	assert_bool(SaveGame.save()).is_true()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(TEST_SAVE_PATH))
	assert_int(SaveGame.int_of(data, "format_version", -1)).is_equal(3)
	assert_str(SaveGame.string_of(SaveGame.dict_of(SaveGame.dict_of(data, "career"), "player_role"), "role", "")).is_equal("teller")

# --- old saves (format 1 and 2: no saved role) --------------------------------------

func test_an_old_loan_officer_save_loads_as_a_teller_with_both_first_days_done() -> void:
	SaveGame.restore(sample_career("v2_start_of_day.json"))
	assert_bool(XPManager.is_loan_officer_unlocked).is_true()
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	assert_int(PlayerShift.next_role).is_equal(NO_ROLE)
	assert_array(PlayerShift.first_days_done).is_equal([TELLER, LOAN])

func test_an_old_teller_save_loads_as_a_teller() -> void:
	SaveGame.restore(sample_career("v2_end_of_day.json"))
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	assert_array(PlayerShift.first_days_done).is_equal([TELLER])

func test_an_old_branch_manager_save_loads_as_a_branch_manager() -> void:
	for file_name: String in ["v2_branch_manager_end_of_day.json", "v1_promotion.json"]:
		SaveGame.restore(sample_career(file_name))
		assert_int(PlayerShift.current_role).override_failure_message(file_name).is_equal(BRANCH_MANAGER)
		assert_array(PlayerShift.first_days_done).override_failure_message(file_name).is_equal([TELLER, LOAN, BRANCH_MANAGER])

func test_an_old_onboarding_save_loads_as_a_teller() -> void:
	SaveGame.restore(sample_career("v2_onboarding.json"))
	assert_int(PlayerShift.current_role).is_equal(TELLER)
	assert_array(PlayerShift.first_days_done).is_equal([TELLER])
