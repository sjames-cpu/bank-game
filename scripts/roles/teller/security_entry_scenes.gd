extends RefCounted
class_name SecurityEntryScenes

## The Teller's security-entry cutscenes (Phase B, Teller Step 1: Opening).
## Staff never just walk in: the head teller, Maria, goes in and checks the
## building while the player waits outside, and gives a prearranged
## all-clear signal (raising a blind) when it's safe. If anything looks
## wrong, or the signal doesn't come, staff stay outside and call for help.
##
## The scenes are JSON files in scenes/cutscenes/teller/, played by the
## shared player (Cutscenes). Nothing plays them in the day yet: only the F5
## debug preview (SecurityEntryPreview).

## The full normal entry: Maria checks the building, the blind goes up.
const NORMAL: StringName = &"security_entry_normal"

const FOLDER: String = "res://scenes/cutscenes/teller/"

## Every scene, in the F5 preview's order.
const ALL: Array[StringName] = [NORMAL]

## The file of scene part `part`.
static func path_of(part: StringName) -> String:
	return "%s%s.json" % [FOLDER, part]

## Plays `scene` and returns the shared player's result ({"skipped",
## "choices"}).
static func play(scene: StringName) -> Dictionary:
	var result: Dictionary = await Cutscenes.play(path_of(scene))
	return result
