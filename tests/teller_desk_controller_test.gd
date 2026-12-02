extends "res://tests/support/teller/teller_suite.gd"

## The Teller desk's wiring in the room (a characterization test, written
## before the desk-code extraction moves it out of teller_room.gd into
## TellerDeskController; DESK_CODE_MAP.md). These use only the room's names
## and the screen's, so they held before the move and still hold after it:
## - opening the desk serves the customer at the front of the line and shows
##   the first-customer hint;
## - the prompt walks through Clock in, Serve customers and Clock out;
## - the HUD's shift line names the window, and from Closing who still waits;
## - the teller marker shows while someone waits in the line on shift;
## - the clock-out check (the screen's remaining_shift_work) refuses before
##   Closing, then names who is still waiting.

func prompt() -> String:
	return room.interaction_prompt_text(room.teller_desk)

func teller_marker() -> AttentionMarker:
	return room.attention_markers[&"teller"]

func remaining_work() -> String:
	return ts.remaining_shift_work.call()

func test_opening_the_desk_serves_the_front_customer_and_shows_the_hint() -> void:
	clock_in()
	var first := spawn()
	spawn()
	assert_bool(HintManager.has_shown(HintManager.Hint.FIRST_CUSTOMER)).is_false()
	open_desk()
	assert_bool(ts.visible).is_true()
	assert_object(room._customer_being_served).is_same(first)
	assert_object(ts._serving_customer).is_same(first)
	assert_bool(HintManager.has_shown(HintManager.Hint.FIRST_CUSTOMER)).is_true()
	close_desk()

func test_the_prompt_from_clock_in_to_clock_out() -> void:
	assert_str(prompt()).is_equal("E — Clock in (Player Teller Window)")
	clock_in()
	# The shift runs until Closing, so there's still work to do.
	assert_str(prompt()).is_equal("E — Serve customers (Player Teller Window)")
	var late := spawn()
	to_closing()
	assert_str(prompt()).is_equal("E — Serve customers (Player Teller Window)")
	serve_correctly(late)
	close_desk()
	assert_str(prompt()).is_equal("E — Clock out (Player Teller Window)")

func test_the_hud_shift_line() -> void:
	assert_str(room.describe_shift_status()).is_equal("Off shift")
	clock_in()
	spawn()
	# In a work slot the HUD's slot line counts the customers.
	assert_str(room.describe_shift_status()).is_equal("On shift — Player Teller Window")
	to_closing()
	assert_str(room.describe_shift_status()).is_equal("On shift — Player Teller Window · 1 customer still waiting")
	spawn()
	assert_str(room.describe_shift_status()).is_equal("On shift — Player Teller Window · 2 customers still waiting")

## (world_visuals_test checks the marker too; this one adds the closed desk.)
func test_the_teller_marker_shows_while_someone_waits_on_shift() -> void:
	room._process(0.0)
	assert_bool(teller_marker().active).is_false()
	spawn()
	room._process(0.0)
	assert_bool(teller_marker().active).is_false() # off shift: not the player's to serve
	cq.clear_lobby()
	clock_in()
	room._process(0.0)
	assert_bool(teller_marker().active).is_false()
	var customer := spawn()
	room._process(0.0)
	assert_bool(teller_marker().active).is_true()
	serve_correctly(customer)
	close_desk()
	room._process(0.0)
	assert_bool(teller_marker().active).is_false()

func test_the_clock_out_check_refuses_before_closing_then_names_who_waits() -> void:
	clock_in()
	assert_str(remaining_work()).is_equal(ShiftSlotAdapter.CLOCK_OUT_REFUSED_TEXT)
	var late := spawn()
	to_closing()
	assert_str(remaining_work()).is_equal("1 customer still waiting")
	spawn()
	assert_str(remaining_work()).is_equal("2 customers still waiting")
	# At the desk with nothing done yet: still waiting, both of them.
	open_desk()
	assert_str(remaining_work()).is_equal("2 customers still waiting")
	serve_correctly(late)
	assert_str(remaining_work()).is_equal("1 customer still waiting")
	close_desk()
	open_desk()
	ts.clock_out_button.pressed.emit()
	assert_bool(ts.drawer_count_screen.visible).is_false()
	assert_str(ts.error_label.text).contains("1 customer still waiting")
	close_desk()
