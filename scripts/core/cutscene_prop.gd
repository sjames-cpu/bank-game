extends Node2D
class_name CutsceneProp

## A thing on a cutscene stage that changes state, like a window blind that
## goes from down to up. Its child nodes are its states, named after them
## (for example "Down" and "Up"): exactly one is shown at a time. A scene
## changes it with {"prop": "blind", "state": "up"} (names match ignoring
## letter case). It starts in `start_state`, or its first child.

## The state shown when the stage opens ("" for the first child).
@export var start_state: String = ""

## The state shown now (a child's name, lower case).
var state: String = ""

func _ready() -> void:
	var names := states()
	if names.is_empty():
		return
	set_state(start_state if start_state != "" else names[0])

## Every state, lower case, in child order.
func states() -> PackedStringArray:
	var names := PackedStringArray()
	for child in get_children():
		names.append(String(child.name).to_lower())
	return names

func has_state(state_name: String) -> bool:
	return states().has(state_name.to_lower())

## Shows the child named `state_name` and hides the others. False if there's
## no such state (nothing changes).
func set_state(state_name: String) -> bool:
	var wanted := state_name.to_lower()
	if not has_state(wanted):
		return false
	for child in get_children():
		var item := child as CanvasItem
		if item != null:
			item.visible = String(child.name).to_lower() == wanted
	state = wanted
	return true
