extends RefCounted
class_name TellerConfig

## The Teller role's own numbers (ROLE_BOUNDARIES.md: each role's numbers
## live in its own config). Shared slot-system values are in DaySchedule.

## Customers the player's line brings in one work slot (decisions 2 and 17;
## TellerSlotAdapter).
const CUSTOMERS_PER_SLOT: int = 2

## Cutscene timing (walking speed, fades, waits) lives in the scene files
## (scenes/cutscenes/teller/); game rules (chances, limits, penalties) stay
## here.

## The security entry into the day (SecurityEntryPicker): career days before
## this one play the full scene, this day and later the short one.
const SECURITY_SHORT_FROM_DAY: int = 4
