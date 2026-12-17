extends GdUnitTestSuite

## SecurityEntryPicker: the full scene on career days 1 to 3, the short one
## from day 4 (TellerConfig.SECURITY_SHORT_FROM_DAY).

func test_the_short_scene_starts_on_day_four() -> void:
	assert_int(TellerConfig.SECURITY_SHORT_FROM_DAY).is_equal(4)

func test_days_one_to_three_play_the_full_scene() -> void:
	for day: int in [1, 2, 3]:
		assert_str(SecurityEntryPicker.scene_for_day(day)).is_equal(SecurityEntryScenes.NORMAL)

func test_day_four_and_later_play_the_short_scene() -> void:
	for day: int in [4, 5, 20, 400]:
		assert_str(SecurityEntryPicker.scene_for_day(day)).is_equal(SecurityEntryScenes.NORMAL_SHORT)

func test_it_follows_the_config_value() -> void:
	var from := TellerConfig.SECURITY_SHORT_FROM_DAY
	assert_str(SecurityEntryPicker.scene_for_day(from - 1)).is_equal(SecurityEntryScenes.NORMAL)
	assert_str(SecurityEntryPicker.scene_for_day(from)).is_equal(SecurityEntryScenes.NORMAL_SHORT)

func test_both_scenes_exist() -> void:
	for scene: StringName in [SecurityEntryPicker.scene_for_day(1), SecurityEntryPicker.scene_for_day(9)]:
		assert_bool(FileAccess.file_exists(SecurityEntryScenes.path_of(scene))).is_true()
