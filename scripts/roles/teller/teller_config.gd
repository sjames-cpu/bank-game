extends RefCounted
class_name TellerConfig

## The Teller role's own numbers (ROLE_BOUNDARIES.md: each role's numbers
## live in its own config). Shared slot-system values are in DaySchedule.

## Customers the player's line brings in one work slot (decisions 2 and 17;
## TellerSlotAdapter).
const CUSTOMERS_PER_SLOT: int = 2

## In-world cutscenes (Teller Step 1a; the walking proof, WalkProof, for
## now). The walking speed of a scene's characters, in world pixels per
## second (the room's staff walk at 110, the player at 200: a little slower,
## like Stardew's), and how long the fades to and from black take.
const SCENE_WALK_SPEED: float = 80.0
const SCENE_FADE_IN_SECONDS: float = 1.0
const SCENE_FADE_OUT_SECONDS: float = 1.0
