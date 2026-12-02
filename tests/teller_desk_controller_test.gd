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
## Added with the move: the listeners TellerDeskController.setup() connects,
## the room's TellerDeskController, and the stand-ins
## (_customer_being_served, customers_still_to_arrive(),
## _on_teller_screen_closed()) forwarding to it.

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

# --- after the move: the wiring TellerDeskController.setup() makes ---------------------------
# Each rewired signal keeps its listeners in the order the room connected
# them (shift_clocked_out's order is teller_clock_out_order_test's).

## [object, method] for each listener of `sig`, in the order they're called.
func listeners(sig: Signal) -> Array:
	var found: Array = []
	for connection: Dictionary in sig.get_connections():
		var callable: Callable = connection["callable"]
		found.append([callable.get_object(), callable.get_method()])
	return found

func test_the_clock_in_listeners_are_in_their_old_order() -> void:
	assert_array(listeners(ts.shift_clocked_in)).is_equal([
		[cq, &"start_shift"],
		[XPManager, &"begin_player_shift"],
		[InterviewManager, &"begin_teller_shift"],
		[PlayerShift, &"report_clock_in"],
	])
	var xp_callable: Callable = ts.shift_clocked_in.get_connections()[1]["callable"]
	assert_array(xp_callable.get_bound_arguments()).is_equal([TellerRoom.PLAYER_TELLER_WINDOW])

## The two Teller hints are on their own signals, not the clock signals, and
## are each that signal's only listener.
func test_the_two_hints_are_alone_on_their_signals() -> void:
	assert_array(listeners(ts.ending_count_started)).is_equal([[room.hud, &"show_hint_once"]])
	var clock_out_hint: Callable = ts.ending_count_started.get_connections()[0]["callable"]
	assert_array(clock_out_hint.get_bound_arguments()).is_equal([HintManager.Hint.FIRST_CLOCK_OUT])
	assert_array(listeners(ts.drawer_went_over_limit)).is_equal([[room.hud, &"show_hint_once"]])
	var drawer_hint: Callable = ts.drawer_went_over_limit.get_connections()[0]["callable"]
	assert_array(drawer_hint.get_bound_arguments()).is_equal([HintManager.Hint.DRAWER_LIMIT])

func test_the_serving_and_abandonment_signals_reach_the_controller_alone() -> void:
	var controller: TellerDeskController = room.teller_desk_controller
	assert_array(listeners(ts.customer_request_satisfied)).is_equal([[controller, &"_on_teller_customer_request_satisfied"]])
	assert_array(listeners(ts.customer_left_unfixed)).is_equal([[controller, &"_on_teller_customer_left_unfixed"]])
	assert_array(listeners(ts.screen_closed)).is_equal([[controller, &"_on_teller_screen_closed"]])
	assert_array(listeners(ts.complaint_resolved)).is_equal([[controller, &"_on_teller_complaint_resolved"]])
	assert_array(listeners(ts.customer_refused)).is_equal([[controller, &"_on_teller_customer_refused"]])
	assert_array(listeners(cq.customer_abandoned)).is_equal([[controller, &"_on_customer_abandoned"]])
	assert_object(ts.remaining_shift_work.get_object()).is_same(controller)
	assert_str(ts.remaining_shift_work.get_method()).is_equal("remaining_shift_work")

# --- after the move: the controller and the room's stand-ins -------------------------------

func test_the_room_has_its_teller_desk_controller() -> void:
	var controller: TellerDeskController = room.get_node("TellerDeskController")
	assert_object(room.teller_desk_controller).is_same(controller)
	assert_object(controller.room).is_same(room)

func test_the_stand_ins_forward_to_the_controller() -> void:
	clock_in()
	var customer := spawn()
	open_desk()
	assert_object(room.teller_desk_controller.customer_being_served).is_same(customer)
	assert_object(room._customer_being_served).is_same(room.teller_desk_controller.customer_being_served)
	assert_int(room.customers_still_to_arrive()).is_equal(room.teller_desk_controller.customers_still_to_arrive())
	# _on_teller_screen_closed(): the served customer's farewell plays once
	# the screen closes, through the stand-in as through the controller.
	# Served by hand (a deposit needs no ID) so the screen stays open.
	deposit(customer.intent_amount_cents / 100.0)
	complete()
	assert_bool(room.teller_desk_controller._customers_awaiting_farewell.has(customer)).is_true()
	room._on_teller_screen_closed()
	assert_bool(room.teller_desk_controller._customers_awaiting_farewell.is_empty()).is_true()
	close_desk()
