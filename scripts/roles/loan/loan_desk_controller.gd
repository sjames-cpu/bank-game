extends Node
class_name LoanDeskController

## The Loan Officer's desk code in the room, moved out of teller_room.gd
## unchanged (the desk-code extraction, DESK_CODE_MAP.md): every loan desk's
## applicant seat (LoanDeskSeat), the pile's walk-in at Loan Desk 1, and the
## review screen's hooks that seat an applicant and send them off.
##
## The room creates it in _ready() the way it creates its other helpers (a
## name, `room`, add_child, then setup()), before SlotWiring.install(), which
## gives LoanSlotAdapter Loan Desk 1's seat. It has no _process(): the room's
## _process() calls update_walk_in() first each frame, as it always has. The
## room keeps the desk nodes, the staff (each desk's NpcLoanDeskWorker, the
## breaks and the cover teller) and stand-ins under the old names.

var room: TellerRoom

## Each loan desk's applicant seat, by desk slot.
var seats: Dictionary[String, LoanDeskSeat] = {}

## Every loan desk takes walk-in applicants at its seat; only Loan Desk 1's
## worker pauses while the player works it (the room's
## _on_player_clocked_in/_out), and its seat is then the player's
## (update_walk_in()). The seats are the room's children, on its Staff layer.
func setup() -> void:
	for worker in room.loan_desk_workers:
		var seat := LoanDeskSeat.new()
		seat.name = "Seat" + worker.slot_name.replace(" ", "")
		seat.slot_name = worker.slot_name
		seat.layer = room.staff_layer
		room.add_child(seat)
		seats[worker.slot_name] = seat
		worker.seat = seat
		worker.active = true
	var review := room.loan_officer_screen.loan_review_screen
	review.application_shown.connect(_on_loan_application_shown)
	review.decision_recorded.connect(_on_loan_decision_recorded)

func player_seat() -> LoanDeskSeat:
	var seat: LoanDeskSeat = seats.get(ScheduleManager.SLOT_LOAN_DESK_1)
	return seat

## While the player works Loan Desk 1 with applications left, the pile's
## next applicant walks in once the seat is free.
func update_walk_in() -> void:
	var seat := player_seat()
	if seat == null or not seat.is_empty() or not room.loan_officer_screen.is_clocked_in():
		return
	if room.loan_officer_screen.applications_left() <= 0:
		return
	seat.arrive(LoanDeskManager.current_player_application())

## The review screen shows `application`: its applicant is seated at the
## desk, at once if still on the way (another, still leaving, goes at once).
func _on_loan_application_shown(application: LoanApplication) -> void:
	var seat := player_seat()
	if seat == null:
		return
	if seat.application != application:
		seat.clear()
		seat.arrive(application, true)
	seat.seat_now()

## Decided: the applicant reacts and walks out.
func _on_loan_decision_recorded(application: LoanApplication) -> void:
	var seat := player_seat()
	if seat != null and seat.application == application:
		seat.send_off_after_decision(application)
