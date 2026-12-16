extends Node
class_name StaffWalkIn

## Staff walking in from the entrance to their desks at the start of a day,
## with the room fading in from black (the Teller's security entry,
## SecurityEntryDay; shared, so another role can switch it on with its own
## list of desks).
##
## start(room, slots) puts the player just inside the entrance, free to move
## (and to clock in) at once, and sends the staff member of each desk in
## `slots` from the doormat to the desk, one every STAGGER_SECONDS, at their
## normal walking speed (StaffNPC.SPEED), along TellerRoom.route_from_entrance().
## Only staff standing at their desk walk: anyone on a break, at the vault or
## covering a window is left alone. Until they set off they're hidden on the
## doormat; walking or waiting, they're away from the desk (StaffNPC.State.
## WALKING), so their line and loan desk wait, as they already do for a walk.
##
## The black is a full-window ColorRect, the first child of the room's UI
## layer: under every screen, the slot card (layer 3) and the HUD (layer 2),
## so the room fades in under them and nothing can be hidden behind it. It
## never takes input. Like the walkers it is paused with the game.
##
## When the next slot starts (Continue, or Go home early, on the slot card)
## and someone is still walking or waiting at the door, the room goes black
## at once, they're put at their desks, and it fades back in over
## SLOT_FADE_SECONDS: nobody is seen jumping. Before that they just freeze
## behind the teller screen and the card, which pause the game.
##
## One clock: advance(delta), from _process unless `manual` (tests). The node
## frees itself (and its black) when everyone has arrived and the fade is done.

signal finished

## The room fading in from black at the start.
const FADE_IN_SECONDS: float = 1.0
## Between one staff member setting off from the door and the next.
const STAGGER_SECONDS: float = 0.6
## The fade back in after staff still walking are put at their desks.
const SLOT_FADE_SECONDS: float = 0.5
const FADE_NODE: String = "WalkInFade"

var room: TellerRoom
## Stepped by hand (tests) instead of by _process.
var manual: bool = false
var stagger_seconds: float = STAGGER_SECONDS

## Hidden on the doormat, not yet set off, in order.
var waiting: Array[StaffNPC] = []
## Set off and not yet at their desk.
var walking: Array[StaffNPC] = []
## Each walker's desk.
var desk_of: Dictionary[StaffNPC, String] = {}
var fade: ColorRect

var _until_next: float = 0.0
var _fade_left: float = 0.0
var _fade_total: float = 1.0
var _done: bool = false

## Starts a walk-in in `room` for the staff of `slots` (desk slot names, in
## the order they set off).
static func start(on_room: TellerRoom, slots: Array[String], fade_seconds: float = FADE_IN_SECONDS) -> StaffWalkIn:
	var walk_in := StaffWalkIn.new()
	walk_in.name = "StaffWalkIn"
	walk_in.room = on_room
	on_room.add_child(walk_in)
	walk_in._begin(slots, fade_seconds)
	return walk_in

func _begin(slots: Array[String], fade_seconds: float) -> void:
	DayFlow.slot_started.connect(_on_slot_started)
	fade = ColorRect.new()
	fade.name = FADE_NODE
	fade.color = Color.BLACK
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	var ui := room.get_node("UI")
	ui.add_child(fade)
	ui.move_child(fade, 0)
	_fade_total = maxf(fade_seconds, 0.001)
	_fade_left = fade_seconds
	_apply_fade()
	room.place_player_at_entrance()
	for slot_name in slots:
		var npc := room.staff_at(slot_name)
		if npc == null or npc.state != StaffNPC.State.AT_DESK:
			continue
		desk_of[npc] = slot_name
		npc.place_at(TellerRoom.ENTRANCE_DOORMAT, StaffNPC.State.WALKING)
		npc.visible = false
		waiting.append(npc)
	_until_next = 0.0
	advance(0.0)

func _exit_tree() -> void:
	if DayFlow.slot_started.is_connected(_on_slot_started):
		DayFlow.slot_started.disconnect(_on_slot_started)
	if is_instance_valid(fade):
		fade.queue_free()
	# Freed early: nobody stays hidden. (Nothing is moved here: when the room
	# itself is being freed, its nodes may already be leaving the tree.)
	for npc: StaffNPC in waiting:
		if is_instance_valid(npc):
			npc.visible = true
	waiting.clear()
	walking.clear()

func _process(delta: float) -> void:
	if not manual:
		advance(delta)

## Whether anyone is still waiting at the door or walking to their desk.
func is_walking() -> bool:
	_forget_arrived()
	return not waiting.is_empty() or not walking.is_empty()

## The black's opacity now (1 black, 0 gone).
func fade_alpha() -> float:
	return fade.color.a if is_instance_valid(fade) else 0.0

## One step of the walk-in's clock.
func advance(delta: float) -> void:
	if _done:
		return
	if _fade_left > 0.0:
		_fade_left = maxf(0.0, _fade_left - delta)
		_apply_fade()
	_until_next -= delta
	while not waiting.is_empty() and _until_next <= 0.0:
		var next: StaffNPC = waiting.pop_front()
		_set_off(next)
		_until_next += stagger_seconds
	if not is_walking() and _fade_left <= 0.0:
		_finish()

func _set_off(npc: StaffNPC) -> void:
	if not is_instance_valid(npc):
		return
	npc.visible = true
	npc.follow_route(room.route_from_entrance(desk_of[npc]), StaffNPC.State.AT_DESK)
	walking.append(npc)

## Walkers who have arrived (or were freed, or sent somewhere else) are done.
func _forget_arrived() -> void:
	for npc: StaffNPC in walking.duplicate():
		if not is_instance_valid(npc) or npc.state != StaffNPC.State.WALKING:
			walking.erase(npc)
	for npc: StaffNPC in waiting.duplicate():
		if not is_instance_valid(npc):
			waiting.erase(npc)

## The next slot has started (the slot card's Continue or Go home early):
## anyone still out goes to their desk behind a full black, then the room
## fades back in.
func _on_slot_started(_slot: DaySlot) -> void:
	if not is_walking():
		return
	for npc: StaffNPC in waiting + walking:
		_seat(npc)
	waiting.clear()
	walking.clear()
	_fade_total = SLOT_FADE_SECONDS
	_fade_left = SLOT_FADE_SECONDS
	_apply_fade()

## Straight to their desk, visible, facing the customers: a one-point route
## to where they already stand ends at once on their next physics step,
## which turns them to face down the way arriving at a desk always does.
func _seat(npc: StaffNPC) -> void:
	if not is_instance_valid(npc):
		return
	npc.visible = true
	var desk := room.desk_spot(desk_of[npc])
	npc.place_at(desk, StaffNPC.State.WALKING)
	npc.follow_route([desk], StaffNPC.State.AT_DESK)

func _apply_fade() -> void:
	if is_instance_valid(fade):
		fade.color.a = clampf(_fade_left / _fade_total, 0.0, 1.0)

func _finish() -> void:
	_done = true
	finished.emit()
	queue_free()
