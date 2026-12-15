extends Node2D
class_name CutsceneActor

## A character on a cutscene stage (Cutscenes, stage scenes). It walks while
## the game is paused, so it doesn't use physics (Godot turns physics off
## then): step() moves it straight towards the next point at `speed` and it
## stops exactly on each one. The animation is picked like StaffNPC's:
## walk_ or idle_ with down, up or side, left being side mirrored.
##
## The room's shadow and outline (CharacterShadow, CharacterOutline), but
## not its motion driver, which stands still while the game is paused:
## instead it breathes on the cutscene's own clock, with the same whole-pixel
## step and timing as CharacterMotion (a 1-pixel rise every
## BREATH_STEP_SECONDS, a 1-pixel dip for SETTLE_SECONDS on stopping, still
## while walking), and holds still with Effects off (EffectsSetting).
##
## Going in at a door: go_in() walks to it and then the character is gone
## (hidden); come_out() puts them back at the door.

## The last point of a route has been reached.
signal arrived

var id: String = ""
var sprite: AnimatedSprite2D
var outline: CharacterOutline
var speed: float = CutsceneScene.DEFAULT_WALK_SPEED
## "down", "up" or "side"; with `facing_left`, side is mirrored.
var facing: String = "down"
var facing_left: bool = false
## Gone in at a door (hidden) until come_out().
var gone: bool = false
## Where this character's breathing is in its cycle (spreads a group out).
var phase: float = 0.0
## The breathing's whole-pixel offset now: 0, -1 (breath) or +1 (settle).
var offset_y: int = 0

var _route: Array[Vector2] = []
var _going_in: bool = false
var _settle_left: float = 0.0

## A character with `frames` (any of the game's character SpriteFrames) at
## `at`, facing down.
static func make(actor_id: String, frames: SpriteFrames, at: Vector2) -> CutsceneActor:
	var actor := CutsceneActor.new()
	actor.id = actor_id
	actor.name = actor_id
	actor.sprite = AnimatedSprite2D.new()
	actor.sprite.name = "AnimatedSprite2D"
	actor.sprite.sprite_frames = frames
	actor.add_child(actor.sprite)
	actor.position = at
	return actor

func _ready() -> void:
	outline = CharacterOutline.new()
	outline.name = CharacterFx.OUTLINE_NODE
	outline.sprite = sprite
	add_child(outline)
	move_child(outline, 0)
	var shadow := CharacterShadow.new()
	shadow.name = CharacterFx.SHADOW_NODE
	add_child(shadow)
	move_child(shadow, 0)
	_update_animation(false)

## Walks through `points` in order.
func walk_route(points: Array[Vector2]) -> void:
	_route = points.duplicate()
	_going_in = false

## Walks through `points` (the last being the door) and is gone there.
func go_in(points: Array[Vector2]) -> void:
	walk_route(points)
	_going_in = true
	if _route.is_empty():
		_disappear()

## Back out at `door`, facing down, then walks through `points`.
func come_out(door: Vector2, points: Array[Vector2]) -> void:
	gone = false
	visible = true
	position = door
	facing = "down"
	facing_left = false
	_update_animation(false)
	walk_route(points)

func is_walking() -> bool:
	return not _route.is_empty()

## One tick of `delta` seconds: walking (at most one point reached per
## tick), then breathing at `clock` (the cutscene's own time).
func step(delta: float, clock: float, effects_on: bool) -> void:
	var was_walking := is_walking()
	if was_walking:
		_walk(delta)
	if gone:
		return
	_breathe(delta, clock, effects_on, was_walking)

func _walk(delta: float) -> void:
	var to_target := _route[0] - position
	var travel := speed * delta
	if to_target.length() <= travel:
		position = _route[0]
		_route.pop_front()
		if _route.is_empty():
			_update_animation(false)
			if _going_in:
				_disappear()
			arrived.emit()
		return
	_update_facing(to_target)
	position += to_target.normalized() * travel
	_update_animation(true)

func _disappear() -> void:
	_going_in = false
	gone = true
	visible = false

func _breathe(delta: float, clock: float, effects_on: bool, was_walking: bool) -> void:
	if not effects_on:
		_settle_left = 0.0
		_set_offset(0)
		return
	if is_walking():
		_settle_left = 0.0
		_set_offset(0)
		return
	if was_walking:
		_settle_left = CharacterMotion.SETTLE_SECONDS
	if _settle_left > 0.0:
		_settle_left -= delta
		_set_offset(1)
		return
	var in_breath := fposmod(clock + phase, CharacterMotion.BREATH_PERIOD) >= CharacterMotion.BREATH_STEP_SECONDS
	_set_offset(-1 if in_breath else 0)

func _set_offset(pixels: int) -> void:
	if pixels == offset_y:
		return
	offset_y = pixels
	sprite.position = Vector2(0.0, float(pixels))
	if outline != null:
		outline.refresh()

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
