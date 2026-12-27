extends RefCounted

# Device-local JSON for daily scores and replays. A blank path keeps tests in memory.
# Web uses the shell's storage adapter, with separate keys outside all account slots.
const MAX_BYTES = 512 * 1024
var ok := true
var _path: String
var _web

func _init(path: String) -> void:
	_path = path
	if OS.has_feature("web"):
		_web = JavaScriptBridge.get_interface("LzqjCareerStore")

func read_data() -> Dictionary:
	if _path.is_empty():
		return {}
	var raw: Variant
	if OS.has_feature("web"):
		raw = _web.load(_path.get_file()) if _web else null
	else:
		if not FileAccess.file_exists(_path):
			return {}
		var file := FileAccess.open(_path, FileAccess.READ)
		if not file or file.get_length() > MAX_BYTES or file.get_length() == 0:
			ok = false
			return {}
		raw = file.get_as_text()
	if not raw is String or raw.length() > MAX_BYTES:
		ok = false
		return {}
	if raw.is_empty():
		return {}
	var json := JSON.new()
	if json.parse(raw) != OK or not json.data is Dictionary:
		ok = false
		return {}
	return json.data

func write_data(data: Dictionary) -> bool:
	if _path.is_empty():
		return true
	# Preserve the same floating-point mouse/touch coordinates when reloaded.
	var raw := JSON.stringify(data, "", true, true)
	ok = false
	if raw.to_utf8_buffer().size() > MAX_BYTES:
		return false
	if OS.has_feature("web"):
		ok = _web != null and _web.save(_path.get_file(), raw) == true
	else:
		var tmp := FileAccess.open(_path + ".tmp", FileAccess.WRITE)
		if not tmp or not tmp.store_string(raw):
			return false
		tmp.close()
		ok = DirAccess.rename_absolute(_path + ".tmp", _path) == OK
	return ok

static func whole(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and value >= minimum and value <= maximum and value == int(value)
