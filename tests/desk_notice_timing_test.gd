extends "res://tests/support/teller/teller_suite.gd"

## The notice over the room (DeskNotice: wrong-role refusals, staffed desks,
## the cover teller, vault messages) counts real seconds and never shows over
## a screen. It used to count only unpaused time, so a refusal followed by a
## desk screen opening within DESK_NOTICE_SECONDS stayed up, frozen, over the
## screen (seen over the Teller's opening count).

const LOAN := PlayerShift.Role.LOAN_OFFICER
const TELLER := PlayerShift.Role.TELLER

func wait_seconds(seconds: float) -> void:
	await get_tree().create_timer(seconds, true).timeout

func test_the_notice_time_is_the_existing_constant() -> void:
	assert_float(TellerRoom.DESK_NOTICE_SECONDS).is_equal(3.5)

func test_a_notice_goes_away_after_its_time() -> void:
	room.show_timed_notice("hello", 0.1)
	assert_bool(room.desk_notice.visible).is_true()
	assert_str(room.desk_notice_label.text).is_equal("hello")
	await wait_seconds(0.4)
	assert_bool(room.desk_notice.visible).is_false()

func test_the_timer_counts_real_seconds_even_with_the_game_paused() -> void:
	get_tree().paused = true
	room.show_timed_notice("shown while paused", 0.1)
	assert_bool(room.desk_notice.visible).is_true()
	await wait_seconds(0.4)
	assert_bool(room.desk_notice.visible).is_false()

func test_pausing_the_game_takes_the_notice_down_at_once() -> void:
	room.show_timed_notice("hello", 30.0)
	assert_bool(room.desk_notice.visible).is_true()
	get_tree().paused = true
	assert_bool(room.desk_notice.visible).is_false()
	# And it stays down after the game runs again.
	get_tree().paused = false
	assert_bool(room.desk_notice.visible).is_false()

func test_a_new_notice_restarts_the_time() -> void:
	room.show_timed_notice("first", 0.5)
	await wait_seconds(0.3)
	room.show_timed_notice("second", 0.5)
	# The first notice's time is up here; the second's is not.
	await wait_seconds(0.35)
	assert_bool(room.desk_notice.visible).is_true()
	assert_str(room.desk_notice_label.text).is_equal("second")
	await wait_seconds(0.4)
	assert_bool(room.desk_notice.visible).is_false()

func test_a_refusal_never_shows_over_the_screen_opened_right_after_it() -> void:
	XPManager.is_loan_officer_unlocked = true
	PlayerShift.choose_role(LOAN)
	PlayerShift.new_day()
	room._on_teller_desk_interacted()
	assert_bool(room.desk_notice.visible).is_true()
	assert_bool(room.teller_screen.visible).is_false()
	# Today turns out to be the Teller's (as when the player tried the wrong
	# desk first, then walked to their own): the screen opens at once.
	PlayerShift.role_today = TELLER
	room._on_teller_desk_interacted()
	assert_bool(room.teller_screen.visible).is_true()
	assert_bool(get_tree().paused).is_true()
	assert_bool(room.desk_notice.visible).is_false()
