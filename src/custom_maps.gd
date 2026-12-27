extends RefCounted

# Player-authored maps. Stored outside res:// (which is read-only in Web builds).
# Desktop uses user://custom_maps.json; Web uses the LzqjCustomMaps JS bridge so
# versus.js can read the same library when creating online rooms.

const STORAGE_KEY = "lzqj.public.customMaps.v1"
const USER_FILE = "user://custom_maps.json"
const SLOT_MIN = 1000
const SLOT_MAX = 9999
const MAX_WOODS = 32
const MAX_WALLS = 32
const MAX_NAME_LEN = 14

static func _read_storage_text() -> String:
	if OS.has_feature("web"):
		var bridge = JavaScriptBridge.get_interface("LzqjCustomMaps")
		if bridge != null:
			var v = bridge.load()
			return str(v) if v != null else ""
		return ""
	if not FileAccess.file_exists(USER_FILE):
		return ""
	return FileAccess.get_file_as_string(USER_FILE)

static func _write_storage_text(text: String) -> bool:
	if OS.has_feature("web"):
		var bridge = JavaScriptBridge.get_interface("LzqjCustomMaps")
		if bridge != null:
			return bool(bridge.save(text))
		return false
	var f := FileAccess.open(USER_FILE, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true

static func load_library() -> Dictionary:
	var text := _read_storage_text()
	var parsed = JSON.parse_string(text) if text != "" else null
	if not (parsed is Dictionary):
		return {"version": 1, "next_slot": SLOT_MIN, "maps": []}
	var maps: Array = []
	if parsed.get("maps") is Array:
		for item in parsed["maps"]:
			var e := normalize_entry(item)
			if not e.is_empty():
				maps.append(e)
	maps.sort_custom(func(a, b): return int(a["slot"]) < int(b["slot"]))
	var next_slot := clampi(int(parsed.get("next_slot", SLOT_MIN)), SLOT_MIN, SLOT_MAX + 1)
	# Never reuse a slot lower than any previously allocated id in this library.
	for e in maps:
		next_slot = maxi(next_slot, int(e["slot"]) + 1)
	return {"version": 1, "next_slot": next_slot, "maps": maps}

static func save_library(lib: Dictionary) -> bool:
	return _write_storage_text(JSON.stringify(lib))

static func clean_map_name(raw: Variant) -> String:
	if not (raw is String):
		return "我的地图"
	var s := String(raw).strip_edges()
	# Strip control and directional-override characters.
	var out := ""
	for i in s.length():
		var code := s.unicode_at(i)
		if code < 32 or (code >= 0x202a and code <= 0x202e) or (code >= 0x2066 and code <= 0x2069):
			continue
		out += s[i]
	out = out.strip_edges()
	if out.length() > MAX_NAME_LEN:
		out = out.substr(0, MAX_NAME_LEN)
	return out if out != "" else "我的地图"

static func is_valid_slot(v) -> bool:
	return (v is int or v is float) and float(v) == floorf(float(v)) and int(v) >= SLOT_MIN and int(v) <= SLOT_MAX

static func _clean_rect_arr(v, wood: bool) -> Array:
	if not (v is Array) or v.size() != 4:
		return []
	var vals: Array = []
	for x in v:
		if not (x is int or x is float) or not is_finite(float(x)):
			return []
		vals.append(float(x))
	var w := roundf(vals[2])
	var h := roundf(vals[3])
	if w < 16.0 or h < 16.0 or w > 500.0 or h > 500.0:
		return []
	if absf(vals[0]) > 3000.0 or absf(vals[1]) > 3000.0:
		return []
	return [int(roundf(vals[0])), int(roundf(vals[1])), int(w), int(h)]

static func normalize_entry(raw) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	if not is_valid_slot(raw.get("slot")):
		return {}
	var style := clampi(int(raw.get("style", 1)), 1, 9)
	var woods: Array = []
	if raw.get("woods") is Array:
		for item in raw["woods"]:
			var w := _clean_rect_arr(item, true)
			if not w.is_empty() and woods.size() < MAX_WOODS:
				woods.append(w)
	var walls: Array = []
	var houses: Array = []
	var lots: Array = []
	var rh: Array = raw.get("houses", []) if raw.get("houses") is Array else []
	var rl: Array = raw.get("lots", []) if raw.get("lots") is Array else []
	if raw.get("walls") is Array:
		for i in raw["walls"].size():
			var r := _clean_rect_arr(raw["walls"][i], false)
			if r.is_empty() or walls.size() >= MAX_WALLS:
				continue
			# walls use top-left in JSON; convert both cleanly.
			walls.append(r)
			houses.append(clampi(int(rh[i]) if i < rh.size() else 0, 0, 5))
			lots.append(clampi(int(rl[i]) if i < rl.size() else 0, 0, 23))
	return {
		"slot": int(raw["slot"]),
		"name": clean_map_name(raw.get("name", "我的地图")),
		"style": style,
		"woods": woods,
		"walls": walls,
		"houses": houses,
		"lots": lots,
	}

static func list_maps() -> Array:
	return load_library()["maps"]

static func get_entry(slot: int) -> Dictionary:
	for e in list_maps():
		if int(e["slot"]) == slot:
			return e
	return {}

# Preview a new entry in memory without persisting it yet (no empty library clutter).
static func preview_from_template(template_entry: Dictionary, name: String, style_base: int = 0) -> Dictionary:
	var lib := load_library()
	var used := {}
	for e in lib["maps"]:
		used[int(e["slot"])] = true
	var slot := int(lib["next_slot"])
	while used.has(slot) and slot < SLOT_MAX:
		slot += 1
	slot = clampi(slot, SLOT_MIN, SLOT_MAX)
	var style := style_base if style_base >= 1 and style_base <= 9 else int(template_entry.get("style", 1))
	var e := {
		"slot": slot,
		"name": clean_map_name(name),
		"style": style,
		"woods": template_entry.get("woods", []).duplicate(true),
		"walls": template_entry.get("walls", []).duplicate(true),
		"houses": template_entry.get("houses", []).duplicate(true),
		"lots": template_entry.get("lots", []).duplicate(true),
	}
	return normalize_entry(e)

static func commit_entry(entry: Dictionary) -> bool:
	var e := normalize_entry(entry)
	if e.is_empty():
		return false
	var lib := load_library()
	var found := false
	for i in lib["maps"].size():
		if int(lib["maps"][i]["slot"]) == int(e["slot"]):
			lib["maps"][i] = e
			found = true
			break
	if not found:
		lib["maps"].append(e)
	lib["maps"].sort_custom(func(a, b): return int(a["slot"]) < int(b["slot"]))
	lib["next_slot"] = maxi(int(lib["next_slot"]), int(e["slot"]) + 1)
	return save_library(lib)

static func delete_map(slot: int) -> bool:
	var lib := load_library()
	lib["maps"] = lib["maps"].filter(func(e): return int(e["slot"]) != slot)
	# next_slot intentionally never decreases: old replays never point at a different map.
	return save_library(lib)

static func duplicate_entry(entry: Dictionary) -> Dictionary:
	if entry.is_empty():
		return {}
	var base_name := String(entry.get("name", "我的地图"))
	var suffix := "·副本"
	if base_name.length() + suffix.length() > MAX_NAME_LEN:
		base_name = base_name.substr(0, maxi(1, MAX_NAME_LEN - suffix.length()))
	return preview_from_template(entry, base_name + suffix, int(entry.get("style", 1)))

# Compact wire/snapshot format. Fixed key order guarantees identical JSON.stringify across peers.
static func entry_to_spec(entry: Dictionary) -> Dictionary:
	return {
		"n": clean_map_name(entry.get("name", "我的地图")),
		"b": clampi(int(entry.get("style", 1)), 1, 9),
		"w": entry.get("woods", []).duplicate(true),
		"r": entry.get("walls", []).duplicate(true),
		"k": entry.get("houses", []).duplicate(true),
		"l": entry.get("lots", []).duplicate(true),
	}

static func spec_to_entry(spec: Dictionary, slot: int = 0) -> Dictionary:
	if slot < SLOT_MIN or slot > SLOT_MAX:
		slot = SLOT_MIN
	return normalize_entry({
		"slot": slot,
		"name": spec.get("n", "自建地图"),
		"style": spec.get("b", 1),
		"woods": spec.get("w", []),
		"walls": spec.get("r", []),
		"houses": spec.get("k", []),
		"lots": spec.get("l", []),
	})

static func is_valid_spec(spec) -> bool:
	if not (spec is Dictionary):
		return false
	var keys_ok := true
	for required_key in ["n", "b", "w", "r"]:
		if not spec.has(required_key):
			keys_ok = false
	if not keys_ok or not (spec["n"] is String) or not (spec["w"] is Array) or not (spec["r"] is Array):
		return false
	if spec["w"].size() > MAX_WOODS or spec["r"].size() > MAX_WALLS:
		return false
	if spec.get("b") == null or not (spec["b"] is float or spec["b"] is int):
		return false
	if int(spec["b"]) < 1 or int(spec["b"]) > 9:
		return false
	for item in spec["w"]:
		if _clean_rect_arr(item, true).is_empty():
			return false
	for item in spec["r"]:
		if _clean_rect_arr(item, false).is_empty():
			return false
	return true
