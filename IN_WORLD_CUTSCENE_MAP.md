# In-world cutscenes: what exists today (map)

Status: read-only mapping, 2026-12-15. No code was changed. Commit 2 of the
security-entry work is on hold. Commit 1 (`881b93f`: the normal scene as a
visual-novel cutscene, the F5 preview) is in `main`.

The goal: a Stardew-style scene on a real map outside the bank. The head
teller walks in to check, the blind goes up, everyone walks in, then a slow
fade into gameplay where the staff walk from the door to their desks.

Line numbers are from `main` at `90fe0c9` + `881b93f`.

**Decided (2026-12-15):** approach B, done in steps (C). The outdoor area is a
separate stage with its own camera; the real player stays in the room and a
stand-in appears on the stage. The design is in Liam's
`Teller_Step1_Security_Entry_Spec.md` (not in the repo). See "Proof result" at
the end.

---

## 1. Maps and scenes

**There is no outside area.** The whole game world is one room scene,
`scenes/world/teller_room.tscn`, script `scripts/world/teller_room.gd`
(`TellerRoom`).

**How the room is built:**
- The floor and walls are one `TileMapLayer` with `RoomBuilder`
  (`scripts/world/room_builder.gd`), filled in code in `_ready()`
  (lines 66-74). It isn't painted in the editor.
- Size: 24 x 22 tiles (`ROOM_WIDTH`, `ROOM_HEIGHT`, lines 30-31), each tile
  32 px.
- The only "outside" is 2 rows of sidewalk below the bottom wall
  (`OUTSIDE_ROWS`, line 46, drawn at lines 73-74). The sidewalk tiles are
  solid, so the player can't step onto it.
- The entrance is a 2-tile gap in the bottom wall, columns 11-12
  (`ENTRANCE_DOOR_COLUMNS`, line 54), drawn as a doormat.
- The world is 768 x 768 px in total.
- The tile set is in `teller_room.tscn` itself (lines 48-71):
  - source 0: `assets/tilesets/placeholder_tiles.png`, 192 x 32, six tiles
    (marble, lobby wall, wood, office wall, rug, runner)
  - source 1: `assets/tilesets/outdoor_tiles.png`, 64 x 32, two tiles
    (doormat, sidewalk)
  - physics layer 1 is the walls.
- Furniture is placed in the `.tscn` as sprites under `Decor` and the desk
  nodes.

**The camera** (`scripts/world/room_camera.gd`, `RoomCamera`):
- It's a child of the Player (`teller_room.tscn` line 151, zoom 2x), so it
  follows the player.
- It's clamped to `teller_room.room_bounds()` (`teller_room.gd`
  lines 539-542), which is the tile map's used area. If tiles are added
  outside, the bounds grow by themselves.
- Z switches to the 1x overview.
- `tests/camera_zoom_test.gd` line 92 asserts the bounds are exactly
  `Rect2(0, 0, 768, 768)`.

**Day/night:** `day_night_cycle.gd` tints the world by the game clock. At
Opening (8:30 AM) it's full daylight (`colour_at()`, line 60).

**What adding an outside area would involve.** There are two ways:
- **a. Extend the room south.** Add more rows below the wall: a wider street
  or plaza, a window with a blind in the bottom wall, and a door.
  - The camera bounds grow automatically, so `camera_zoom_test.gd`'s
    768 x 768 check would have to change. That's an existing test, so it
    needs your approval.
  - The player would see the street in normal play. The sidewalk would
    stay solid, so it's view-only.
  - Touches the shared files `room_builder.gd`, `teller_room.tscn` (its tile
    set) and the tile art.
- **b. A separate "stage" in the same room scene.** Put an exterior map
  (its own `TileMapLayer` and props) far away from the bank inside the
  room's world (for example at y = 2000), with its own `Camera2D`. The
  cutscene makes that camera current, then hands back to the player's
  camera.
  - Nothing about the bank's tiles, bounds or camera changes, and the room
    keeps running underneath.
  - The stage is a scene of its own, so it could live in Teller folders and
    be added by Teller code (like the F5 preview node).
  - The catch: the exterior and the real entrance don't connect. The walk
    from the door into the bank happens in the real room after the fade.
- **Not a good fit: a separate scene file loaded with `change_scene`.** The
  room holds the whole day's state. `SlotWiring.install()` starts the day
  in the room's `_ready()` (line 283), so leaving the room scene and coming
  back would rebuild everything.

## 2. Movement

**Nothing is grid-snapped and nothing uses tweens.** Every character walks in
straight lines from point to point at a fixed speed, using `CharacterBody2D`
with `move_and_slide()` in `_physics_process()`. There's no pathfinding:
routes are hand-made lists of points that stay clear of the walls.

- **Staff** (`scripts/npc/staff_npc.gd`, `StaffNPC`, speed 110):
  - `follow_route(points, end_state)` (lines 104-109) walks a list of points
    and emits `route_finished`.
  - `place_at(point, state)` (lines 123-128) jumps to a spot.
  - `finish_route()` (lines 113-120) jumps to the end, which tests use.
  - Walking happens in `_physics_process()` (lines 130-155). The character
    faces where it walks and returns to facing down at a desk.
  - `say(text)` (lines 92-97) shows a speech line above them.
  - Used for many scripted walks already: the break-room trip, the cover
    teller, the vault witness, the armored-truck crew and the loan
    applicants.
- **Customers** (`scripts/npc/customer_npc.gd`, `CustomerNPC`):
  `walk_to(point)` (line 231), `walk_route(points)` (line 237) and
  `is_walking()` (line 244), the same straight-line walking (lines
  298-322).
- **The armored-truck crew already walk in from outside.** They're `StaffNPC`
  nodes placed at `ENTRANCE` (384, 690) and given a route in
  (`scripts/world/armored_truck_visit.gd` lines 23-24, 68-76). Loan
  applicants do the same (`loan_desk_seat.gd` lines 25, 85, 109-114).
- **The player** (`scripts/player/player_movement.gd`, `PlayerMovement`,
  speed 200):
  - Moves only from the keyboard (`_physics_process()`, lines 18-28).
  - Has no "walk to point" function and no switch to turn the keys off.
- **Walking animations:** every character has the same six animations,
  `idle_down`, `idle_up`, `idle_side`, `walk_down`, `walk_up` and
  `walk_side`. Left is `walk_side` mirrored (`flip_h`). The walk is 4
  frames at 8 fps (ART.md). The player, every staff look, the guards, the
  Regional Manager and all 12 customer looks have them.
- **What's reusable for scripted moves:**
  - For NPCs, `StaffNPC` as it is: `place_at()`, `follow_route()`,
    `route_finished` and `say()`. A cutscene actor can simply be a
    `StaffNPC` (scene `scenes/characters/staff_npc.tscn`) with any look.
    Its name label is always shown, which is fine for Maria (a name tag)
    and could be blank for the player stand-in.
  - For the player, there's nothing. Either the real player node needs a
    "scripted" mode (a shared file), or the scene shows a stand-in in the
    player's look (`player` frames) and hides or moves the real player.
- **Pausing freezes all of this.** These are ordinary pausable nodes.
  `CharacterMotionDriver` (breathing, `scripts/world/fx/`) also stops while
  the game is paused (`character_motion_driver.gd` line 13). When the game
  is paused Godot also turns physics off, which `move_and_slide()` needs.
  So a character that walks during a paused game would have to move by
  setting its position directly, not by physics. That's untested here and
  would need a small spike.

## 3. Start of day

- **The player at Opening:** the Player node starts at (384, 624), just
  inside the entrance (`teller_room.tscn` line 139). That's only when the
  room scene loads, from the slot screen or the pause menu.
  - "Start Day N+1" doesn't reload the room. It calls
    `BusinessDay.start_next_day()` (`teller_room.gd` line 410) and then
    `SlotDayController.start_day()` (`scripts/core/slot_day_controller.gd`
    lines 32-36), which starts DayFlow.
  - The player stays wherever they were at End of Day, and so do the staff.
- **Desk staff** are placed instantly, with no walking:
  - `_place_staff()` (`teller_room.gd` lines 763-771, called from
    `_ready()` at line 254 and when the schedule is confirmed, line 828)
    creates one `StaffNPC` per assigned desk.
  - `_place_slot_staff()` (lines 774-786) `place_at()`s each one at their
    desk's `StaffSpot`, or in the break room if the player works that desk.
  - Nobody walks in at the start of a day, and nothing moves them back at
    "Start Day N+1".
- **The loan desk workers** (`NpcLoanDeskWorker`) get the staff member
  placed above. Loan Desk 1's walks to the break room (`_route_to_break()`,
  lines 963-972) when the player clocks in there (lines 836-848).
- **The cover teller** is created when the player clocks in at Loan Desk 1.
  They're placed in the break room and walk to the Player Teller Window
  (`_start_cover()`, lines 888-909).
- **The staff pacer** (`scripts/core/staff_slot_pacer.gd`) doesn't place
  anybody. It only sets how many customers or applicants each staff desk
  may take in each work slot.
- **So "staff walk from the door to their desks" is new behaviour**, and it
  lives in `teller_room.gd`. The staff list (`_staff_by_slot`) and desk spots
  (`_desk_spot()`, line 948) are private to the room. Doing it for real
  needs a small public function there. That's a shared file, and it
  affects every role's day, not only the Teller's.

## 4. How player input is locked today

There's one mechanism: pausing the game (`get_tree().paused = true`).
- Desk screens, letters, onboarding, the slot card, the pause menu and
  Cutscenes all pause the game. The world nodes are pausable, so the
  player's movement (`_physics_process()`), the desks' E key
  (`interactable.gd` lines 29-34) and the room's `_process()` all stop.
- The screens themselves run while the game is paused.
- There's no separate "lock the player" switch.
- The pause menu opens only while nothing else has the game paused
  (`pause_menu.gd` line 58). During a non-pausing in-world scene, Esc would
  open the pause menu unless something stops it.
- **The consequence for an in-world scene:** if it pauses the game, the
  player is locked but the actors freeze too, unless they're made to run
  while paused (see section 2). If it doesn't pause, the actors walk
  normally, but the player can walk around, press E on desks and open the
  pause menu, unless a new lock is added. At Opening the lobby is quiet
  (no customers before 9 AM), which helps.

## 5. The cutscene player (Cutscenes)

Files: `scripts/core/cutscene_runner.gd` (the `Cutscenes` autoload),
`cutscene_scene.gd` (the JSON format and its check) and `cutscene_view.gd`
(the screen). All three are shared (`scripts/core/`).

- **What an in-world scene could reuse:**
  - **The text box:** `CutsceneView.show_line()`, `show_choice()` and
    `hide_dialogue()` (`cutscene_view.gd` lines 170-187). It's a CanvasLayer
    (layer 4, line 41) at the bottom centre, already checked to fit clear of
    the HUD (`cutscene_test.gd`). It draws over whatever is behind it, so
    over the world too.
  - **The skip question:** `show_skip_confirm()` / `hide_skip_confirm()`
    (lines 212-219), and the runner's Esc handling (`cutscene_runner.gd`
    lines 116-130, 138-150).
  - **The fade:** `set_fade()` (line 209), a full-screen black overlay. It's
    good for the "slow fade into gameplay".
  - **The slot hold:** `DayFlow.hold(HOLD_REASON)` in `start()` (line 82),
    released in `_finish()` (lines 200-219). Teller code may also call
    `hold()`/`release()` itself (ROLE_BOUNDARIES.md).
  - **The JSON format and its check** (`CutsceneScene`): a scene file that
    lists steps, checked by `tests/cutscene_scene_test.gd`.
- **What it can't do today:**
  - It always pauses the game (line 81).
  - It draws characters as big still sprites on a black screen
    (`show_character()`, lines 189-198), not in the world.
  - It has no step to walk, face a direction, move the camera or change a
    prop (the blind).
  - It can't branch (see the commit 1 plan).
- **ROLE_BOUNDARIES.md rule 3** (section 5, line 171) says: "If version 1
  can't do something (for example walking characters), that's a
  `shared/...` change to the player, not a second player." So a Teller-only
  in-world player built beside Cutscenes would break that rule. Driving
  `CutsceneView` directly from Teller code would also count as a second
  player. In-world walking is meant to be added to the shared player.

## 6. Art

- **The generator** (`tools/art/generate_characters.py`, Python standard
  library only):
  - It makes **characters and icons only**: the staff uniform looks
    (lines 187-240), the Regional Manager, the guards (lines 242-262), the
    extra customer looks and the 8 x 8 attention icons (drawn as pixel maps,
    `ICONS`, line 305 onward).
  - It recolours the original player and customer sheets and edits a few
    pixels (`recolour()`, `set_in_frames()`, `recolour_below()`).
  - `--check` (run by `run_tests.sh` and CI) fails if any output is out of
    date.
- **Tiles and furniture aren't generated.**
  - `placeholder_tiles.png` and the `furniture_*.png` sprites are
    lym221-not's hand-drawn originals (ART.md lines 7-11).
  - `outdoor_tiles.png` (the doormat and sidewalk) was added later "in the
    same style" (ART.md line 13), also as a fixed PNG.
- **A bank exterior** (front wall, door, a window with a blind up and down,
  pavement, maybe a road and a kerb) would be new tiles and sprites. There
  are two ways:
  - Draw them as PNGs, like the outdoor tiles: no tool change, but
    hand-made.
  - Draw them as pixel maps in the generator, like the icons, so `--check`
    covers them. More work, and the generator is used by both roles.

  The blind could be one sprite with two frames, or two sprites.
- **A police look:** easy with the generator, like `guard_uniform()`
  (lines 258-262). For example: a navy jacket and trousers, a light-blue
  shirt and a silver badge, recoloured from the player body, plus one line
  in `outputs()` (lines 339-341). Then add `police_officer` to `StaffLooks`
  (if it's used in the world) and to `CutsceneScene.KNOWN_CHARACTERS` (if
  it's used in the visual-novel player). Both lists are shared.
- **Maria** is `staff_10` (a hire look: a fourth hire could wear the same
  look).

## 7. Shared code and role code

| What | File | Owner |
| --- | --- | --- |
| The room, staff placement and routes, the cover teller, bounds | `scripts/world/teller_room.gd`, `teller_room.tscn` | shared |
| Tiles, room layout | `scripts/world/room_builder.gd`, `assets/tilesets/` | shared (world) |
| Camera | `scripts/world/room_camera.gd` | shared (world) |
| Staff and customer walking | `scripts/npc/staff_npc.gd`, `customer_npc.gd` | shared |
| Player movement | `scripts/player/player_movement.gd` | shared |
| Cutscene player, format, view | `scripts/core/cutscene_*.gd` | shared (core) |
| DayFlow, slot start, staff pacer | `scripts/core/` | shared (core) |
| Character and icon art | `tools/art/generate_characters.py`, `assets/sprites/` | shared (both roles use it) |
| Looks list, cutscene characters list | `scripts/data/staff_looks.gd`, `CutsceneScene.KNOWN_CHARACTERS` | shared |
| Teller scenes, preview, picker, Teller nodes | `scenes/cutscenes/teller/`, `scripts/roles/teller/` | Teller (Liam) |

Not shared: a new exterior stage scene placed under a Teller folder, and
Teller code that `hold()`s and `release()`s the slot.

---

## Possible approaches

### A. Extend the shared cutscene player with world steps (the rule-following route)

- **What it adds:**
  - A "world" mode to Cutscenes that doesn't pause the game. Instead it
    locks the player and blocks E and the pause menu while it plays.
  - New steps, for example `actor` (put a character with a look at a
    point), `walk` (to a point or a list of points, waiting or not),
    `face`, `camera` (to a point or an actor), `prop` (a named node's
    state, such as the blind), and `wait_for` (until the walkers arrive).
    `say` would use the same text box.
  - Actors are `StaffNPC`s, so walking and animation already work.
- **The Teller part:** an exterior stage scene (approach 1b: off in the
  room's world, with its own camera) under a Teller folder, plus the JSON
  scenes.
- **Rough size:** large. About 3-5 commits on a `shared/` branch (the
  player's new steps, the scene check, a player lock, tests), then 2-3
  Teller commits (the stage, the art, the scenes).
- **Risk:** medium. It changes the shared player that James also uses, so
  his visual-novel scenes must keep working (they still would: a new mode,
  not a change to the old one). It also needs a reliable player lock: no
  movement, no E, no pause menu, no F-keys.
- **Shared files touched:** `scripts/core/cutscene_runner.gd`,
  `cutscene_scene.gd`, maybe `cutscene_view.gd`, `scenes/cutscenes/README.md`,
  `scripts/player/player_movement.gd` (a lock), maybe `pause_menu.gd` and
  `interactable.gd` (respect the lock), `tests/cutscene_*`, CLAUDE.md. The
  art generator if the police look or exterior is generated.

### B. Paused, with actors that run during the pause

- **What it is:** Cutscenes keeps pausing the game, which already locks
  the player, E, the pause menu and the whole world. Only the cutscene's own
  actors and the stage camera are set to run while paused, and they move by
  setting their position directly (no physics), with their walk animation
  playing.
- The new steps are the same as in A, but there's no need for a player lock,
  and the bank behind stays frozen exactly as it is now.
- **Rough size:** medium. About 2-4 shared commits, then 2-3 Teller
  commits.
- **Risk:** medium-low for the game, since nothing else changes while the
  scene plays. It needs a small spike to confirm walking and animation look
  right in a paused game. `StaffNPC`'s walking uses physics, so the actors
  either need a non-physics walk mode in `StaffNPC` (shared) or a small
  actor class of their own.
- **Shared files touched:** the same `scripts/core/cutscene_*` files,
  README, tests and CLAUDE.md, and maybe `staff_npc.gd`. **Not**
  `player_movement.gd`, `pause_menu.gd` or `interactable.gd`.

### C. Two halves: the in-world exterior now, the staff walk-in later

- Do A or B for the exterior only: Maria checks, the blind goes up,
  everyone walks in, fade.
- Leave "staff walk from the door to their desks after the fade" for a
  separate shared change to `teller_room.gd`'s staff placement. It affects
  every role's day start, and the role preselect work is already changing
  the start of the day.
- **Rough size:** A or B's size, plus about 1-2 shared commits later for the
  walk-in (`teller_room.gd`, a public function to send each desk's
  `StaffNPC` from the entrance to its desk, with tests that the desks are
  staffed before 9 AM).
- **Risk:** low per step. The walk-in has to finish before customers can be
  served, which the 9 AM start already allows. It must also handle a
  loaded mid-day save and "Start Day N+1" (staff are already at their
  desks), and the Loan Desk 1 and cover-teller cases.

**My recommendation:** B for the exterior, done as C. B keeps the
"everything stops while a scene plays" behaviour that the game already relies
on, so no new lock is needed. The walk-in is a separate change to the shared
room that James should agree to, since it changes every role's morning.

## Open questions

1. **Where is the outside?** An extended room (the street visible in normal
   play, and the 768 x 768 camera test changes), or a separate exterior
   stage only seen during the scene?
2. **Approach:** A (a world mode that doesn't pause the game, with a player
   lock), B (paused, with actors that run during the pause), or another
   way? Either way it's a `shared/` change to Cutscenes: shall I prepare
   the heads-up for James, and who does the shared branch?
3. **The player in the scene:** a stand-in actor in the player's look
   (simplest), or the real player node walked by script (needs a scripted
   mode in `player_movement.gd`)?
4. **The staff walk-in after the fade:** every role's morning, or only on
   Teller days? On every "Start Day N+1", or only after the security scene?
   This links to the role preselect work.
5. **Art:** draw the exterior tiles, door, window and blind as hand-made PNGs
   (like `outdoor_tiles.png`), or in the generator (like the icons)? Who
   draws them? Placeholder art first?
6. **The police look:** add it to the generator now (a shared art change),
   or keep Officer Daniel unseen for now?
7. **The visual-novel scenes and the F5 preview from commit 1:** keep them
   as a fallback until the in-world version works, or replace them?
8. **Branching** (needed for the "Go in" pick) is still missing from the
   shared player. Add it in the same shared change as the world steps?

---

## Proof result (step 1, 2026-12-15)

**Approach B works.** F6 (debug builds) plays a placeholder stage over the
paused room: Maria (`staff_10`) walks up to a door and back, the player's
stand-in walks right and then left, with fades in and out. Liam watched it in
a real window: animations, facing, the walking speed (80) and the fades look
right. Teller files only, no shared file edited:

- `scripts/roles/teller/proof/stage_actor.gd` (`StageActor`): walks by
  changing its position (no physics, which is off while the game is paused),
  stops exactly on each point, picks `walk_`/`idle_` + `down`/`up`/`side`
  (left mirrored) like `StaffNPC`, and gets the room's shadow and outline
  (`CharacterFx.attach()`).
- `scripts/roles/teller/proof/proof_stage.gd` (`ProofStage`): a CanvasLayer
  (layer 3) with a SubViewport drawn at 2x with nearest-pixel filtering (each
  SubViewport draws its own 2D world, so the room's camera, bounds and tint
  are untouched), a camera, ground far bigger than any window (a resized or
  full-screen window shows more ground, never the room) and a black fade.
- `scripts/roles/teller/proof/walk_proof.gd` (`WalkProof`): F6, the sequence,
  one clock (`advance(delta)`, `manual` for tests), the pause, the slot hold
  (`&"walk_proof"`) and one finish function for every ending. The "Skip this
  scene?" box is borrowed from the shared `CutsceneView` (marked TEMPORARY).
- Settings in `TellerConfig`: `SCENE_WALK_SPEED` 80, `SCENE_FADE_IN_SECONDS`
  1.0, `SCENE_FADE_OUT_SECONDS` 1.0.
- Tests: `tests/teller_walk_proof_test.gd` (15).

**Notes for step 2 (the real outdoor scene):**
- The proof's walking paths are test paths only. In the real layout the group
  stands near the parking lot on the left, and Maria walks along the pavement
  to the door, never across the street.
- Move the stage player into the shared Cutscenes player (actors, walking,
  the stage camera, props such as the blind): `scripts/core/cutscene_runner.gd`,
  `cutscene_scene.gd`, maybe `cutscene_view.gd`, `scenes/cutscenes/README.md`,
  `tests/cutscene_*`, CLAUDE.md. James must agree first.
- The `proof/` folder: `stage_actor.gd` is rewritten into the shared player;
  `proof_stage.gd` becomes the real stage (layout and art), its fade replaced
  by the shared fade; `walk_proof.gd`, its test, the F6 hook in
  `teller_desk_controller.gd` and the borrowed skip box are deleted once F5
  plays the real scene. F6 is free again then.
- `CharacterFx.attach()` adds the breathing motion too: it stays frozen while
  paused and bumps a shared counter that spreads breathing phases (harmless).
  Step 2 may want scene actors without it, or a mode that runs while paused.
- An actor reaches at most one point per step; fine at normal frame rates.

---

## Step 2 result: the real outdoor scene (2026-12-16)

The stage player is now part of the shared `Cutscenes` player, and the proof
is gone (`scripts/roles/teller/proof/`, `tests/teller_walk_proof_test.gd`, the
F6 hook; F6 is free again).

- **Shared** (`scripts/core/`): `CutsceneStage` (a stage scene: named points,
  props, a camera), `CutsceneProp` (a prop whose children are its states, such
  as the blind's Down and Up), `CutsceneActor` (walks without physics, stops
  exactly on each point, faces its way, breathes, with the room's shadow and
  outline but not its motion driver). New stage steps in `CutsceneScene` and
  `CutsceneRunner`: `walk`, `go_in`, `come_out`, `wait_for`, `prop`; a scene's
  `stage`, `actors` and `walk_speed`; `play(path, {"cast": ...})` swaps an
  actor's look, or leaves them out with `""`. `CutsceneView` draws the stage
  at 2x under the fade and the boxes, lined up with the 648 px design height.
  The skip box is the player's own.
- **Teller**: the outdoor stage `scenes/cutscenes/teller/stages/bank_front.tscn`
  (placeholder art from coloured rectangles: the bank front with its door and
  the front-window blind, the parking lot on the left, the pavement, grass and
  the street). `security_entry_normal.json` (the full entry) and
  `security_entry_normal_short.json` (Maria already at the door). F5 plays
  normal, then short, then round again. The staff in the lot are today's desk
  staff (`SecurityEntryScenes.cast()`, the desks in order: 5 before promotion).
  The cover teller isn't cast: they come in only when the player works Loan
  Desk 1, so on a Teller day they aren't in the room.
- Scene timing (walking speed, fades, waits) lives in the scene files; game
  rules stay in `TellerConfig`.

## Notes for step 3 (the staff walk-in)

- **Maria has no desk in the room.** She isn't one of the scheduled staff
  (`StaffRosterData`, `ScheduleManager`), so after she goes in the door there
  is nobody in the room who is her. Options:
  - **A. Make her a real head-teller character in the room.** A `StaffNPC`
    placed by Teller code (like the Regional Manager, who isn't on the roster
    either) and standing somewhere fixed (behind the teller windows, or the
    vault). Touches: a new Teller script under `scripts/roles/teller/` to place
    her, `teller_desk_controller.gd` to create it, and the room's placement
    code if she needs a spot of her own (`teller_room.gd` or
    `room_builder.gd`, shared: ask first). If she should be on the schedule or
    in Staff Review, also `StaffRosterData` and `ScheduleManager` (shared, and
    it changes saves and the Branch Manager's screens: not recommended).
  - **B. Don't show her inside for now.** She goes in the door in the scene and
    simply isn't in the room. Touches nothing.
- **`staff_10` is a hire look** (`StaffLooks.HIRE_LOOKS`), so a staff member
  hired by a Branch Manager could look exactly like Maria. A look of her own
  (`head_teller`, like `regional_manager`) would fix it: `tools/art/
  generate_characters.py` (the new look and its art under
  `assets/sprites/`), `StaffLooks` (a constant, not in `HIRE_LOOKS`) and
  `CutsceneScene.KNOWN_CHARACTERS` (shared), then the scene files' `look`.
- **The cast rule is for Teller days.** If another role ever uses the walk-in,
  its cast needs a rule of its own (for example, on a Loan Officer day the
  cover teller is in the room and the player works Loan Desk 1).
- **The picker isn't built yet.** `SECURITY_ENTRY_SPEC.md` still mentions
  `SecurityEntryPicker` and its `TellerConfig` values; they were never made
  (the work moved to the in-world scene first).

## Step 3 result: the staff walk-in (2026-12-16)

- **Speeds:** staff (everyone built on `StaffNPC`: desk staff, the cover
  teller, vault witnesses, the armored-truck crew, the Regional Manager, loan
  applicants) walk at 80 px/s instead of 110 (`StaffNPC.SPEED`), and customers
  at 80 instead of 120 (`CustomerNPC.speed`). The player stays at 200. No test
  changed for either.
- **The walk-in** (`scripts/world/staff_walk_in.gd`, `StaffWalkIn`, shared):
  the room fades in from black (1 s), the player stands just inside the
  entrance and can move and clock in at once, and the staff of the given desks
  set off from the doormat one every 0.6 s and walk up the entrance corridor,
  along the aisle behind the desks and down to their desks. Staff away from
  their desk are left alone. Walkers freeze behind the teller screen and the
  slot card (they pause the game); if anyone is still out when the next slot
  starts (Continue or Go home early), the room goes black at once, they're put
  at their desks and it fades back in (0.5 s).
- **The Teller sequence** (`scripts/roles/teller/security_entry_day.gd`,
  `SecurityEntryDay`): the scene with today's desk staff in the lot, then the
  walk-in for the same desks. A skip (Esc) still leads into the walk-in. F6
  (debug builds) plays it, normal then short then round again.
- **Shared room additions** (`teller_room.gd`, no behaviour change):
  `PLAYER_START`, `ENTRANCE_DOORMAT`, `ENTRANCE_CORRIDOR_X`, `staff_at()`,
  `desk_spot()`, `route_from_entrance()`, `place_player_at_entrance()`.
- Maria isn't shown inside (option B); she gets a place with the vault part of
  Step 1.

## Notes for step 4 (playing it at the start of a Teller day)

- Call `SecurityEntryDay` at Opening on a Teller day, after the role preselect
  and before clock-in; its scene's effects must come from the picked scene, not
  from it finishing (the spec's section 9). The picker is still to be built.
- At the start of a day the room places staff at their desks (`_place_staff()`)
  before anything else; the walk-in then moves them to the doormat in the same
  frame, under the black, so nobody is seen at a desk first. Step 4 should
  start the scene before the room is first drawn, or the room shows for a
  frame before the scene covers it.
- Another role switching the walk-in on calls `StaffWalkIn.start(room, its
  desks)` with its own list (on a Loan Officer day the player works Loan Desk 1
  and the cover teller is in the room, so the Teller's list doesn't fit).
- Tunables are constants on `StaffWalkIn` (`FADE_IN_SECONDS`,
  `STAGGER_SECONDS`, `SLOT_FADE_SECONDS`); the room's points are
  `TellerRoom.PLAYER_START` and `ENTRANCE_DOORMAT`.
