extends Node
class_name TellerDeskController

## The Teller's desk code in the room, moved out of teller_room.gd unchanged
## (the desk-code extraction, DESK_CODE_MAP.md): opening the Player Teller
## Window with the customer at the front of the line, the serving flow and
## the farewells, the Teller's hints, the clock-out check, the clock-in and
## clock-out wiring, a customer giving up in the player's line, and the
## Teller parts of the room's marker, "E — …" prompt and HUD shift line.
##
## The room creates it in _ready() the way it creates its other helpers (a
## name, `room`, add_child, then setup()), where the teller wiring has always
## been, before SlotWiring.install(). The room keeps the desk nodes, the
## window's re-entry guard and its promotion and cover-teller gates
## (_on_teller_desk_interacted(), which then calls open_desk()), and
## stand-ins under the old names. The window's name (PLAYER_TELLER_WINDOW)
## stays the room's, since the cover teller uses it too.

## Phase 6g: Reputation penalty when a queued customer abandons the line
## (see CustomerQueue.customer_abandoned). Deliberately smaller in magnitude
## than MAJOR_DISCREPANCY_REPUTATION (-5, teller_screen.gd) since this is a
## systemic pacing issue rather than a direct error the player made, and
## smaller than even a dismissive complaint response (-3,
## customer_complaints_data.gd) for the same reason.
const ABANDONMENT_REPUTATION_PENALTY: int = -2

## B2: abandoning also costs Score, so ignoring customers can't pay — the
## same cost as a wrong request (TellerScreen.CUSTOMER_REQUEST_WRONG_SCORE).
## No XP is taken, matching a wrong request.
const ABANDONMENT_SCORE_PENALTY: int = TellerScreen.CUSTOMER_REQUEST_WRONG_SCORE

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

## The F5 debug preview of the security-entry cutscenes (made in setup()).
var security_entry_preview: SecurityEntryPreview
## The security entry into the day, scene and staff walk-in (F6 for now;
## made in setup()).
var security_entry_day: SecurityEntryDay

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
##
## Every connection is made in the order the room always made it. The
## teller screen's shift_clocked_out reaches, in this order: the player's
## line ends its shift, this controller forgets the customer being served,
## XPManager grants a promotion held during the shift, InterviewManager
## counts a probation shift, and the room's _on_shift_completed (shared by
## every desk's clock-out) saves, last; SlotWiring connects
## PlayerShift.report_clock_out after all of them
## (tests/teller_clock_out_order_test.gd).
func setup() -> void:
	var screen := room.teller_screen
	var queue := room.customer_queue
	screen.ending_count_started.connect(room.hud.show_hint_once.bind(HintManager.Hint.FIRST_CLOCK_OUT))
	screen.customer_request_satisfied.connect(_on_teller_customer_request_satisfied)
	screen.customer_left_unfixed.connect(_on_teller_customer_left_unfixed)
	screen.screen_closed.connect(_on_teller_screen_closed)
	screen.complaint_resolved.connect(_on_teller_complaint_resolved)
	screen.customer_refused.connect(_on_teller_customer_refused)
	screen.drawer_went_over_limit.connect(room.hud.show_hint_once.bind(HintManager.Hint.DRAWER_LIMIT))
	screen.remaining_shift_work = remaining_shift_work
	screen.shift_clocked_in.connect(queue.start_shift)
	screen.shift_clocked_out.connect(queue.end_shift)
	screen.shift_clocked_out.connect(_on_teller_shift_clocked_out)
	# A Branch Manager promotion earned mid-shift waits for clock-out.
	screen.shift_clocked_in.connect(XPManager.begin_player_shift.bind(TellerRoom.PLAYER_TELLER_WINDOW))
	screen.shift_clocked_out.connect(XPManager.end_player_shift.bind(TellerRoom.PLAYER_TELLER_WINDOW))
	# Probation counts completed teller shifts without a new report.
	screen.shift_clocked_in.connect(InterviewManager.begin_teller_shift)
	screen.shift_clocked_out.connect(InterviewManager.end_teller_shift)
	# Saved last, once the promotion and probation above have settled.
	screen.shift_clocked_out.connect(room._on_shift_completed)
	queue.customer_abandoned.connect(_on_customer_abandoned)
	# The F5 debug preview of the security-entry cutscenes.
	security_entry_preview = SecurityEntryPreview.new()
	security_entry_preview.name = "SecurityEntryPreview"
	security_entry_preview.room = room
	add_child(security_entry_preview)
	# The security entry into the day: F6 plays it (debug builds).
	security_entry_day = SecurityEntryDay.new()
	security_entry_day.name = "SecurityEntryDay"
	security_entry_day.room = room
	add_child(security_entry_day)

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

## The marker over the Player Teller Window: someone waits in the player's
## line on shift.
func needs_player() -> bool:
	return room.teller_screen.shift_state == TellerScreen.ShiftState.CLOCKED_IN and not room.customer_queue.queue.is_empty()

## The Player Teller Window's prompt past the room's promotion and
## cover-teller branches (`key`: the interact key's name).
func prompt_text(key: String) -> String:
	var teller_action := "Clock in"
	if room.teller_screen.shift_state == TellerScreen.ShiftState.CLOCKED_IN:
		teller_action = "Clock out" if remaining_shift_work() == "" else "Serve customers"
	return "%s — %s (%s)" % [key, teller_action, TellerRoom.PLAYER_TELLER_WINDOW]

## The Teller part of the HUD's shift line, or "" off shift there.
func status_part() -> String:
	if room.teller_screen.shift_state != TellerScreen.ShiftState.CLOCKED_IN:
		return ""
	var teller_part := TellerRoom.PLAYER_TELLER_WINDOW
	# In a work slot the HUD's slot line counts the customers; from
	# Closing, say who is still waiting to be served.
	var waiting := room.customer_queue.queue.size()
	if BusinessDay.doors_closed() and waiting > 0:
		teller_part += " · %d customer%s still waiting" % [waiting, "" if waiting == 1 else "s"]
	return teller_part

## First-customer hint: only for a regular customer at the desk (a complaint
## customer has no request to complete).
## The ID-check hint comes the first time a customer at the desk needs ID.
func _hint_first_customer(customer: CustomerNPC) -> void:
	if is_instance_valid(customer) and customer.complaint == null:
		room.hud.show_hint_once(HintManager.Hint.FIRST_CUSTOMER)
		if KycPolicy.requires_id(customer):
			room.hud.show_hint_once(HintManager.Hint.ID_CHECK)

## Customers the player's shift will still bring: none once the doors have
## closed for the day, so the ones that never came don't block clock-out.
func customers_still_to_arrive() -> int:
	if BusinessDay.doors_closed():
		return 0
	return room.customer_queue.get_customers_left_to_spawn()

## Backs TellerScreen.remaining_shift_work: clock-out is allowed only once
## every customer this shift brings has been handled (served, complaint
## resolved, or abandoned) — the per-shift cap has been reached, the queue
## is empty, and nobody is mid-service. A customer at the desk waiting for a
## mistake to be corrected, or for Complete Transaction, is still in the
## queue, so they block clock-out too (named separately). Returns "" when
## that's the case, otherwise a short description of what's left for the
## error message.
func remaining_shift_work() -> String:
	# Time slots: the shift runs until Closing, whatever's left.
	var refusal := ShiftSlotAdapter.clock_out_refusal()
	if refusal != "":
		return refusal
	var parts: PackedStringArray = []
	var waiting := room.customer_queue.queue.size()
	if is_instance_valid(customer_being_served) and room.customer_queue.queue.has(customer_being_served):
		if customer_being_served.was_mistake:
			parts.append("%s is still waiting for a correction" % customer_being_served.display_name)
			waiting -= 1
		elif room.teller_screen.has_uncompleted_transactions():
			parts.append("%s's transaction isn't completed yet" % customer_being_served.display_name)
			waiting -= 1
	if waiting > 0:
		parts.append("%d %scustomer%s still waiting" % [waiting, "more " if parts.size() > 0 else "", "" if waiting == 1 else "s"])
	var to_arrive := customers_still_to_arrive()
	if to_arrive > 0:
		parts.append("%d more customer%s still to arrive" % [to_arrive, "" if to_arrive == 1 else "s"])
	if parts.is_empty() and is_instance_valid(customer_being_served):
		parts.append("still serving %s" % customer_being_served.display_name)
	return ", ".join(parts)

## Clock-out frees every queued customer (CustomerQueue.end_shift()), so
## whoever this visit was about to serve no longer exists — clear the
## reference and the "Serving: X" UI rather than leaving them stale.
func _on_teller_shift_clocked_out() -> void:
	customer_being_served = null
	room.teller_screen.set_serving_customer(null)

## Fires when CustomerQueue removes a customer whose patience ran out before
## being served. If they happened to be whoever the desk interaction was
## about to serve, clear that reference/UI — belt-and-suspenders, since the
## tree being paused whenever the screen is actually open should already
## prevent a customer mid-visit from reaching that state (see
## CustomerNPC._process()'s doc comment).
func _on_customer_abandoned(customer: CustomerNPC) -> void:
	if customer_being_served == customer:
		customer_being_served = null
		room.teller_screen.set_serving_customer(null)
	ScoreManager.add_shift_score(ABANDONMENT_SCORE_PENALTY)
	ReputationManager.add_reputation(ABANDONMENT_REPUTATION_PENALTY)
	room.teller_screen.note_customer_abandoned(ABANDONMENT_SCORE_PENALTY, ABANDONMENT_REPUTATION_PENALTY)
	HistoryManager.add_record(
		DecisionRecord.Role.TELLER,
		"Customer abandoned the line: %s" % customer.display_name,
		"Abandoned"
	)
