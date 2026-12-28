extends SceneTree

static func write_packs(output: String, remove_sources: bool) -> bool:
	for faction in range(1, 16):
		var path = output.path_join("faction-%02d.pck" % faction)
		var pack = PCKPacker.new()
		if pack.pck_start(path) != OK:
			return false
		for color in ["home", "away"]:
			var rel = "res://src/motion/%02d_%s.png" % [faction, color]
			pack.add_file(rel, rel)
		if pack.flush() != OK:
			return false
		if remove_sources:
			for color in ["home", "away"]:
				var rel = "res://src/motion/%02d_%s.png" % [faction, color]
				if FileAccess.file_exists(rel) and DirAccess.remove_absolute(ProjectSettings.globalize_path(rel)) != OK:
					return false
	return true

func _initialize() -> void:
	var output = OS.get_cmdline_user_args()[0]
	quit(0 if write_packs(output, true) else 1)
