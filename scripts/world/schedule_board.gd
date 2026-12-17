extends Interactable
class_name ScheduleBoard

## The staff schedule board: the whiteboard in the conference room, where the
## player changes the role they work from the next morning (Role Selection).
## Like the other interactables it only says the player pressed the key;
## teller_room.gd opens ScheduleBoardScreen off `interacted`. Usable by
## everyone, on shift or not: the change only takes effect at the next Opening.
