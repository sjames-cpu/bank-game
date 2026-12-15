extends Node2D
class_name CutsceneStage

## A stage for in-world cutscenes (a scene with "stage": see CutsceneScene):
## a .tscn whose root uses this script. Its parts, all found by name:
##
##   Points  Marker2D children, one per named point ("door", "lot_1", ...):
##           where characters stand and walk to. A stage that characters go
##           in and out of needs a point named "door".
##   Props   CutsceneProp children (the blind, ...), changed by "prop" steps.
##   Camera  a Camera2D, still; one centred on (0, 0) is added if missing.
##   Art     anything else: the stage's look.
##
## The shared cutscene player (Cutscenes) shows it in its own small world,
## drawn at 2x over the paused game (CutsceneView.show_stage()), and puts
## the scene's characters under Actors (drawn above everything else here,
## sorted by how far down the stage they stand). Positions are the stage's
## own coordinates: with the camera at (0, 0) the view is 576 x 324 stage
## pixels (the 1152 x 648 window at 2x), x -288 to 288 and y -162 to 162.

const POINTS_NODE: String = "Points"
const PROPS_NODE: String = "Props"
const CAMERA_NODE: String = "Camera"
const ACTORS_NODE: String = "Actors"
## Where characters go in and come out ("go_in", "come_out").
const DOOR_POINT: String = "door"

func _ready() -> void:
	if get_node_or_null(CAMERA_NODE) == null:
		var camera := Camera2D.new()
		camera.name = CAMERA_NODE
		add_child(camera)

## Every named point, in the order they're listed.
func point_names() -> PackedStringArray:
	var names := PackedStringArray()
	var points := get_node_or_null(POINTS_NODE)
	if points != null:
		for child in points.get_children():
			if child is Node2D:
				names.append(String(child.name))
	return names

func has_point(point_name: String) -> bool:
	return point_names().has(point_name)

## Where point `point_name` is, in stage coordinates.
func point(point_name: String) -> Vector2:
	var marker := get_node_or_null("%s/%s" % [POINTS_NODE, point_name]) as Node2D
	if marker == null:
		push_warning("CutsceneStage: no point named \"%s\"." % point_name)
		return Vector2.ZERO
	return marker.position + (marker.get_parent() as Node2D).position

## Every prop, by name, with its states (lower case).
func prop_states() -> Dictionary:
	var props := {}
	var holder := get_node_or_null(PROPS_NODE)
	if holder != null:
		for child in holder.get_children():
			var prop := child as CutsceneProp
			if prop != null:
				props[String(prop.name).to_lower()] = prop.states()
	return props

## The prop named `prop_name` (letter case ignored), or null.
func get_prop(prop_name: String) -> CutsceneProp:
	var holder := get_node_or_null(PROPS_NODE)
	if holder == null:
		return null
	for child in holder.get_children():
		if child is CutsceneProp and String(child.name).to_lower() == prop_name.to_lower():
			return child as CutsceneProp
	return null

## The node the characters stand in (made on first use).
func actors_node() -> Node2D:
	var actors := get_node_or_null(ACTORS_NODE) as Node2D
	if actors == null:
		actors = Node2D.new()
		actors.name = ACTORS_NODE
		actors.y_sort_enabled = true
		add_child(actors)
	return actors
