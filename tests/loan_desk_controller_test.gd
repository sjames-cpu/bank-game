extends "res://tests/support/loan/loan_suite.gd"

## The Loan desk's wiring in the room (a characterization test, written before
## the desk-code extraction moves it out of teller_room.gd into
## LoanDeskController; DESK_CODE_MAP.md). These use only the room's names, so
## they held before the move and still hold after it:
## - every loan desk has its applicant seat, a child of the room on the Staff
##   layer, held by that desk's worker, and every worker is taking walk-ins;
## - the time slots' LoanSlotAdapter holds Loan Desk 1's seat, so the seats
##   exist before SlotWiring places the adapters;
## - the desk opens only once Loan Officer is unlocked;
## - the prompt walks through Clock in, Review applications and Clock out.
## Added with the move: the room's LoanDeskController, and the stand-ins
## (loan_seats, player_loan_seat(), loan_needs_player()) forwarding to it.

const SEAT_NAMES: Dictionary[String, String] = {
	"Loan Desk 1": "SeatLoanDesk1",
	"Loan Desk 2": "SeatLoanDesk2",
	"Loan Desk 3": "SeatLoanDesk3",
}

var lo: LoanOfficerScreen

func before_test() -> void:
	await super()
	lo = room.loan_officer_screen
	for hint: int in HintManager.Hint.values():
		HintManager.mark_shown(hint)

func prompt() -> String:
	return room.interaction_prompt_text(room.loan_officer_desk)

func test_every_loan_desk_has_its_seat_held_by_its_worker() -> void:
	assert_int(room.loan_seats.size()).is_equal(3)
	assert_int(room.loan_desk_workers.size()).is_equal(3)
	for worker in room.loan_desk_workers:
		var seat: LoanDeskSeat = room.loan_seats[worker.slot_name]
		assert_object(worker.seat).is_same(seat)
		assert_str(seat.slot_name).is_equal(worker.slot_name)
		assert_str(seat.name).is_equal(SEAT_NAMES[worker.slot_name])
		assert_object(seat.get_parent()).is_same(room)
		assert_object(seat.layer).is_same(room.staff_layer)
		assert_bool(worker.active).is_true()
	assert_object(room.player_loan_seat()).is_same(room.loan_seats[ScheduleManager.SLOT_LOAN_DESK_1])

func test_the_slot_adapter_holds_loan_desk_1s_seat() -> void:
	assert_object(room.player_loan_seat()).is_not_null()
	assert_object(loan_slot_adapter().seat).is_same(room.player_loan_seat())

func test_the_desk_opens_only_once_loan_officer_is_unlocked() -> void:
	room._on_loan_officer_desk_interacted()
	assert_bool(lo.visible).is_false()
	XPManager.is_loan_officer_unlocked = true
	room._on_loan_officer_desk_interacted()
	assert_bool(lo.visible).is_true()
	lo.hide_screen()

func test_the_prompt_from_clock_in_to_clock_out() -> void:
	XPManager.is_loan_officer_unlocked = true
	start_slots_day()
	assert_str(prompt()).is_equal("E — Clock in (Loan Desk 1)")
	room._on_loan_officer_desk_interacted()
	lo.clock_in_button.pressed.emit()
	lo.hide_screen()
	assert_bool(lo.is_clocked_in()).is_true()
	continue_to_slot(DaySchedule.SLOT_9AM)
	assert_int(lo.applications_left()).is_equal(1)
	assert_str(prompt()).is_equal("E — Review applications (Loan Desk 1)")
	# Gone home at the next card: nothing left, so the prompt says Clock out.
	DayFlow.skip_slot()
	DayFlow.go_home_early()
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.CLOSING)
	assert_int(lo.applications_left()).is_equal(0)
	assert_str(prompt()).is_equal("E — Clock out (Loan Desk 1)")
	assert_str(room.describe_shift_status()).is_equal("On shift — Loan Desk 1")

# --- after the move: the controller and the room's stand-ins -------------------------------

func test_the_room_has_its_loan_desk_controller() -> void:
	var controller: LoanDeskController = room.get_node("LoanDeskController")
	assert_object(room.loan_desk).is_same(controller)
	assert_object(controller.room).is_same(room)

func test_the_stand_ins_forward_to_the_controller() -> void:
	assert_object(room.player_loan_seat()).is_same(room.loan_desk.player_seat())
	assert_dict(room.loan_seats).is_same(room.loan_desk.seats)
	assert_bool(room.loan_needs_player()).is_equal(room.loan_desk.needs_player())
