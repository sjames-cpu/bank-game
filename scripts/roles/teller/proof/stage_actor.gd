extends Node2D
class_name StageActor

## PROOF (Teller Step 1a, approach B): a character on a cutscene stage that
## walks while the game is paused. Not a physics body: Godot turns physics
## off while the tree is paused, so StaffNPC's move_and_slide() walking
## can't run then. advance(delta) moves the position straight towards the
## next point instead, and picks the animation the way StaffNPC does
## (walk_/idle_ + down, up or side; left is side mirrored with flip_h).
## Whoever runs the scene calls advance() (WalkProof, on one clock), so
## tests can step it exactly. The sprite's own animation runs on real time
## because the stage keeps processing while the game is paused.

## The last point of the route has been reached.
signal arrived

var sprite: AnimatedSprite2D
var speed: float = TellerConfig.SCENE_WALK_SPEED
## "down", "up" or "side"; with `facing_left`, side is mirrored.
var facing: String = "down"
var facing_left: bool = false

var _route: Array[Vector2] = []

## A character in `frames` (any of the game's character SpriteFrames)
## standing at `at`, facing down.
static func make(frames: SpriteFrames, at: Vector2) -> StageActor:
	var actor := StageActor.new()
	actor.sprite = AnimatedSprite2D.new()
	actor.sprite.name = "AnimatedSprite2D"
	actor.sprite.sprite_frames = frames
	actor.add_child(actor.sprite)
	actor.position = at
	return actor

func _ready() -> void:
	# The same shadow and outline as in the room.
	CharacterFx.attach(self, sprite)
	_update_animation(false)

## Walks through `points` in order.
func walk_route(points: Array[Vector2]) -> void:
	_route = points.duplicate()

func is_walking() -> bool:
	return not _route.is_empty()

## Moves `delta` seconds along the route: at most one point is reached per
## call, and the character stops exactly on it.
func advance(delta: float) -> void:
	if _route.is_empty():
		return
	var to_target := _route[0] - position
	var step := speed * delta
	if to_target.length() <= step:
		position = _route[0]
		_route.pop_front()
		if _route.is_empty():
			_update_animation(false)
			arrived.emit()
		return
	_update_facing(to_target)
	position += to_target.normalized() * step
	_update_animation(true)

func _update_facing(direction: Vector2) -> void:
	if absf(direction.x) > absf(direction.y):
		facing = "side"
		facing_left = direction.x < 0.0
	else:
		facing = "down" if direction.y > 0.0 else "up"

func _update_animation(is_moving: bool) -> void:
	var anim_name := StringName(("walk_" if is_moving else "idle_") + facing)
	sprite.flip_h = facing == "side" and facing_left
	if sprite.animation != anim_name or not sprite.is_playing():
		sprite.play(anim_name)
