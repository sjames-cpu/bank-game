extends CanvasLayer
class_name ProofStage

## PROOF (Teller Step 1a, approach B): a placeholder outdoor stage shown over
## the paused room: flat ground, a block for the bank front and a rectangle
## for its door, with a camera of its own.
##
## It's a separate small world (a SubViewport: in Godot 4 each one draws its
## own 2D world), so the room's camera, bounds and day/night tint are never
## touched. The world is
## drawn at STAGE_SCALE (2x, like the room's normal zoom) with nearest-pixel
## filtering, so the art stays crisp, and the viewport follows the window:
## a wider or taller window shows more ground, never the room. The layer
## keeps processing while the game is paused. A black overlay on top fades
## the stage in and out.

const STAGE_LAYER: int = 3
const STAGE_SCALE: int = 2
const GROUND_COLOUR := Color("#6f7a5a")
const BANK_COLOUR := Color("#c9b48a")
const DOOR_COLOUR := Color("#4a3322")
## The bank front: a block whose bottom edge is at y = BANK_FRONT_Y.
const BANK_FRONT_Y: float = -64.0
const BANK_HALF_WIDTH: float = 200.0
const DOOR_SIZE := Vector2(32, 40)
## Where someone stands to go in at the door.
const DOOR_SPOT := Vector2(0, -52)

var viewport: SubViewport
## The stage's world (characters go here).
var world: Node2D
var camera: Camera2D
var fade: ColorRect

func _init() -> void:
	layer = STAGE_LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.name = "Root"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root)
	var container := SubViewportContainer.new()
	container.name = "View"
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.stretch_shrink = STAGE_SCALE
	container.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	root.add_child(container)
	viewport = SubViewport.new()
	viewport.name = "Stage"
	viewport.snap_2d_transforms_to_pixel = true
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	container.add_child(viewport)
	world = Node2D.new()
	world.name = "World"
	viewport.add_child(world)
	# Far more ground than any window shows, so the room never shows around it.
	_rect(Rect2(-2000, -2000, 4000, 4000), GROUND_COLOUR, "Ground")
	_rect(Rect2(-BANK_HALF_WIDTH, BANK_FRONT_Y - 2000.0, BANK_HALF_WIDTH * 2.0, 2000.0), BANK_COLOUR, "BankFront")
	_rect(Rect2(Vector2(-DOOR_SIZE.x / 2.0, BANK_FRONT_Y - DOOR_SIZE.y), DOOR_SIZE), DOOR_COLOUR, "Door")
	camera = Camera2D.new()
	camera.name = "Camera"
	world.add_child(camera)
	fade = ColorRect.new()
	fade.name = "Fade"
	fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	fade.color = Color(0, 0, 0, 1)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(fade)

func _rect(area: Rect2, colour: Color, rect_name: String) -> void:
	var rect := ColorRect.new()
	rect.name = rect_name
	rect.position = area.position
	rect.size = area.size
	rect.color = colour
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	world.add_child(rect)

## Puts `actor` on the stage (drawn over the ground and the bank).
func add_actor(actor: StageActor) -> void:
	world.add_child(actor)

func fade_alpha() -> float:
	return fade.color.a

func set_fade(alpha: float) -> void:
	fade.color.a = clampf(alpha, 0.0, 1.0)
