extends "res://tests/support/teller_room_suite.gd"

## Today's role as it works before role selection (characterization, Role
## Selection step 1). With no role saved, the first clock-in of the day
## decides today's role (PlayerShift.role_today), a new day clears it, and
## unlocking a role never changes it. Role selection keeps this for tests
## that set no role (the test-only fallback).
##
## Pre-approved to change in session 2: "a second desk can be clocked in the
## same day" becomes "the second desk refuses" when desk refusal lands.

func loan_clock_in() -> void:
	XPManager.is_loan_officer_unlocked = true
	room._on_loan_officer_desk_interacted()
	room.loan_officer_screen.clock_in_button.pressed.emit()
	room.loan_officer_screen.hide_screen()

func settle() -> void:
	for i in 2:
		await get_tree().process_frame

func test_the_first_clock_in_sets_todays_role() -> void:
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.OPENING)
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.NONE)
	clock_in()
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.TELLER)
	assert_int(PlayerShift.on_shift).is_equal(PlayerShift.Role.TELLER)

func test_with_no_role_saved_a_new_day_clears_todays_role() -> void:
	clock_in()
	assert_bool(clock_out()).is_true()
	close_desk()
	await go_to_next_day()
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.OPENING)
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.NONE)
	# And the next first clock-in decides again.
	loan_clock_in()
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.LOAN_OFFICER)

func test_a_second_desk_can_be_clocked_in_the_same_day() -> void:
	clock_in()
	loan_clock_in()
	assert_bool(room.loan_officer_screen.is_clocked_in()).is_true()
	assert_int(PlayerShift.on_shift).is_equal(PlayerShift.Role.LOAN_OFFICER)
	# Today's role stays the first desk's.
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.TELLER)

func test_a_loan_officer_unlock_mid_shift_leaves_todays_role() -> void:
	clock_in()
	ReputationManager.add_reputation(XPManager.REPUTATION_UNLOCK_FLOOR)
	XPManager.add_shift_xp(ceili(float(XPManager.XP_UNLOCK_THRESHOLD) / XPManager.XP_PER_SCORE_POINT))
	assert_bool(XPManager.is_loan_officer_unlocked).is_true()
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.TELLER)
	assert_int(PlayerShift.on_shift).is_equal(PlayerShift.Role.TELLER)

func test_a_branch_manager_promotion_waits_for_the_clock_out() -> void:
	clock_in()
	ReputationManager.add_reputation(100)
	XPManager.add_shift_xp(ceili(float(XPManager.XP_UNLOCK_THRESHOLD_BRANCH_MANAGER) / XPManager.XP_PER_SCORE_POINT))
	assert_bool(XPManager.is_branch_manager_promotion_pending).is_true()
	assert_bool(XPManager.is_branch_manager_unlocked).is_false()
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.TELLER)
	assert_bool(clock_out()).is_true()
	assert_bool(XPManager.is_branch_manager_unlocked).is_true()
	# Today was still a Teller day.
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.TELLER)

func test_the_hud_role_line_follows_the_career_rank() -> void:
	await settle()
	assert_str(room.hud.role_label.text).is_equal("Role: Teller")
	clock_in()
	ReputationManager.add_reputation(XPManager.REPUTATION_UNLOCK_FLOOR)
	XPManager.add_shift_xp(ceili(float(XPManager.XP_UNLOCK_THRESHOLD) / XPManager.XP_PER_SCORE_POINT))
	await settle()
	# The rank, while today is still a Teller day.
	assert_str(room.hud.role_label.text).is_equal("Role: Loan Officer")
	assert_int(PlayerShift.role_today).is_equal(PlayerShift.Role.TELLER)

func test_version_1_and_2_saves_read_ok() -> void:
	for version: int in [1, 2]:
		var file := FileAccess.open(TEST_SAVE_PATH, FileAccess.WRITE)
		file.store_string(JSON.stringify({"format_version": version, "career": {}}))
		file.close()
		assert_int(SaveGame.read().status).override_failure_message("version %d" % version).is_equal(SaveGame.Status.OK)
