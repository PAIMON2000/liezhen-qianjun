extends SceneTree

# Use the staged game's faction IDs, crest order and opening bonuses in the H5 room.
const Pixels = preload("res://src/pixel_units.gd")
const WarRoom = preload("res://src/war_room.gd")
const Book = preload("res://src/policy_book.gd")

# Generate notices from the exact engine used by this build.
func write_notices(output: String) -> bool:
	var file := FileAccess.open(output.path_join("GODOT-COPYRIGHT.txt"), FileAccess.WRITE)
	if file == null:
		return false
	file.store_line(Engine.get_license_text())
	var components := Engine.get_copyright_info()
	if components.is_empty():
		return false
	for component in components:
		file.store_line("\n" + component.name)
		for part in component.parts:
			file.store_line("Files: " + ", ".join(part.files))
			file.store_line("Copyright: " + "\n".join(part.copyright))
			file.store_line("License: " + part.license)
	var licenses := Engine.get_license_info()
	var names := licenses.keys()
	names.sort()
	for title in names:
		file.store_line("\n" + title + "\n" + licenses[title])
	file.flush()
	var ok := file.get_error() == OK and not names.is_empty()
	file.close()
	return ok

func _initialize() -> void:
	var output := OS.get_cmdline_user_args()[0]
	var config = JSON.parse_string(FileAccess.get_file_as_string("res://data/campaign.json"))
	if not write_notices(output):
		push_error("Could not write the engine notices.")
		quit(1)
		return
	var factions := []
	for index in Pixels.NAMES.size():
		var title: String = Pixels.NAMES[index]
		var crest := WarRoom.CIVILIZATIONS.find(title)
		var id: String = config.factions[index].id
		if crest < 0 or Book.passive_desc(id).is_empty():
			push_error("Missing room data for " + title)
			quit(1)
			return
		factions.append({"name": title, "crest": crest, "bonus": Book.passive_desc(id)})
	var file := FileAccess.open(output.path_join("factions.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(factions))
	file.close()
	# H5 lobby uses the shared woven-banner atlas (CIVILIZATIONS crest order,
	# home rows 0..3, away rows 4..7).
	quit(0 if WarRoom.banner_atlas().save_webp(output.path_join("crests.webp"), false) == OK else 1)
