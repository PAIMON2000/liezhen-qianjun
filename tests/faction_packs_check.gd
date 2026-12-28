extends SceneTree

const Packer = preload("res://tools/web/pack_factions.gd")
var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _initialize() -> void:
	var output = "user://pack-check"
	DirAccess.make_dir_recursive_absolute(output)
	check(Packer.write_packs(output, false), "write faction packs")
	for faction in [1, 15]:
		var path = output.path_join("faction-%02d.pck" % faction)
		check(FileAccess.file_exists(path), "pack exists %d" % faction)
		check(ProjectSettings.load_resource_pack(path), "load resource pack %d" % faction)
		var image = Image.load_from_file("res://src/motion/%02d_home.png" % faction)
		check(image != null and not image.is_empty(), "read packed atlas %d" % faction)
	print("Faction pack failures ", failures)
	quit(int(failures > 0))
