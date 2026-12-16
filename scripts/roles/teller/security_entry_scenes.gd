extends RefCounted
class_name SecurityEntryScenes

## The Teller's security-entry cutscenes (Phase B, Teller Step 1: Opening).
## Staff never just walk in: the head teller, Maria, goes in and checks the
## building while the player waits outside, and gives a prearranged
## all-clear signal (raising a blind) when it's safe. If anything looks
## wrong, or the signal doesn't come, staff stay outside and call for help.
##
## The scenes are stage scenes (JSON files in scenes/cutscenes/teller/, on
## the outdoor stage stages/bank_front.tscn), played by the shared player
## (Cutscenes). Their timing (walking speed, fades, waits) is in the scene
## files. Nothing plays them in the day yet: only the F5 debug preview
## (SecurityEntryPreview).

## The full normal entry: Maria explains, checks the building, raises the
## blind, and everyone walks in.
const NORMAL: StringName = &"security_entry_normal"
## The short normal entry, for days after the first: Maria is already at the
## door, goes in, the blind goes up, she comes out and gives the all-clear.
const NORMAL_SHORT: StringName = &"security_entry_normal_short"

const FOLDER: String = "res://scenes/cutscenes/teller/"

## Every scene, in the F5 preview's order.
const ALL: Array[StringName] = [NORMAL, NORMAL_SHORT]

## The scene actors who stand for the staff, in order. Each takes the look of
## one of today's staff (cast()).
const STAFF_ACTORS: Array[String] = ["staff_1", "staff_2", "staff_3", "staff_4", "staff_5", "staff_6"]

## The file of scene part `part`.
static func path_of(part: StringName) -> String:
	return "%s%s.json" % [FOLDER, part]

## Plays `scene` and returns the shared player's result ({"skipped",
## "choices"}).
static func play(scene: StringName) -> Dictionary:
	var result: Dictionary = await Cutscenes.play(path_of(scene), {"cast": cast()})
	return result

## Who stands in the lot on a Teller day: the staff working today's desks
## (ScheduleManager.get_desk_slots(), in order). The cover teller isn't one
## of them: they come in only when the player works Loan Desk 1, so on a
## Teller day they aren't in the room. Each staff actor gets that person's
## look; an actor with nobody to play them is left out (""), so the sixth
## comes only with Teller Window 3, and a vacant desk means one fewer person
## outside. Another role using the walk-in needs a cast rule of its own.
static func cast() -> Dictionary:
	var looks: Array[String] = []
	for slot_name in desk_staff_slots():
		looks.append(ScheduleManager.get_assigned(slot_name).look)
	var result := {}
	for i in STAFF_ACTORS.size():
		result[STAFF_ACTORS[i]] = looks[i] if i < looks.size() else ""
	return result

## Today's staffed desks, in order (ScheduleManager.get_desk_slots()): the
## people in the lot, in the scene's order (cast()), and the ones who walk
## in to their desks after it (SecurityEntryDay, StaffWalkIn).
static func desk_staff_slots() -> Array[String]:
	var slots: Array[String] = []
	for slot: Dictionary in ScheduleManager.get_desk_slots():
		var slot_name := str(slot["name"])
		var member := ScheduleManager.get_assigned(slot_name)
		if member != null and member.look != "":
			slots.append(slot_name)
	return slots
