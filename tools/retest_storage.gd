extends SceneTree

# 用引擎解析后的真实目录检查隔离是否生效。失败时不得启动测试。
static func is_isolated() -> bool:
	var home := OS.get_environment("LZQJ_TEST_HOME").replace("\\", "/").simplify_path()
	var actual := ProjectSettings.globalize_path("user://").replace("\\", "/").simplify_path()
	return home.is_absolute_path() and home.get_file().begins_with("lzqj-test-") \
			and actual.begins_with(home + "/")


func _initialize() -> void:
	if not is_isolated():
		push_error("未能隔离测试存档，已停止复测。")
		quit(1)
		return
	var marker := FileAccess.open("user://.isolation", FileAccess.WRITE)
	if marker == null:
		push_error("测试存档目录不可写。")
		quit(1)
		return
	marker.close()
	var proof := OS.get_environment("LZQJ_TEST_HOME").path_join(".isolation")
	if DirAccess.rename_absolute(ProjectSettings.globalize_path("user://.isolation"), proof) != OK:
		push_error("无法确认临时目录的写入范围。")
		quit(1)
		return
	quit(0)
