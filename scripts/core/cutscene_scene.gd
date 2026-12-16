extends RefCounted
class_name CutsceneScene

## A cutscene scene file (JSON) loaded and checked for the shared cutscene
## player (Cutscenes). A scene is an object with a "steps" list; each step is
## an object with exactly one of these step types:
##
##   {"say": "Good morning.", "speaker": "Walter"}   a line (speaker optional)
##   {"show": "staff_01", "side": "left"}            a character steps in
##   {"hide": "staff_01"}                            a character on screen leaves
##   {"fade": "out", "seconds": 0.5}                 to black ("out") or back ("in")
##   {"wait": 0.5}                                   a pause, in seconds
##   {"choice": "answer", "prompt": "Ready?",
##    "options": ["Yes", "Not yet"], "default": 1}   two options; the answer
##                                                   (0 or 1) is returned under
##                                                   "answer", "default" if skipped
##
## Characters are the game's own character art (KNOWN_CHARACTERS). Problems
## are collected in `errors`, each naming the file and the step in plain
## English; a scene with any error isn't played.
##
## A stage scene (in-world, played on a stage instead of with still
## pictures) also has a "stage" (a CutsceneStage .tscn), "actors" (who is on
## the stage: an id, a look from KNOWN_CHARACTERS and the named point they
## start at) and optionally "walk_speed" (stage pixels a second,
## DEFAULT_WALK_SPEED if left out). Its steps may also be:
##
##   {"walk": "maria", "to": ["pavement", "door_front"]}  walks through named
##                                                   points ("to" may be one
##                                                   name); the scene waits
##                                                   for them unless
##                                                   "wait": false
##   {"go_in": "maria", "via": ["door_front"]}       walks (through "via", if
##                                                   given) to the stage's
##                                                   "door" point and is gone;
##                                                   "wait": false as for walk
##   {"come_out": "maria", "to": "door_front"}       back out of the door,
##                                                   walking to "to"
##   {"wait_for": ["maria", "player"]}               until they've stopped
##                                                   walking ("everyone": all)
##   {"prop": "blind", "state": "up"}                a prop changes state
##
## say, wait, fade and choice work in stage scenes too; show and hide (the
## still pictures) don't. The stage is loaded while checking, so a point,
## prop or state that doesn't exist is reported here, with the step.

const STEP_TYPES: Array[String] = ["say", "show", "hide", "fade", "wait", "choice"]
const SIDES: Array[String] = ["left", "right"]
const FADES: Array[String] = ["in", "out"]
const DEFAULT_FADE_SECONDS: float = 0.5

## The steps only a stage scene has.
const STAGE_STEP_TYPES: Array[String] = ["walk", "go_in", "come_out", "wait_for", "prop"]
## Stage steps that move someone; these may carry "wait": false.
const MOVING_STEPS: Array[String] = ["walk", "go_in", "come_out"]
## The still-picture steps a stage scene doesn't use.
const PICTURE_STEPS: Array[String] = ["show", "hide"]
## Stage pixels a second: the room's staff (StaffNPC.SPEED) and customers
## walk at 80 too, a little slower, like Stardew's.
const DEFAULT_WALK_SPEED: float = 80.0
## "wait_for": "everyone" waits for every actor.
const EVERYONE: String = "everyone"

## Every character a scene may show: the player, the staff looks, the
## Regional Manager, the armored truck's guards and the customer looks.
const KNOWN_CHARACTERS: Array[String] = [
	"player",
	"staff_01", "staff_02", "staff_03", "staff_04", "staff_05",
	"staff_06", "staff_07", "staff_08", "staff_09", "staff_10",
	"regional_manager", "guard_1", "guard_2",
	"customer_a", "customer_a2", "customer_a3", "customer_a4",
	"customer_b", "customer_b2", "customer_b3", "customer_b4",
	"customer_c", "customer_c2", "customer_c3", "customer_c4",
]

## Where the scene came from (named in every error).
var path: String = ""
## The checked steps, each with its "type" added.
var steps: Array[Dictionary] = []
var errors: PackedStringArray = []
## A stage scene's stage (empty for a still-picture scene).
var stage_path: String = ""
var walk_speed: float = DEFAULT_WALK_SPEED
## A stage scene's actors: {"id", "look", "at"}, in order.
var actors: Array[Dictionary] = []

## The stage's points and props (with their states), read while checking.
var _stage_points: PackedStringArray = []
var _stage_props: Dictionary = {}
## While checking: actors on the stage, and those gone in at the door.
var _gone: Array[String] = []

## The scene in `file_path`, checked.
static func load_file(file_path: String) -> CutsceneScene:
	if not FileAccess.file_exists(file_path):
		var missing := CutsceneScene.new()
		missing.path = file_path
		missing._error("the file doesn't exist")
		return missing
	return parse(FileAccess.get_file_as_string(file_path), file_path)

## A scene from JSON `text` (named `file_path` in errors), checked.
static func parse(text: String, file_path: String) -> CutsceneScene:
	var scene := CutsceneScene.new()
	scene.path = file_path
	var json := JSON.new()
	if json.parse(text) != OK:
		scene._error("isn't valid JSON (line %d: %s)" % [json.get_error_line(), json.get_error_message()])
		return scene
	scene._check(json.data)
	return scene

## The character art for `character` (one of KNOWN_CHARACTERS).
static func frames_for(character: String) -> SpriteFrames:
	return load("res://assets/sprites/%s_frames.tres" % character) as SpriteFrames

func is_valid() -> bool:
	return errors.is_empty()

## Whether this is a stage scene (in-world) rather than still pictures.
func has_stage() -> bool:
	return stage_path != ""

## A stage scene's actor ids, in order.
func actor_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	for actor in actors:
		ids.append(str(actor["id"]))
	return ids

## The choice keys in the scene, with their defaults: what a skip returns
## for choices not yet answered.
func choice_defaults() -> Dictionary:
	var defaults := {}
	for step in steps:
		if step["type"] == "choice":
			defaults[step["choice"]] = step["default"]
	return defaults

func _error(message: String, step: int = -1) -> void:
	var where := "" if step < 0 else "step %d: " % (step + 1)
	errors.append("%s: %s%s" % [path, where, message])

func _check(data: Variant) -> void:
	if not data is Dictionary:
		_error("must be an object with a \"steps\" list")
		return
	var root: Dictionary = data
	if root.has("stage"):
		if not _check_stage(root):
			return
	else:
		for key: String in ["actors", "walk_speed"]:
			if root.has(key):
				_error("\"%s\" only works in a scene with a \"stage\"" % key)
				return
	var list: Variant = root.get("steps")
	if not list is Array:
		_error("needs a \"steps\" list")
		return
	var raw_steps: Array = list
	if raw_steps.is_empty():
		_error("its \"steps\" list is empty")
		return
	var on_screen: Array[String] = []
	var choice_keys: Array[String] = []
	for i in raw_steps.size():
		var raw: Variant = raw_steps[i]
		if not raw is Dictionary:
			_error("must be an object, like {\"say\": \"...\"}", i)
			continue
		var step: Dictionary = raw
		var known_types: Array[String] = STEP_TYPES.duplicate()
		known_types.append_array(STAGE_STEP_TYPES)
		var types: Array[String] = []
		for type in known_types:
			if step.has(type):
				types.append(type)
		# "wait": false on a step that moves someone is an option, not a wait.
		if types.has("wait") and step.get("wait") is bool:
			for moving in MOVING_STEPS:
				if types.has(moving):
					types.erase("wait")
					break
		if types.is_empty():
			var listed := known_types if has_stage() else STEP_TYPES
			_error("unknown step type (keys: %s); use one of %s" % [", ".join(PackedStringArray(step.keys())), ", ".join(PackedStringArray(listed))], i)
			continue
		if types.size() > 1:
			_error("has more than one step type (%s); use one per step" % ", ".join(PackedStringArray(types)), i)
			continue
		if not has_stage() and STAGE_STEP_TYPES.has(types[0]):
			_error("\"%s\" only works in a scene with a \"stage\"" % types[0], i)
			continue
		if has_stage() and PICTURE_STEPS.has(types[0]):
			_error("\"%s\" isn't used in a stage scene: put characters on the stage with \"actors\"" % types[0], i)
			continue
		var checked := step.duplicate(true)
		checked["type"] = types[0]
		if _check_step(types[0], checked, i, on_screen, choice_keys):
			steps.append(checked)

## Checks one step (adding defaults); false if it has a problem.
func _check_step(type: String, step: Dictionary, i: int, on_screen: Array[String], choice_keys: Array[String]) -> bool:
	match type:
		"say":
			if not _is_text(step.get("say")):
				_error("\"say\" needs the line's text", i)
				return false
			if step.has("speaker") and not step.get("speaker") is String:
				_error("\"speaker\" must be text", i)
				return false
		"show":
			var character: Variant = step.get("show")
			if not character is String or not KNOWN_CHARACTERS.has(character):
				_error("unknown character \"%s\"; use one of %s" % [str(character), ", ".join(PackedStringArray(KNOWN_CHARACTERS))], i)
				return false
			var side: Variant = step.get("side")
			if not side is String or not SIDES.has(side):
				_error("\"show\" needs \"side\": \"left\" or \"right\"", i)
				return false
			var shown: String = character
			if on_screen.has(shown):
				_error("shows \"%s\", who is already on screen" % shown, i)
				return false
			on_screen.append(shown)
		"hide":
			var character: Variant = step.get("hide")
			if not character is String or not on_screen.has(character):
				_error("hides \"%s\", who isn't on screen" % str(character), i)
				return false
			var hidden: String = character
			on_screen.erase(hidden)
		"fade":
			var direction: Variant = step.get("fade")
			if not direction is String or not FADES.has(direction):
				_error("\"fade\" must be \"in\" or \"out\"", i)
				return false
			if step.has("seconds") and not _is_seconds(step.get("seconds")):
				_error("\"seconds\" must be a number of seconds", i)
				return false
			step["seconds"] = _number(step.get("seconds", DEFAULT_FADE_SECONDS))
		"wait":
			if not _is_seconds(step.get("wait")) or _number(step.get("wait")) <= 0.0:
				_error("\"wait\" must be a number of seconds above 0", i)
				return false
			step["wait"] = _number(step.get("wait"))
		"choice":
			if not _is_text(step.get("choice")):
				_error("\"choice\" needs a name for its answer", i)
				return false
			var key: String = step.get("choice")
			if choice_keys.has(key):
				_error("the choice name \"%s\" is used twice" % key, i)
				return false
			if not _is_text(step.get("prompt")):
				_error("the choice needs a \"prompt\"", i)
				return false
			var options_value: Variant = step.get("options")
			var options: Array = options_value if options_value is Array else []
			if options.size() != 2 or not _is_text(options[0]) or not _is_text(options[1]):
				_error("the choice needs \"options\": a list of exactly 2 texts", i)
				return false
			var default: Variant = step.get("default")
			var picked := _number(default)
			if picked != 0.0 and picked != 1.0:
				_error("the choice needs a valid \"default\": 0 or 1 (the option a skip picks)", i)
				return false
			step["default"] = 0 if picked == 0.0 else 1
			choice_keys.append(key)
		"walk":
			var walker: Variant = _present_actor(step.get("walk"), "walk", i)
			if walker == null:
				return false
			var route: Variant = _point_list(step.get("to"), "to", i, true)
			if route == null:
				return false
			step["to"] = route
			if not _check_wait_option(step, i):
				return false
		"go_in":
			var goer: Variant = _present_actor(step.get("go_in"), "go_in", i)
			if goer == null:
				return false
			if not _stage_points.has(CutsceneStage.DOOR_POINT):
				_error("the stage has no \"%s\" point to go in at" % CutsceneStage.DOOR_POINT, i)
				return false
			var via: Variant = _point_list(step.get("via", []), "via", i, false)
			if via == null:
				return false
			step["via"] = via
			if not _check_wait_option(step, i):
				return false
			_gone.append(str(goer))
		"come_out":
			var comer: Variant = step.get("come_out")
			if not _is_text(comer) or not actor_ids().has(str(comer)):
				_error("unknown actor \"%s\"; the scene's actors are %s" % [str(comer), ", ".join(actor_ids())], i)
				return false
			if not _gone.has(str(comer)):
				_error("\"%s\" hasn't gone in, so can't come out" % str(comer), i)
				return false
			if not _stage_points.has(CutsceneStage.DOOR_POINT):
				_error("the stage has no \"%s\" point to come out of" % CutsceneStage.DOOR_POINT, i)
				return false
			var out_route: Variant = _point_list(step.get("to"), "to", i, true)
			if out_route == null:
				return false
			step["to"] = out_route
			if not _check_wait_option(step, i):
				return false
			_gone.erase(str(comer))
		"wait_for":
			var who: Variant = step.get("wait_for")
			var who_list: Array = who if who is Array else []
			if who is String and who == EVERYONE:
				pass
			elif not who_list.is_empty():
				for waited: Variant in who_list:
					if not _is_text(waited) or not actor_ids().has(str(waited)):
						_error("unknown actor \"%s\"; the scene's actors are %s" % [str(waited), ", ".join(actor_ids())], i)
						return false
			else:
				_error("\"wait_for\" needs a list of actors, or \"%s\"" % EVERYONE, i)
				return false
		"prop":
			var prop_name: Variant = step.get("prop")
			if not _is_text(prop_name) or not _stage_props.has(str(prop_name).to_lower()):
				_error("unknown prop \"%s\"; the stage's props are %s" % [str(prop_name), ", ".join(PackedStringArray(_stage_props.keys()))], i)
				return false
			var states: PackedStringArray = _stage_props[str(prop_name).to_lower()]
			var state: Variant = step.get("state")
			if not _is_text(state) or not states.has(str(state).to_lower()):
				_error("the prop \"%s\" has no state \"%s\"; its states are %s" % [str(prop_name), str(state), ", ".join(states)], i)
				return false
	return true

## Reads "stage", "walk_speed" and "actors"; false (with an error) if
## anything is wrong, when the steps aren't checked.
func _check_stage(root: Dictionary) -> bool:
	var stage_value: Variant = root.get("stage")
	if not _is_text(stage_value):
		_error("\"stage\" must be the path of a stage scene (.tscn)")
		return false
	var stage_file: String = stage_value
	if not ResourceLoader.exists(stage_file):
		_error("the stage \"%s\" doesn't exist" % stage_file)
		return false
	var packed := load(stage_file) as PackedScene
	if packed == null:
		_error("the stage \"%s\" isn't a scene (.tscn)" % stage_file)
		return false
	var instance := packed.instantiate()
	var stage := instance as CutsceneStage
	if stage == null:
		instance.free()
		_error("the stage \"%s\" must use CutsceneStage (scripts/core/cutscene_stage.gd)" % stage_file)
		return false
	_stage_points = stage.point_names()
	_stage_props = stage.prop_states()
	stage.free()
	stage_path = stage_file
	if root.has("walk_speed"):
		var speed := _number(root.get("walk_speed"))
		if speed <= 0.0:
			_error("\"walk_speed\" must be a number above 0 (stage pixels a second)")
			return false
		walk_speed = speed
	var list: Variant = root.get("actors")
	var actor_list: Array = list if list is Array else []
	if actor_list.is_empty():
		_error("a stage scene needs \"actors\": a list like {\"id\": \"maria\", \"look\": \"staff_10\", \"at\": \"door\"}")
		return false
	for raw: Variant in actor_list:
		if not raw is Dictionary:
			_error("each actor must be an object like {\"id\": \"maria\", \"look\": \"staff_10\", \"at\": \"door\"}")
			return false
		var actor: Dictionary = raw
		var actor_id: Variant = actor.get("id")
		if not _is_text(actor_id) or actor_id == EVERYONE:
			_error("each actor needs an \"id\" (a name for the steps to use; not \"%s\")" % EVERYONE)
			return false
		if actor_ids().has(str(actor_id)):
			_error("the actor \"%s\" is listed twice" % str(actor_id))
			return false
		var look: Variant = actor.get("look")
		if not look is String or not KNOWN_CHARACTERS.has(look):
			_error("the actor \"%s\" has an unknown look \"%s\"; use one of %s" % [str(actor_id), str(look), ", ".join(PackedStringArray(KNOWN_CHARACTERS))])
			return false
		var at: Variant = actor.get("at")
		if not _is_text(at) or not _stage_points.has(str(at)):
			_error("the actor \"%s\" starts at an unknown point \"%s\"; the stage's points are %s" % [str(actor_id), str(at), ", ".join(_stage_points)])
			return false
		actors.append({"id": str(actor_id), "look": str(look), "at": str(at)})
	return true

## The actor a step names, if they're on the stage (not gone in); else null,
## with an error.
func _present_actor(value: Variant, field: String, i: int) -> Variant:
	if not _is_text(value) or not actor_ids().has(str(value)):
		_error("unknown actor \"%s\"; the scene's actors are %s" % [str(value), ", ".join(actor_ids())], i)
		return null
	if _gone.has(str(value)):
		_error("\"%s\" has gone in, so can't \"%s\" (use \"come_out\" first)" % [str(value), field], i)
		return null
	return str(value)

## A point name or a list of them, as a list; null (with an error) if any
## isn't one of the stage's points, or if `needed` and there are none.
func _point_list(value: Variant, field: String, i: int, needed: bool) -> Variant:
	var names: Array = []
	if value is String:
		names = [value]
	elif value is Array:
		names = value
	else:
		_error("\"%s\" must be a point's name or a list of them" % field, i)
		return null
	if needed and names.is_empty():
		_error("\"%s\" needs at least one point" % field, i)
		return null
	var checked: Array = []
	for point: Variant in names:
		if not _is_text(point) or not _stage_points.has(str(point)):
			_error("unknown point \"%s\"; the stage's points are %s" % [str(point), ", ".join(_stage_points)], i)
			return null
		checked.append(str(point))
	return checked

## "wait" on a moving step: true or false (true if left out).
func _check_wait_option(step: Dictionary, i: int) -> bool:
	if not step.has("wait"):
		step["wait"] = true
	elif not step.get("wait") is bool:
		_error("\"wait\" here must be true or false", i)
		return false
	return true

static func _is_text(value: Variant) -> bool:
	if not value is String:
		return false
	var text: String = value
	return text.strip_edges() != ""

static func _is_seconds(value: Variant) -> bool:
	return _number(value) >= 0.0

## `value` as a number, or -1 if it isn't one (JSON numbers come back as
## floats; tests may hand in ints).
static func _number(value: Variant) -> float:
	if value is int:
		var whole: int = value
		return whole
	if value is float:
		var real: float = value
		return real
	return -1.0
