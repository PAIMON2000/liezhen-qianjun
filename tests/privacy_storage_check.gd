extends SceneTree

func fail(message: String) -> void:
	push_error(message)
	quit(1)

func _initialize():
	var script = load("res://src/campaign.gd")
	if script == null or not script.can_instantiate():
		fail("campaign.gd failed to compile")
		return
	var g: Node = script.new()
	g._init_memory_placeholders()
	var career = g.get("career")
	var honors = g.get("honors")
	var daily = g.get("daily")
	var archive = g.get("archive")
	var tutorial = g.get("tutorial")
	if career == null or honors == null or daily == null or archive == null or tutorial == null:
		fail("memory placeholder models were not initialized")
		g.free()
		return
	var paths = [
		str(career._path), str(honors._path),
		str(daily._store._path), str(archive._store._path),
		str(tutorial._record._path),
	]
	for p in paths:
		if p != "":
			fail("pre-consent model must use empty storage path, got " + p)
			g.free()
			return
	career.record_match(0, 0, 0, 424242, "")
	if career.total_events() == 0:
		fail("in-memory placeholder career should still hold session data")
		g.free()
		return
	g._init_persistent_state()
	if not bool(g.get("_persistent_ready")) or str(g.get("career")._path) != "user://lzqj_career_v1":
		fail("persistent career path mismatch")
		g.free()
		return
	g.free()
	print("Privacy storage placeholders OK")
	quit(0)
