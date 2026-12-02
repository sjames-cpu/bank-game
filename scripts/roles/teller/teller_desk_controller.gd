extends Node
class_name TellerDeskController

## The Teller's desk code in the room, moved out of teller_room.gd unchanged
## (the desk-code extraction, DESK_CODE_MAP.md): opening the Player Teller
## Window with the customer at the front of the line, the serving flow and
## the farewells, and the first-customer hints.
##
## The room creates it in _ready() the way it creates its other helpers (a
## name, `room`, add_child, then setup()), where the teller wiring has always
## been, before SlotWiring.install(). The room keeps the desk nodes, the
## window's re-entry guard and its promotion and cover-teller gates
## (_on_teller_desk_interacted(), which then calls open_desk()), and
## stand-ins under the old names.

var room: TellerRoom

## The customer at the desk while the screen is open (the front of the line
## when it opened, then whoever the screen moved on to).
var customer_being_served: CustomerNPC = null

## Phase 6i: everyone this visit has served, held here until the Teller
## screen actually closes (see _on_teller_screen_closed()) so their
## farewell + walk-away plays at the right moment instead of the instant
## they're served. A list rather than a single slot since the screen now
## moves straight on to the next customer mid-visit (see
## _serve_current_customer()), so one visit can serve several people.
var _customers_awaiting_farewell: Array[CustomerNPC] = []

## Phase 6a: the desk interaction remembers which customer was at the front
## of the line when the screen opened (passed to show_screen() so it can
## display "Serving: X"). That customer is only actually popped from the
## queue once TellerScreen reports their request done
## (customer_request_satisfied), or, for a complaint customer, a resolved
## complaint (complaint_resolved) — not just whenever the screen is closed,
## since closing without doing anything (checking a balance, clocking
## in/out) shouldn't silently drop them from the line. The one exception is
## a customer whose transaction was done wrong and never fixed: closing the
## screen sends them off upset (customer_left_unfixed).
func setup() -> void:
	var screen := room.teller_screen
	screen.customer_request_satisfied.connect(_on_teller_customer_request_satisfied)
	screen.customer_left_unfixed.connect(_on_teller_customer_left_unfixed)
	screen.screen_closed.connect(_on_teller_screen_closed)
	screen.complaint_resolved.connect(_on_teller_complaint_resolved)
	screen.customer_refused.connect(_on_teller_customer_refused)

## The window, past the room's gates: the screen opens on whoever is at the
## front of the player's line (or "No customer waiting.").
func open_desk() -> void:
	customer_being_served = room.customer_queue.get_front_customer()
	room.teller_screen.show_screen(customer_being_served)
	_hint_first_customer(customer_being_served)

## Fires once a regular customer's request is done (first try, or after a
## mistake was fixed) — serve them and move on to whoever's next. Complaint
## customers are handled by resolving the complaint instead — see
## _on_teller_complaint_resolved().
func _on_teller_customer_request_satisfied(customer: CustomerNPC) -> void:
	if customer != customer_being_served:
		return
	_serve_current_customer()

## The screen is closing with this customer's mistake unfixed: they leave
## the line upset (CustomerNPC.left_upset picks the farewell line) with the
## same farewell timing as a served customer. The screen is closing, so
## there's no "next customer" to advance to here.
func _on_teller_customer_left_unfixed(customer: CustomerNPC) -> void:
	if customer != customer_being_served:
		return
	var leaving := room.customer_queue.serve_front_customer()
	if leaving != null:
		_customers_awaiting_farewell.append(leaving)
	customer_being_served = null

## Resolving a complaint is how a complaint customer gets served.
func _on_teller_complaint_resolved(customer: CustomerNPC) -> void:
	if customer != customer_being_served:
		return
	_serve_current_customer()

## Refused service (no valid ID): they leave the line, saying their
## CustomerNPC.farewell_line once the screen closes, and the screen moves on
## to whoever's next. Not counted as served for the day's totals.
func _on_teller_customer_refused(customer: CustomerNPC) -> void:
	if customer != customer_being_served:
		return
	var leaving := room.customer_queue.serve_front_customer()
	if leaving != null:
		_customers_awaiting_farewell.append(leaving)
	customer_being_served = room.customer_queue.get_front_customer()
	room.teller_screen.advance_to_customer(customer_being_served)
	_hint_first_customer(customer_being_served)

## Pops the front customer (advancing the rest of the line immediately),
## then moves the screen straight on to whoever's next instead of leaving
## it on "No customer waiting." while people are still in line.
##
## Phase 6i: the served customer's node isn't freed here — it's kept in
## _customers_awaiting_farewell until the screen closes (see
## _on_teller_screen_closed()), so they visibly stick around at the desk
## for the rest of this visit rather than vanishing mid-transaction.
func _serve_current_customer() -> void:
	var served := room.customer_queue.serve_front_customer()
	if served != null:
		_customers_awaiting_farewell.append(served)
		BusinessDay.note_customer_served_by_player()
	customer_being_served = room.customer_queue.get_front_customer()
	room.teller_screen.advance_to_customer(customer_being_served)
	_hint_first_customer(customer_being_served)

## Phase 6i: fires whenever the player closes the Teller screen. Everyone
## this visit served has been waiting here (already out of the queue
## itself, so it kept advancing normally for everyone else) for the screen
## to close before their farewell + walk-away plays.
func _on_teller_screen_closed() -> void:
	for customer in _customers_awaiting_farewell:
		if is_instance_valid(customer):
			room.customer_queue.send_customer_off(customer)
	_customers_awaiting_farewell.clear()

## First-customer hint: only for a regular customer at the desk (a complaint
## customer has no request to complete).
## The ID-check hint comes the first time a customer at the desk needs ID.
func _hint_first_customer(customer: CustomerNPC) -> void:
	if is_instance_valid(customer) and customer.complaint == null:
		room.hud.show_hint_once(HintManager.Hint.FIRST_CUSTOMER)
		if KycPolicy.requires_id(customer):
			room.hud.show_hint_once(HintManager.Hint.ID_CHECK)
