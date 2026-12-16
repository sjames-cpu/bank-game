extends Node

## Autoload singleton: the Loan Officer role's own career data (Phase B on),
## saved in the career's "roles" > "loan" section and reset with the career
## (ROLE_BOUNDARIES.md: a role saves its data in its own section; a role
## doesn't register autoloads of its own, so this one is registered for it).
##
## Keep the Loan Officer's new saved values here: either in `section` (saved
## as it is), or as variables of their own, written by save_data() and read
## back by load_data(). Saves come back through JSON, so read numbers with
## SaveGame.int_of()/float_of() and the other typed getters. A save without
## this section loads it empty.
##
## The open files waiting for documents (`pipeline`, LoanPipeline) are saved
## under the key PIPELINE_KEY of this section, only while there is something
## to save, so a career that never used them saves exactly what it did
## before, and a save without the key loads an empty pipeline.

const PIPELINE_KEY: String = "file_pipeline"

## The open closings (`closings`, LoanClosings) are saved under CLOSINGS_KEY,
## only once a closing has existed, in the same way.
const CLOSINGS_KEY: String = "closings"

## The servicing actions the player has taken on late loans (`servicing`,
## LoanServicing) are saved under SERVICING_KEY, only while there are any.
const SERVICING_KEY: String = "servicing"

## Free-form saved data for the Loan Officer role.
var section: Dictionary = {}

## The files waiting for documents.
var pipeline: LoanPipeline = LoanPipeline.new()

## The approved loans waiting for their closing day.
var closings: LoanClosings = LoanClosings.new()

## The player's servicing actions on late loans (loan servicing): applied to
## the loans at each End of Day (LoanBookManager.close_day()), dropped once the
## loan settles.
var servicing: LoanServicing = LoanServicing.new()

## The role the player chose on each business day (day number to
## PlayerShift.Role), noted as the day's slots start (LoanSlotAdapter). The
## clock on a returned file, and on a closing, counts only the days recorded
## as Loan Officer (LoanFile.is_overdue(), LoanClosing.is_overdue()), and a
## servicing case's window leaves out the days recorded as any other role
## (LoanServicing.effective_resolve_day()).
##
## Kept small, in two shapes, and saved only as needed:
## - While a file or a closing is open: every recorded role (Loan Officer days
##   included), from the oldest open request or due day on.
## - While only a late loan (a servicing case) needs it: only the days recorded
##   as another role, from the day after the oldest late notice on. The Loan
##   Officer days are not kept or saved, so a career that never works another
##   role saves exactly what it always did.
## Both shapes can hold at once (files and a case): then the first shape's
## range is kept as well as the other roles' days back to the case's.
var role_days: Dictionary = {}

const ROLES_KEY: String = "file_roles"

func _ready() -> void:
	# A promotion passes every open file to the staff; a demotion starts clean.
	XPManager.branch_manager_unlocked.connect(_on_promoted)
	XPManager.branch_manager_demoted.connect(_on_demoted)

## The autoloads outlive the room, and tests reset them: let go with the node.
func _exit_tree() -> void:
	if XPManager.branch_manager_unlocked.is_connected(_on_promoted):
		XPManager.branch_manager_unlocked.disconnect(_on_promoted)
	if XPManager.branch_manager_demoted.is_connected(_on_demoted):
		XPManager.branch_manager_demoted.disconnect(_on_demoted)

## Promoted to Branch Manager: the Loan Desk is staffed from now on, so every
## open file (waiting or returned) is closed quietly, with no penalty, no
## history record and no booking, and the day's End of Day says so. The role
## days go with them.
##
## Open closings go to the staff too (LoanBookManager.pass_closings_to_staff():
## they stop the ones with a problem and fund the rest, with no Score or
## Reputation change), so no closing is left open.
func _on_promoted() -> void:
	pipeline.pass_to_staff(GameClock.day)
	LoanBookManager.pass_closings_to_staff()
	servicing.clear()
	role_days.clear()

## Demoted back to Loan Officer: the pipeline was emptied at the promotion,
## and nothing can bring an old file or role day back, so the player starts
## clean and the clock starts from the day they are back.
func _on_demoted() -> void:
	pipeline.close_all()
	closings.close_all()
	servicing.clear()
	role_days.clear()

func reset() -> void:
	section = {}
	pipeline = LoanPipeline.new()
	closings = LoanClosings.new()
	servicing = LoanServicing.new()
	role_days = {}

## Notes that the player's role on `day` is `role` (NONE is ignored: nothing
## was chosen), and drops the days no open file can need.
func note_role(day: int, role: PlayerShift.Role) -> void:
	if role == PlayerShift.Role.NONE:
		return
	role_days[day] = role
	_prune_roles()

func _prune_roles() -> void:
	var files_open := _files_open()
	var oldest_file := GameClock.day
	if files_open:
		oldest_file = closings.oldest_due_day(GameClock.day)
		for file in pipeline.files:
			oldest_file = mini(oldest_file, file.request_day)
	var case_from := LoanServicing.oldest_window_day()
	for day: int in role_days.keys():
		var kept_for_files := files_open and day >= oldest_file
		var kept_for_case := case_from != -1 and day >= case_from and LoanServicing.is_other_role_day(day)
		if not (kept_for_files or kept_for_case):
			role_days.erase(day)

## Whether an open file or closing needs every recorded role.
func _files_open() -> bool:
	return not (pipeline.is_empty() and closings.is_empty())

## The role days to save: every one while a file or closing is open, else only
## the other roles' days a servicing case can use (see `role_days`).
func _role_days_to_save() -> Dictionary:
	if _files_open():
		return role_days
	var case_from := LoanServicing.oldest_window_day()
	var kept := {}
	if case_from == -1:
		return kept
	for day: int in role_days:
		if day >= case_from and LoanServicing.is_other_role_day(day):
			kept[day] = role_days[day]
	return kept

func save_data() -> Dictionary:
	var data := section.duplicate(true)
	if not pipeline.is_empty() or pipeline.next_file_number > 1 or pipeline.log_day > 0:
		data[PIPELINE_KEY] = pipeline.save_data()
	if closings.has_data():
		data[CLOSINGS_KEY] = closings.save_data()
	if servicing.has_data():
		data[SERVICING_KEY] = servicing.save_data()
	# The roles matter only while a file or a closing is open, or (the other
	# roles' days only) while a late loan's servicing window can use them.
	var days_to_save := _role_days_to_save()
	if not days_to_save.is_empty():
		var roles := {}
		for day: int in days_to_save:
			roles[str(day)] = days_to_save[day]
		data[ROLES_KEY] = roles
	return data

func load_data(data: Dictionary) -> void:
	section = data.duplicate(true)
	section.erase(PIPELINE_KEY)
	section.erase(ROLES_KEY)
	section.erase(CLOSINGS_KEY)
	section.erase(SERVICING_KEY)
	servicing = LoanServicing.new()
	servicing.load_data(SaveGame.dict_of(data, SERVICING_KEY))
	closings = LoanClosings.new()
	closings.load_data(SaveGame.dict_of(data, CLOSINGS_KEY))
	pipeline = LoanPipeline.new()
	pipeline.load_data(SaveGame.dict_of(data, PIPELINE_KEY))
	role_days = {}
	var saved_roles := SaveGame.dict_of(data, ROLES_KEY)
	for key: String in saved_roles:
		if key.is_valid_int():
			var role := clampi(SaveGame.int_of(saved_roles, key, PlayerShift.Role.NONE), PlayerShift.Role.NONE, PlayerShift.Role.BRANCH_MANAGER)
			if role != PlayerShift.Role.NONE:
				role_days[key.to_int()] = role

## Asks for `items` on `application` today (LoanPipeline.request()), rolled
## from this career's seed. Null if refused.
func request_documents(application: LoanApplication, items: Array[int]) -> LoanFile:
	return pipeline.request(application, items, GameClock.day, LoanDeskManager.career_seed)

## The start of a work day (LoanSlotAdapter, at Opening): returned files that
## were not decided in time are withdrawn, each costing LoanConfig.WITHDRAWN_*
## once (the Score, the Reputation, and the XP a Score point is worth), and
## the day's file log starts. Whatever role the player has today. Returns the
## files withdrawn now.
func start_of_day() -> Array[LoanFile]:
	# Nothing from the pipeline runs for a Branch Manager: any file left
	# (a save from before the promotion handler) is passed to the staff.
	if XPManager.is_branch_manager_unlocked:
		pipeline.pass_to_staff(GameClock.day)
		# A closing left over (a save from before the promotion handler) goes the
		# same way.
		LoanBookManager.pass_closings_to_staff()
		role_days.clear()
		return []
	var withdrawn := pipeline.start_of_day(GameClock.day, role_days, withdrawal_cost)
	# Closings past their Loan Officer days lapse (before the role days they
	# need are pruned).
	for lapsed in closings.start_of_day(GameClock.day, role_days, closing_lapse_cost):
		# A good applicant lost to a lapse counts as turned away (the quiet
		# expiry counts nothing).
		if lapsed.counts_as_turned_away_if_lapsed():
			LoanBookManager.count_turned_away(lapsed.approved_amount, true)
	_prune_roles()
	return withdrawn

## What a withdrawn file costs the player, applied now: LoanConfig.WITHDRAWN_*,
## but never so much Reputation that it reaches 0 (that would write a report,
## and a withdrawal comes at Opening, before today's role is even chosen), and
## never a gain (at Reputation 0 it costs none).
## Returns {"score", "reputation"} as applied.
func withdrawal_cost(_file: LoanFile) -> Dictionary:
	return _apply_lapse_cost()

## What a closing that lapsed costs the player: the same as a withdrawn file
## (LoanConfig.WITHDRAWN_*, with the same Reputation floor). Returns
## {"score", "reputation"} as applied.
func closing_lapse_cost(_closing: LoanClosing) -> Dictionary:
	return _apply_lapse_cost()

## The Reputation cost is never positive and never takes Reputation to 0 (that
## would write a report at Opening, before the day's role is even chosen): at
## 0 or 1 it costs nothing, at 2 or more LoanConfig.WITHDRAWN_REPUTATION.
func _apply_lapse_cost() -> Dictionary:
	var reputation := mini(0, maxi(LoanConfig.WITHDRAWN_REPUTATION, 1 - ReputationManager.reputation))
	ScoreManager.add_shift_score(LoanConfig.WITHDRAWN_SCORE)
	XPManager.add_shift_xp(LoanConfig.WITHDRAWN_SCORE)
	if reputation != 0:
		ReputationManager.add_reputation(reputation)
	return {"score": LoanConfig.WITHDRAWN_SCORE, "reputation": reputation}
