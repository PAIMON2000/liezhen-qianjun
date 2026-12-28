extends SceneTree

const CustomMaps = preload("res://src/custom_maps.gd")
const Features = preload("res://src/field_features.gd")
const Versus = preload("res://src/versus.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://examples/custom_map.json"))
	var entry = CustomMaps.normalize_entry(raw)
	check(not entry.is_empty(), "example normalizes")
	var spec = CustomMaps.entry_to_spec(entry)
	check(CustomMaps.is_valid_spec(spec), "example room spec is valid")
	var terrain = Features.from_spec(spec, int(entry.slot))
	check(terrain.map_index == int(entry.slot), "example map slot")
	check(not terrain.WALLS.is_empty() and not terrain.WOODS.is_empty(), "example terrain objects")
	check(terrain.to_spec() == spec, "example spec round trip")
	var duel = Versus.new(0, [0, 1], 22, int(entry.slot), true, spec)
	check(not duel.battle.features.WALLS.is_empty() and not duel.battle.features.WOODS.is_empty(), "example creates versus terrain")
	print("Custom map example failures ", failures)
	quit(int(failures > 0))
