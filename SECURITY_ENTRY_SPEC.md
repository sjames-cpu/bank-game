# Teller Step 1a — Security-Entry Cutscene: Design Spec

*Status: agreed by Liam (Dec 15, 2026). James informed of shared changes. Owner: Liam (Teller). Step 1 (proof test) passed and was approved on Dec 15.*

## 1. Goal
The first thing on a Teller day. It teaches the real opening rule: **one person goes in and checks the building while the others wait away from the door. When it's safe she gives an all-clear signal (the blind goes up). If anything looks wrong, or the signal doesn't come, everyone stays outside and calls for help.**

## 2. Style
- **In-world, Stardew-style:** characters stand and walk on a map. This replaces the visual-novel version (still portraits + text box) from commit 1.
- Dialogue uses the existing bottom text box with the speaker's name. **Maria's existing lines stay** (adjusted to the new layout where needed).
- Walking is a little slower than normal: 80 px/s (approved after the proof; staff walk at 110).
- Fades: **1 s to black, 1 s back in** (approved after the proof).

## 3. The outdoor area (cutscene-only for now)
- A **separate outdoor stage** with its own camera, not an extension of the room. The room's camera limits and `camera_zoom_test` stay as they are.
- **Layout (top-down, confirmed):**
  - The **bank front** is near the **top** of the screen, with its **door** (and a window with a blind) facing **down**.
  - The **pavement** runs just below the bank front; the **street** runs along the **bottom**.
  - The **parking lot** is on the **left** of the bank, with a few parked cars.
- The camera **stays still** if the whole front fits on screen.
- **Placeholder art first.** Real art (CC0 such as Kenney, or new art drawn to match) gets decided after the timing feels right.
- Nothing is playable outside yet.

### Standing and walking points
- The group (the day's staff + the player stand-in) starts **in or beside the parking lot, on the left**.
- Maria walks **right along the pavement** to the door, then **up** into it.
- After the all-clear, everyone walks the same way: along the pavement and in through the door.
- **Nobody crosses the street.** (The proof test's bottom-to-top paths were test paths only.)

## 4. The normal scene
1. Fade in from black. **The day's real staff** and a **stand-in for the player** are already standing **near the parking lot**, away from the door.
2. Maria (head teller, `staff_10` look) explains: she'll go in first and raise the blind when it's safe; if the blind doesn't go up, call for help.
3. Maria walks to the door and goes inside.
4. A short wait, then the blind goes up.
5. Maria: "All clear. Come on in."
6. Everyone walks to the door and inside.
7. Fade to black, then fade into the bank interior (see section 6).

The player can't move during the outdoor part.

## 5. The short version (from day 4, `SECURITY_SHORT_FROM_DAY = 4`)
The same fades, but only Maria checking and calling the all-clear. It should be over in a few seconds.

## 6. Into the day (staff walk-in)
- After the fade, the **player stands just inside the door and can move straight away.**
- The staff **walk from the door to their desks** while the player is free.
- The player walks to the teller desk to clock in (clock-in no longer chooses the role; see the role preselect, which is separate).
- **Only on Teller days for now**, but built so other roles can switch it on later. On other roles' days, staff are at their desks as they are today.
- **Esc (skip):** skips the outdoor part but **still** plays the fade and the staff walk-in.

## 7. Technical approach (from the mapping report, confirmed by the proof)
- **Option B:** the game stays paused. Only the scene's own characters move, by changing their position directly (no physics). No new player lock is needed.
- The stage is a separate mini-window (its own world) drawn at 2x with sharp pixels, above the HUD and below the cutscene text box; its ground is much larger than any window.
- The real player stays in the room; a **stand-in** appears on the outdoor stage.
- Reuse from the cutscene player: text box, skip question, fade, slot hold.
- **No branching** in this change (the normal scene has no choice in it).
- **Keep:** the F5 preview (it will play the new version) and `SecurityEntryPicker` + its `TellerConfig` values. **Retire** the still-picture normal scene once the new one works.
- From the proof, for step 2: reuse `StageActor`'s walking/animation logic, the stage setup, the single-clock stepping (exact tests) and the single finish function. Move the stage player into the shared cutscene player as new steps (actors, walking, stage camera, props like the blind). Give scene characters breathing that keeps running while paused. Replace the borrowed (TEMPORARY) skip box. Delete `walk_proof.gd`, its test and the F6 hook once F5 plays the real scene.

## 8. Shared parts
- The change to the cutscene player (non-pausing movement for scene characters / outdoor stage).
- The staff walk-in and the player's start position at Opening (`teller_room.gd`).
- New outdoor art.
- Still to settle with James: the role preselect screen (done: mandatory at the first day of a session) and **switching back to an earlier role** (still open).

## 9. Order of work (one session each; "Step 0 — plan first"; playtest after each)
0. Talk to James. **Done.**
1. **Proof test:** one character walking with its animation on a stage while the game is paused. **Done, Dec 15** (approach B works).
2. **Outdoor scene:** stage + placeholder art, normal and short versions, fades, walking speed; F5 plays it.
3. **Staff walk-in:** fade into the room, player inside the door, staff walk to their desks (Teller days only); Esc jumps here. **Done, Dec 16** (F6 plays it; staff and customers now walk at 80).
3b. **Role selection: sessions 1-3 done** (the role is a saved setting; the select screen, the staff schedule board, role reminders, the first-day hook and desks refusing the wrong role; session 3 the entrance scene on every Teller day, step 4 below). Session 4 the two unusual scenes.
4. **Play it at the start of every Teller day, before clock-in. Done, Dec 19** (Role Selection session 3, branch `role-select/session-3`): `SlotDayController.day_started(role)` starts `SecurityEntryDay.start_for_day()` on Teller days only, once a day, after the role select or "Start Day N+1" with no room flash; `SecurityEntryPicker` (option A) plays the full scene on career days 1-3 and the short one from day 4 (`SECURITY_SHORT_FROM_DAY`), with no roll and nothing saved; Esc still leads into the fade and the walk-in; F5 and F6 stay as previews; `SecurityEntryDay.enabled` switches it (room tests turn it off).
   **Left for session 4:** the two unusual scenes (section 10) and what they need: the picker's one roll per day with the chances in `TellerConfig`, day 1 always normal and no unusual scenes on back-to-back days, the last scene saved in the Teller's own save section, minimal branching in the shared cutscene player for the "Go in / Stay back and call" choice, and the 9 AM effects. Those effects must come from the **picked scene**, applied when the day starts, not from the scene finishing, so skipping can't avoid them. The normal and short scenes have no effects, so nothing needed this in session 3.

## 10. Not in this spec (later)
- Unusual scenes: lights on (about 1 in 10) and the failed break-in (about 1 in 30), with the "Go in / Stay back and call" choice and the wrong-pick explanation; police look; branching. Designed after the normal scene works.
- The vault, time lock, getting the drawer, buying cash and station setup (later parts of Step 1).

## 11. Settings
Walking speed in the cutscene (80); fade-out seconds (1.0); fade-in seconds (1.0); the wait before the blind goes up; `SECURITY_SHORT_FROM_DAY` (4).
