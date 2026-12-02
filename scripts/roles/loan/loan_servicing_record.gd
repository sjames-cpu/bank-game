extends RefCounted
class_name LoanServicingRecord

## One servicing action the player took on one loan on one business day
## (LoanServicing.records): which loan (its number), what they did
## (LoanServicing.Action) and the day. Nothing is applied to the loan yet when
## it is made; the effect comes later (End of Day).

var loan_id: int = 0
var action: int = 0
var day: int = 0

static func make(for_loan_id: int, what: int, on_day: int) -> LoanServicingRecord:
	var record := LoanServicingRecord.new()
	record.loan_id = for_loan_id
	record.action = what
	record.day = on_day
	return record

func save_data() -> Dictionary:
	return {"loan_id": loan_id, "action": action, "day": day}

## A saved record, or null when its action isn't one that exists.
static func from_data(data: Dictionary) -> LoanServicingRecord:
	var what := SaveGame.int_of(data, "action", -1)
	if what < 0 or what >= LoanServicing.Action.size():
		return null
	var id := SaveGame.int_of(data, "loan_id", 0)
	if id <= 0:
		return null
	return make(id, what, SaveGame.int_of(data, "day", 0))
