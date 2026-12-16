extends "res://tests/support/teller/teller_suite.gd"

## The staff walk-in (StaffWalkIn, shared): the room fades in from black,
## the player stands just inside the entrance, and the staff of the given
## desks set off from the doormat one by one and walk to their desks. Staff
## away from their desks are left alone. When the next slot starts with
## someone still out, they're put at their desks behind a full black and the
## room fades back in.

## Every desk with staff placed at it, in order.
func staffed_slots() -> Array[String]:
	var slots: Array[String] = []
	for slot: Dictionary in ScheduleManager.get_desk_slots():
		if room.staff_at(str(slot["name"])) != null:
			slots.append(str(slot["name"]))
	return slots

## A walk-in stepped by hand (every staffed desk unless `slots` is given).
func start_walk_in(slots: Array[String] = [], fade_seconds: float = StaffWalkIn.FADE_IN_SECONDS) -> StaffWalkIn:
	var walk_in := StaffWalkIn.start(room, slots if not slots.is_empty() else staffed_slots(), fade_seconds)
	walk_in.manual = true
	return walk_in

func animation_of(npc: StaffNPC) -> StringName:
	return (npc.get_node("AnimatedSprite2D") as AnimatedSprite2D).animation

func test_the_room_starts_black_and_the_player_is_just_inside_the_entrance() -> void:
	room.player.global_position = Vector2(560, 500)
	var walk_in := start_walk_in()
	assert_vector(room.player.global_position).is_equal(TellerRoom.PLAYER_START)
	assert_float(walk_in.fade_alpha()).is_equal(1.0)
	var ui := room.get_node("UI")
	assert_object(ui.get_child(0)).is_same(walk_in.fade)
	assert_int(walk_in.fade.mouse_filter).is_equal(Control.MOUSE_FILTER_IGNORE)
	assert_bool(get_tree().paused).is_false()

func test_the_room_fades_in_over_one_second() -> void:
	var walk_in := start_walk_in()
	walk_in.advance(0.5)
	assert_float(walk_in.fade_alpha()).is_equal_approx(0.5, 0.001)
	walk_in.advance(0.5)
	assert_float(walk_in.fade_alpha()).is_equal(0.0)

func test_staff_set_off_from_the_doormat_one_by_one() -> void:
	var slots := staffed_slots()
	assert_int(slots.size()).is_equal(5)
	var walk_in := start_walk_in(slots)
	var first := room.staff_at(slots[0])
	assert_bool(first.visible).is_true()
	assert_int(first.state).is_equal(StaffNPC.State.WALKING)
	for i in range(1, slots.size()):
		var npc := room.staff_at(slots[i])
		assert_bool(npc.visible).is_false()
		assert_vector(npc.global_position).is_equal(TellerRoom.ENTRANCE_DOORMAT)
		assert_int(npc.state).is_equal(StaffNPC.State.WALKING)
	assert_array(walk_in.waiting).has_size(slots.size() - 1)
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS - 0.01)
	assert_array(walk_in.waiting).has_size(slots.size() - 1)
	walk_in.advance(0.02)
	assert_array(walk_in.waiting).has_size(slots.size() - 2)
	assert_bool(room.staff_at(slots[1]).visible).is_true()
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS * slots.size())
	assert_array(walk_in.waiting).is_empty()
	assert_array(walk_in.walking).has_size(slots.size())

func test_every_route_ends_at_its_desk_and_stays_clear_of_the_walls() -> void:
	var space := room.get_world_2d().direct_space_state
	for slot_name in staffed_slots():
		var points: Array[Vector2] = [TellerRoom.ENTRANCE_DOORMAT]
		points.append_array(room.route_from_entrance(slot_name))
		assert_vector(points[-1]).is_equal(room.desk_spot(slot_name))
		for i in points.size() - 1:
			var query := PhysicsRayQueryParameters2D.create(points[i], points[i + 1], 1)
			var hit := space.intersect_ray(query)
			assert_bool(hit.is_empty()).override_failure_message("%s: the route from %s to %s hits a wall" % [slot_name, points[i], points[i + 1]]).is_true()
	var walk_in := start_walk_in()
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS * 10)
	for slot_name in staffed_slots():
		room.staff_at(slot_name).finish_route()
		assert_vector(room.staff_at(slot_name).global_position).is_equal(room.desk_spot(slot_name))
		assert_int(room.staff_at(slot_name).state).is_equal(StaffNPC.State.AT_DESK)

func test_a_staff_member_really_walks_to_their_desk_and_faces_the_customers() -> void:
	var slot_name := ScheduleManager.SLOT_LOAN_DESK_3
	var npc := room.staff_at(slot_name)
	var walk_in := start_walk_in([slot_name])
	walk_in.advance(1.0)
	for i in 900:
		if npc.state == StaffNPC.State.AT_DESK:
			break
		await get_tree().physics_frame
	assert_int(npc.state).is_equal(StaffNPC.State.AT_DESK)
	assert_vector(npc.global_position).is_equal(room.desk_spot(slot_name))
	await get_tree().physics_frame # they turn to face down on the next step
	assert_str(animation_of(npc)).is_equal("idle_down")
	walk_in.advance(0.0)
	assert_bool(is_instance_valid(walk_in) and not walk_in.is_queued_for_deletion()).is_false()

func test_the_walk_in_ends_once_everyone_is_seated_and_the_fade_is_done() -> void:
	var finished := []
	var walk_in := start_walk_in()
	walk_in.finished.connect(func() -> void: finished.append(true))
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS * 10)
	for slot_name in staffed_slots():
		room.staff_at(slot_name).finish_route()
	assert_array(finished).is_empty() # the fade is over, but they were still walking
	walk_in.advance(0.0)
	assert_array(finished).has_size(1)
	await get_tree().process_frame
	assert_bool(is_instance_valid(walk_in)).is_false()
	assert_object(room.get_node("UI").get_node_or_null(StaffWalkIn.FADE_NODE)).is_null()

func test_staff_away_from_their_desk_are_left_alone() -> void:
	var slot_name := ScheduleManager.SLOT_LOAN_DESK_1
	var npc := room.staff_at(slot_name)
	var away := Vector2(488, 176)
	npc.place_at(away, StaffNPC.State.ON_BREAK)
	var walk_in := start_walk_in()
	assert_bool(walk_in.desk_of.has(npc)).is_false()
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS * 10)
	assert_vector(npc.global_position).is_equal(away)
	assert_int(npc.state).is_equal(StaffNPC.State.ON_BREAK)
	assert_bool(npc.visible).is_true()

func test_the_player_can_clock_in_while_staff_walk() -> void:
	var walk_in := start_walk_in()
	clock_in()
	assert_bool(PlayerShift.is_on_shift()).is_true()
	assert_bool(walk_in.is_walking()).is_true()

func test_walkers_freeze_behind_the_teller_screen_and_the_slot_card() -> void:
	var walk_in := start_walk_in()
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS)
	clock_in()
	await get_tree().process_frame
	assert_bool(slot_card().visible).is_true()
	assert_bool(get_tree().paused).is_true()
	var where := {}
	for npc: StaffNPC in walk_in.walking:
		where[npc] = npc.global_position
	for i in 10:
		await get_tree().physics_frame
	for npc: StaffNPC in walk_in.walking:
		assert_vector(npc.global_position).is_equal(where[npc])

func test_continue_puts_staff_still_out_at_their_desks_behind_a_full_black() -> void:
	var slots := staffed_slots()
	var walk_in := start_walk_in(slots)
	walk_in.advance(1.0) # the room has faded in; two have set off
	assert_float(walk_in.fade_alpha()).is_equal(0.0)
	assert_bool(walk_in.waiting.is_empty()).is_false()
	clock_in()
	await get_tree().process_frame
	assert_bool(slot_card().visible).is_true()
	slot_card().continue_button.pressed.emit()
	# The same frame: black, everyone at their desk and visible.
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.slots()[1].id)
	assert_float(walk_in.fade_alpha()).is_equal(1.0)
	assert_array(walk_in.waiting).is_empty()
	assert_array(walk_in.walking).is_empty()
	for slot_name in slots:
		var npc := room.staff_at(slot_name)
		assert_bool(npc.visible).is_true()
		assert_vector(npc.global_position).is_equal(room.desk_spot(slot_name))
	await get_tree().physics_frame
	await get_tree().physics_frame
	for slot_name in slots:
		assert_int(room.staff_at(slot_name).state).is_equal(StaffNPC.State.AT_DESK)
		assert_str(animation_of(room.staff_at(slot_name))).is_equal("idle_down")
	# Then the room fades back in over SLOT_FADE_SECONDS.
	walk_in.advance(StaffWalkIn.SLOT_FADE_SECONDS / 2.0)
	assert_float(walk_in.fade_alpha()).is_equal_approx(0.5, 0.001)
	walk_in.advance(StaffWalkIn.SLOT_FADE_SECONDS / 2.0)
	assert_float(walk_in.fade_alpha()).is_equal(0.0)
	await get_tree().process_frame
	assert_bool(is_instance_valid(walk_in)).is_false()

func test_go_home_early_also_seats_them_behind_a_full_black() -> void:
	var slots := staffed_slots()
	var walk_in := start_walk_in(slots)
	walk_in.advance(1.0)
	clock_in()
	await get_tree().process_frame
	assert_bool(slot_card().go_home_button.visible).is_true()
	slot_card().go_home_button.pressed.emit()
	slot_card().confirm_button.pressed.emit()
	assert_str(DayFlow.current_slot().id).is_equal(DaySchedule.CLOSING)
	assert_float(walk_in.fade_alpha()).is_equal(1.0)
	for slot_name in slots:
		assert_vector(room.staff_at(slot_name).global_position).is_equal(room.desk_spot(slot_name))
		assert_bool(room.staff_at(slot_name).visible).is_true()

func test_no_black_on_continue_once_everyone_is_seated() -> void:
	var walk_in := start_walk_in()
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS * 10)
	for slot_name in staffed_slots():
		room.staff_at(slot_name).finish_route()
	walk_in.advance(0.0)
	await get_tree().process_frame
	assert_bool(is_instance_valid(walk_in)).is_false()
	clock_in()
	await get_tree().process_frame
	slot_card().continue_button.pressed.emit()
	assert_object(room.get_node("UI").get_node_or_null(StaffWalkIn.FADE_NODE)).is_null()

func test_no_black_on_continue_when_only_the_fade_is_left() -> void:
	# A long fade, so everyone is seated while it's still part-way.
	var walk_in := start_walk_in([], 10.0)
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS * 5)
	for slot_name in staffed_slots():
		room.staff_at(slot_name).finish_route()
	var alpha := walk_in.fade_alpha()
	assert_float(alpha).is_equal_approx(0.7, 0.001)
	clock_in()
	await get_tree().process_frame
	slot_card().continue_button.pressed.emit()
	assert_float(walk_in.fade_alpha()).is_equal_approx(alpha, 0.001)

func test_freeing_the_room_mid_walk_leaves_nothing_behind() -> void:
	var walk_in := start_walk_in()
	var handler := Callable(walk_in, "_on_slot_started")
	assert_bool(DayFlow.slot_started.is_connected(handler)).is_true()
	walk_in.advance(StaffWalkIn.STAGGER_SECONDS)
	var fade := walk_in.fade
	room.free()
	room = null
	await get_tree().process_frame
	assert_bool(is_instance_valid(walk_in)).is_false()
	assert_bool(is_instance_valid(fade)).is_false()
	assert_bool(DayFlow.slot_started.is_connected(handler)).is_false()

func test_freeing_the_walk_in_early_shows_anyone_still_hidden() -> void:
	var slots := staffed_slots()
	var walk_in := start_walk_in(slots)
	var hidden := room.staff_at(slots[-1])
	assert_bool(hidden.visible).is_false()
	walk_in.free()
	assert_bool(hidden.visible).is_true()
	await get_tree().process_frame
	assert_object(room.get_node("UI").get_node_or_null(StaffWalkIn.FADE_NODE)).is_null()
