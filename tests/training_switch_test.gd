extends "res://tests/support/teller_room_suite.gd"

## The compliance training switch (OnboardingManager.TRAINING_ENABLED, off for
## now; the game reads training_enabled). Off, a new career's onboarding is
## the background check letter and the contract, then the role select and the
## day: no lessons and no training XP, and the letter doesn't promise a
## training. A career saved part-way through the lessons counts as done while
## keeping its saved step, so turning the switch back on resumes them. The
## lessons themselves (onboarding_test.gd) run with it on (room_suite.gd).

const Step := OnboardingManager.Step

var window_before: Vector2i

func before_test() -> void:
	await super()
	OnboardingManager.training_enabled = false
	window_before = get_tree().root.size
	get_tree().root.size = Vector2i(1152, 648)

func after_test() -> void:
	get_tree().root.size = window_before
	await super()

func frames(count: int) -> void:
	for i in count:
		await get_tree().process_frame

func letters() -> DisciplineLetterScreen:
	return room.letter_screen

## A fresh room for a career at onboarding step `step`.
func room_at(step: Step) -> void:
	room.free()
	OnboardingManager.step = step
	room = instantiate_room()
	get_tree().root.add_child(room)
	get_tree().current_scene = room
	await frames(2)
	ts = room.get_node("UI/TellerScreen")
	cq = room.get_node("CustomerQueue")
	cq.spawn_timer.stop()

func saved_step() -> int:
	return SaveGame.int_of(SaveGame.dict_of(SaveGame.read().career, "onboarding"), "step", -1)

func test_the_training_is_off_in_the_game() -> void:
	assert_bool(OnboardingManager.TRAINING_ENABLED).is_false()

func test_off_a_new_career_is_the_letter_and_the_contract_then_done() -> void:
	CareerReset.reset_all()
	await room_at(Step.BACKGROUND_CHECK)
	var xp_before := XPManager.total_xp

	# The background check, which no longer promises a training.
	assert_str(letters().title_label.text).is_equal(OnboardingData.BACKGROUND_CHECK_TITLE)
	assert_str(letters().body_label.text).contains("background check has cleared")
	assert_str(letters().body_label.text).ends_with("Next comes your employment contract.")
	assert_str(letters().body_label.text.to_lower()).not_contains("training")
	letters().action_button.pressed.emit()
	assert_int(saved_step()).is_equal(Step.CONTRACT)

	# The contract, then done: no lesson, no training XP, saved as done.
	assert_str(letters().title_label.text).is_equal(OnboardingData.CONTRACT_TITLE)
	assert_str(letters().action_button.text).is_equal(OnboardingData.AGREE_BUTTON_TEXT)
	letters().action_button.pressed.emit()
	assert_int(OnboardingManager.step).is_equal(Step.DONE)
	assert_bool(OnboardingManager.is_complete()).is_true()
	assert_bool(room.onboarding_screen.visible).is_false()
	assert_bool(letters().visible).is_false()
	assert_int(XPManager.total_xp - xp_before).is_equal(0)
	assert_int(saved_step()).is_equal(Step.DONE)
	# The career starts: the world runs and the arrival hint comes.
	assert_bool(get_tree().paused).is_false()
	assert_bool(HintManager.has_shown(HintManager.Hint.ARRIVAL)).is_true()

func test_off_the_role_select_follows_the_contract() -> void:
	RoleSelectScreen.enabled = true
	CareerReset.reset_all()
	await room_at(Step.BACKGROUND_CHECK)
	letters().action_button.pressed.emit()
	assert_bool(slot_day().role_select.is_open()).is_false()
	letters().action_button.pressed.emit()
	await frames(1)
	assert_bool(room.onboarding_screen.visible).is_false()
	assert_bool(slot_day().role_select.is_open()).is_true()

func test_off_a_save_mid_lessons_counts_as_done_and_keeps_its_step() -> void:
	CareerReset.reset_all()
	await room_at(Step.LESSON_VAULT)
	# Straight into the career: no lesson, no letter, no XP.
	assert_bool(OnboardingManager.is_complete()).is_true()
	assert_bool(room.onboarding_screen.visible).is_false()
	assert_bool(letters().visible).is_false()
	assert_int(XPManager.total_xp).is_equal(0)
	assert_bool(HintManager.has_shown(HintManager.Hint.ARRIVAL)).is_true()
	# The step it was saved at is kept, through a save and a load.
	assert_int(OnboardingManager.step).is_equal(Step.LESSON_VAULT)
	assert_bool(SaveGame.save()).is_true()
	assert_int(saved_step()).is_equal(Step.LESSON_VAULT)
	CareerReset.reset_all()
	SaveGame.restore(SaveGame.read().career)
	assert_int(OnboardingManager.step).is_equal(Step.LESSON_VAULT)
	assert_bool(OnboardingManager.is_complete()).is_true()
	# Nothing to skip: the debug shortcut's skip leaves it as it is.
	OnboardingManager.skip()
	assert_int(OnboardingManager.step).is_equal(Step.LESSON_VAULT)

func test_turning_it_back_on_resumes_the_saved_lesson() -> void:
	CareerReset.reset_all()
	OnboardingManager.training_enabled = true
	await room_at(Step.LESSON_VAULT)
	assert_bool(OnboardingManager.is_complete()).is_false()
	assert_bool(room.onboarding_screen.visible).is_true()
	assert_str(room.onboarding_screen.title_label.text).is_equal("Dual control at the vault")

func test_on_the_letter_still_promises_the_training() -> void:
	OnboardingManager.training_enabled = true
	assert_str(OnboardingData.background_check_body()).ends_with("then a short compliance training before your first shift.")
	OnboardingManager.training_enabled = false
	assert_str(OnboardingData.background_check_body()).ends_with("Next comes your employment contract.")

func test_off_advance_goes_from_the_contract_to_done_and_awards_nothing() -> void:
	CareerReset.reset_all()
	var done := [false]
	var on_done := func() -> void: done[0] = true
	OnboardingManager.completed.connect(on_done)
	OnboardingManager.advance()
	assert_int(OnboardingManager.step).is_equal(Step.CONTRACT)
	OnboardingManager.advance()
	OnboardingManager.completed.disconnect(on_done)
	assert_int(OnboardingManager.step).is_equal(Step.DONE)
	assert_bool(done[0]).is_true()
	assert_int(XPManager.total_xp).is_equal(0)
