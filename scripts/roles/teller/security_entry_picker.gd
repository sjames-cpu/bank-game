class_name SecurityEntryPicker

## Which security-entry scene a Teller day plays (Role Selection session 3):
## the full normal scene on the first days of the career, the short one from
## TellerConfig.SECURITY_SHORT_FROM_DAY. A pure function of the career day
## (GameClock.day, the career's Nth business day): no roll, nothing saved.
## The unusual scenes (session 4) slot in here, with their own roll.

## The scene for career day `day`.
static func scene_for_day(day: int) -> StringName:
	if day < TellerConfig.SECURITY_SHORT_FROM_DAY:
		return SecurityEntryScenes.NORMAL
	return SecurityEntryScenes.NORMAL_SHORT
