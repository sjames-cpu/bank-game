# Cutscenes

Every cutscene in the game is a JSON file here, played by the one shared
player, `Cutscenes` (`scripts/core/cutscene_runner.gd`). No role writes its
own cutscene code (ROLE_BOUNDARIES.md).

- `teller/`: the Teller's scenes (Liam)
- `loan/`: the Loan Officer's scenes (James)
- `shared/`: scenes for more than one role (changed on a `shared/` branch)

## A scene

```json
{
	"steps": [
		{"show": "staff_01", "side": "left"},
		{"say": "Morning! The vault's open.", "speaker": "Walter"},
		{"choice": "help", "prompt": "Help Walter count?", "options": ["Yes", "No"], "default": 0},
		{"fade": "out"}
	]
}
```

Step types (one per step):

| Step | What it does |
| --- | --- |
| `{"say": "text", "speaker": "Name"}` | a line; the player moves on with Enter, Space, a click or Next. `speaker` is optional |
| `{"show": "staff_01", "side": "left"}` | a character stands on the left or right |
| `{"hide": "staff_01"}` | a character on screen leaves |
| `{"fade": "out", "seconds": 0.5}` | fade to black (`out`) or back (`in`); `seconds` is optional (0.5) |
| `{"wait": 1.0}` | a pause, in seconds |
| `{"choice": "name", "prompt": "...", "options": ["A", "B"], "default": 0}` | two options; the answer (0 or 1) comes back under `name`, and `default` is what a skip picks |

Characters: `player`, `staff_01` to `staff_10`, `regional_manager`,
`guard_1`, `guard_2`, and the customer looks `customer_a` to `customer_c4`
(see `CutsceneScene.KNOWN_CHARACTERS`). In a scene like this they stand still
as pictures; for walking, use a stage scene.

## A stage scene (people walking in a place)

A stage scene plays in a small world of its own, drawn over the paused game:
a stage (a `.tscn` whose root uses `CutsceneStage`), characters on it, and
steps that move them.

```json
{
	"stage": "res://scenes/cutscenes/teller/stages/bank_front.tscn",
	"walk_speed": 80,
	"actors": [
		{"id": "maria", "look": "staff_10", "at": "lot_front"},
		{"id": "player", "look": "player", "at": "lot_1"}
	],
	"steps": [
		{"fade": "in", "seconds": 1.0},
		{"say": "Wait here.", "speaker": "Maria"},
		{"walk": "maria", "to": ["pavement_mid", "door_front"]},
		{"go_in": "maria"},
		{"prop": "blind", "state": "up"},
		{"come_out": "maria", "to": "door_front"},
		{"go_in": "player", "via": ["pavement_mid", "door_front"], "wait": false},
		{"wait_for": "everyone"},
		{"fade": "out", "seconds": 1.0}
	]
}
```

- `stage`: the stage scene. `actors`: who is on it, each with an `id` the
  steps use, a `look` (one of the characters above) and the point they start
  `at`. `walk_speed`: stage pixels a second (80 if left out).
- Steps `say`, `fade`, `wait` and `choice` work as above; `show` and `hide`
  don't (put people on the stage with `actors`). The stage steps:

| Step | What it does |
| --- | --- |
| `{"walk": "maria", "to": ["a", "b"]}` | walks through the named points (`to` can be one name) |
| `{"go_in": "maria", "via": ["a"]}` | walks through `via` (optional) to the stage's `door` point and is gone |
| `{"come_out": "maria", "to": "a"}` | comes back out of the door and walks to `to` |
| `{"wait_for": ["maria", "player"]}` | waits until they have stopped walking (`"everyone"` for all) |
| `{"prop": "blind", "state": "up"}` | a prop on the stage changes state |

  `walk`, `go_in` and `come_out` wait until the person arrives; add
  `"wait": false` to carry straight on while they walk (then `wait_for`
  later).

**Making a stage**: a `.tscn` with `CutsceneStage` (`scripts/core/cutscene_stage.gd`)
on its root, and children:
- `Points`: `Marker2D`s, each a place people stand or walk through, by name.
  One must be `door` for `go_in` and `come_out`.
- `Props` (optional): each a `CutsceneProp` (`scripts/core/cutscene_prop.gd`)
  whose children are its states (only one shows at a time; it starts on the
  first, or `start_state`).
- `Camera` (optional): a `Camera2D`; without one the stage is centred on
  (0, 0). The stage is drawn at 2x; at the 1152×648 window you see 576×324
  stage pixels around the camera. Keep people above about y 50 below the
  camera's centre, or they stand under the text box.
- The art: anything else (sprites, `ColorRect`s). People are drawn in an
  `Actors` node made for them, sorted by height.

Scene timing (the walking speed, fades, waits) lives in the scene file. A
role's game rules (chances, limits, penalties) stay in its config.

## Playing one

```gdscript
var result := await Cutscenes.play("res://scenes/cutscenes/teller/first_day.json")
if result.choices.get("help") == 0:
	pass # what the answer changes is your role's code
```

A stage scene can swap who plays whom: `Cutscenes.play(path, {"cast":
{"staff_1": "staff_04", "staff_6": ""}})` gives the actor `staff_1` the look
`staff_04` and leaves `staff_6` out (their steps are skipped).

While it plays the game is paused and the current time slot is held. Esc
(or Skip) asks "Skip this scene?"; Yes ends it with every unanswered choice
at its default (`result.skipped` is true).

## Checking

`tests/cutscene_scene_test.gd` checks every `.json` file in this folder. A broken
scene fails the tests with a message naming the file and the step, for
example `res://scenes/cutscenes/teller/first_day.json: step 3: unknown
character "staff_11"`. The game also checks a scene before playing it and
plays nothing (with a warning) if it has a problem.
