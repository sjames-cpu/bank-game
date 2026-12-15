extends "res://tests/support/teller/teller_suite.gd"

## The outdoor stage of the Teller's security-entry scenes
## (scenes/cutscenes/teller/stages/bank_front.tscn): its named points, the
## blind, and the confirmed layout. The bank front is at the top with the
## door and the blind's window facing down, the pavement just below it, the
## street along the bottom and the parking lot on the left. Everything fits
## the still camera, nobody stands in the street, and nobody stands under
## the text box.

const STAGE_PATH := "res://scenes/cutscenes/teller/stages/bank_front.tscn"
const POINTS: Array[String] = [
	"lot_front", "lot_1", "lot_2", "lot_3", "lot_4", "lot_5", "lot_6", "lot_7",
	"pavement_west", "pavement_mid", "door_front", "door",
]
## The view with the camera at (0, 0): the 1152 x 648 window at 2x.
const VIEW := Rect2(-288, -162, 576, 324)
## A character's sprite reaches this far from its point (16 x 24, centred).
const HALF_SPRITE := Vector2(8, 12)

var stage: CutsceneStage

func before_test() -> void:
	await super.before_test()
	stage = (load(STAGE_PATH) as PackedScene).instantiate() as CutsceneStage
	# In the test's tree, not a stage's own world: its camera mustn't take
	# over the room's view.
	(stage.get_node(CutsceneStage.CAMERA_NODE) as Camera2D).enabled = false
	add_child(stage)

func after_test() -> void:
	Cutscenes.stop()
	Cutscenes.manual = false
	if is_instance_valid(stage):
		stage.free()
	await super.after_test()

func art_rect(art_name: String) -> Rect2:
	var rect := stage.get_node("Art/" + art_name) as ColorRect
	return Rect2(rect.position, rect.size)

func test_the_stage_has_its_named_points() -> void:
	assert_object(stage).is_not_null()
	assert_array(Array(stage.point_names())).is_equal(POINTS)
	assert_bool(stage.has_point(CutsceneStage.DOOR_POINT)).is_true()

func test_the_camera_is_still_and_centred() -> void:
	var camera := stage.get_node(CutsceneStage.CAMERA_NODE) as Camera2D
	assert_object(camera).is_not_null()
	assert_vector(camera.position).is_equal(Vector2.ZERO)
	assert_bool(camera.position_smoothing_enabled).is_false()

func test_the_blind_starts_down_and_goes_up() -> void:
	var blind := stage.get_prop("blind")
	assert_object(blind).is_not_null()
	assert_array(Array(blind.states())).is_equal(["down", "up"])
	assert_str(blind.state).is_equal("down")
	assert_bool((blind.get_node("Down") as CanvasItem).visible).is_true()
	assert_bool((blind.get_node("Up") as CanvasItem).visible).is_false()
	assert_bool(blind.set_state("up")).is_true()
	assert_bool((blind.get_node("Up") as CanvasItem).visible).is_true()
	assert_bool((blind.get_node("Down") as CanvasItem).visible).is_false()

func test_the_whole_front_fits_the_still_camera() -> void:
	for art_name: String in ["DoorFrame", "WindowFrame", "SideWindowFrame", "FarWindowFrame", "Car1", "Car2", "Car3"]:
		assert_bool(VIEW.encloses(art_rect(art_name))).override_failure_message("%s isn't in view" % art_name).is_true()
	for point_name in POINTS:
		var sprite := Rect2(stage.point(point_name) - HALF_SPRITE, HALF_SPRITE * 2.0)
		assert_bool(VIEW.encloses(sprite)).override_failure_message("someone at %s isn't in view" % point_name).is_true()

func test_the_layout_is_bank_at_the_top_street_at_the_bottom_lot_on_the_left() -> void:
	var wall := art_rect("BankWall")
	var pavement := art_rect("Pavement")
	var street := art_rect("Street")
	var lot := art_rect("ParkingLot")
	# The door and the blind's window are on the front's bottom edge, facing down.
	assert_float(art_rect("DoorFrame").end.y).is_equal(wall.end.y)
	assert_float(art_rect("WindowFrame").end.y).is_less(wall.end.y)
	assert_float(pavement.position.y).is_equal(wall.end.y)
	assert_float(street.position.y).is_greater(pavement.end.y)
	assert_float(lot.end.x).is_less_equal(wall.position.x)
	# The window with the blind is right next to the door.
	var blind_cloth := stage.get_node("Props/Blind/Down/Cloth") as ColorRect
	assert_bool(art_rect("WindowGlass").encloses(Rect2(blind_cloth.position, blind_cloth.size))).is_true()

func test_nobody_stands_in_the_street() -> void:
	var kerb := art_rect("Kerb")
	for point_name in POINTS:
		assert_float(stage.point(point_name).y + HALF_SPRITE.y).override_failure_message("%s is in the street" % point_name).is_less_equal(kerb.position.y)

func test_the_group_starts_in_the_lot_and_the_walk_in_is_along_the_pavement() -> void:
	var lot := art_rect("ParkingLot")
	var pavement := art_rect("Pavement")
	for point_name: String in ["lot_front", "lot_1", "lot_2", "lot_3", "lot_4", "lot_5", "lot_6", "lot_7"]:
		assert_bool(lot.has_point(stage.point(point_name))).override_failure_message("%s isn't in the lot" % point_name).is_true()
	for point_name: String in ["pavement_west", "pavement_mid", "door_front"]:
		assert_bool(pavement.has_point(stage.point(point_name))).override_failure_message("%s isn't on the pavement" % point_name).is_true()
	# Maria walks right along the pavement, then up into the door.
	assert_float(stage.point("pavement_west").x).is_less(stage.point("pavement_mid").x)
	assert_float(stage.point("pavement_mid").x).is_less(stage.point("door_front").x)
	assert_float(stage.point("door").x).is_equal(stage.point("door_front").x)
	assert_float(stage.point("door").y).is_less(stage.point("door_front").y)
	assert_bool(art_rect("Door").has_point(stage.point("door"))).is_true()

func test_nobody_stands_under_the_text_box() -> void:
	var actors := []
	for i in POINTS.size():
		actors.append({"id": "p%d" % i, "look": "player", "at": POINTS[i]})
	var json := JSON.stringify({"stage": STAGE_PATH, "actors": actors, "steps": [{"say": "A line long enough to wrap onto a second line, as Maria's longest lines do in these scenes.", "speaker": "Maria"}]})
	var scene := CutsceneScene.parse(json, "x.json")
	assert_array(Array(scene.errors)).is_empty()
	Cutscenes.manual = true
	assert_bool(Cutscenes.start(scene)).is_true()
	await get_tree().process_frame
	await get_tree().process_frame
	var box_top := Cutscenes.view.dialogue_panel.get_global_rect().position.y
	# Where the stage draws each point on screen (its own world, at 2x).
	var to_screen := Cutscenes.view.stage_viewport.get_canvas_transform()
	for point_name in POINTS:
		var feet := (to_screen * (stage.point(point_name) + Vector2(0, HALF_SPRITE.y))) * float(CutsceneView.STAGE_SCALE)
		assert_float(feet.y).override_failure_message("someone at %s is under the text box (feet at %d, box at %d)" % [point_name, feet.y, box_top]).is_less(box_top)
