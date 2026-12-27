extends SceneTree

const Icons = preload("res://src/unit_icons.gd")
const Model = preload("res://src/campaign_model.gd")

func _init() -> void:
	var model := Model.new(1221)
	var errors := PackedStringArray()
	var signatures := {}
	for mark in Icons.MARKS:
		var mask := Icons._texture(mark).get_image()
		var shape := mask.get_data().hex_encode()
		if mask.get_size() != Vector2i(16, 16) or mask.get_used_rect().has_area() == false or signatures.has(shape):
			errors.append("Invalid or repeated mask: %s" % mark)
		signatures[shape] = mark
	var seen := {}
	for faction in model.cfg.factions:
		var used := {}
		for kind in faction.recruits:
			var unit := model.unit(kind)
			var key := Icons.key(unit)
			if not Icons.MARKS.has(key) or used.has(key):
				errors.append("Missing or repeated icon for %s / %s: %s" % [faction.id, unit.id, key])
			used[key] = true
			seen[kind] = true
	if seen.size() != model.cfg.units.size(): errors.append("Unmapped units")
	for message in errors: push_error(message)
	print("Unit icons: ", seen.size(), " units, ", signatures.size(), " masks, ", errors.size(), " errors")
	quit(int(not errors.is_empty()))
