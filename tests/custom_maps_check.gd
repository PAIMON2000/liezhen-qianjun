extends SceneTree

const Features = preload("res://src/field_features.gd")
const CustomMaps = preload("res://src/custom_maps.gd")
const Model = preload("res://src/campaign_model.gd")
const Versus = preload("res://src/versus.gd")

var failures := 0

func check(ok: bool, label: String) -> void:
	if ok:
		print("PASS ", label)
	else:
		failures += 1
		push_error(label)

func _init():
	call_deferred("run")

func run() -> void:
	if not preload("res://tools/retest_storage.gd").is_isolated():
		push_error("请用 tools/retest.mjs 在隔离存档中运行此测试。")
		quit(1)
		return
	CustomMaps.save_library({"version": 1, "next_slot": 1000, "maps": []})
	Features._custom_cache.clear()
	check(CustomMaps.list_maps().is_empty(), "custom library starts empty")

	var tpl := Features.default_comp_layout(2, 0)
	tpl["style"] = 2
	var preview := CustomMaps.preview_from_template(tpl, "  山道奇袭图\n  ")
	check(preview["name"] == "山道奇袭图", "preview cleans map name whitespace/control")
	check(CustomMaps.list_maps().is_empty(), "preview does not write to storage before commit")
	check(CustomMaps.commit_entry(preview), "commit custom map succeeds")
	check(CustomMaps.list_maps().size() == 1, "library now has 1 custom map")

	# Rename longer than 14 chars is truncated.
	preview["name"] = "这是一张特别特别长的自定义测试地图名字超过十四个字限制"
	check(CustomMaps.commit_entry(preview), "update name commit")
	preview = CustomMaps.get_entry(int(preview["slot"]))
	check(String(preview["name"]).length() == 14, "map name truncated to 14 chars")
	preview["name"] = "山道奇袭图"
	CustomMaps.commit_entry(preview)

	# Deleting never reuses slot numbers.
	var first_slot := int(preview["slot"])
	check(CustomMaps.delete_map(first_slot), "delete first custom map")
	check(CustomMaps.list_maps().is_empty(), "library empty after delete")
	var second := CustomMaps.preview_from_template(tpl, "第二张自建图", 2)
	CustomMaps.commit_entry(second)
	check(int(second["slot"]) > first_slot, "next slot never reuses deleted slot number")

	# Local terrain from CustomMaps.
	Features.register_custom_entry(second)
	var t_local = Features.new(int(second["slot"]))
	check(t_local.map_index == int(second["slot"]), "features map_index is custom slot")
	check(t_local.WOODS.size() > int(second["woods"].size()) and t_local.WALLS.size() > int(second["walls"].size()), "custom terrain enriches outer scenery around core")
	check(Features.map_title(int(second["slot"])) == "第二张自建图", "map_title returns custom name")
	check(Features.is_custom_map(int(second["slot"])) and Features.is_fixed_arena(int(second["slot"])), "custom map uses fixed arena center")
	check(Features.is_fort(1001) == (Features.base_index(1001) == 1), "is_fort matches custom style")

	var model = Model.new(11)
	model.features = Features.new(int(second["slot"]))
	check(model.arena_offset == Vector2.ZERO, "custom arena offset is zero")

	# Simulate guest receiving spec over wire (JSON roundtrip) while guest's local library
	# has a DIFFERENT map at the exact same slot. from_spec must never pick guest's local map.
	var decoy := second.duplicate(true)
	decoy["name"] = "客方本地同号干扰图"
	decoy["woods"] = [[400, 300, 200, 120]]
	# Force spec_to_entry slot to equal guest local slot by overwriting library at same slot temporarily:
	CustomMaps.commit_entry(decoy)
	var host_spec: Dictionary = JSON.parse_string(JSON.stringify(t_local.to_spec()))
	var guest_f = Features.from_spec(host_spec, int(second["slot"]))
	check(guest_f.WOODS.size() == t_local.WOODS.size() and guest_f.WOODS == t_local.WOODS, "guest from_spec uses host geometry despite local same-slot decoy")
	check(guest_f.WALLS == t_local.WALLS, "guest walls match host snapshot")
	check(Features.map_title(int(second["slot"])) == t_local.custom_name, "map_title matches host map name on guest")

	# Restore local original entry in library.
	CustomMaps.commit_entry(second)
	Features.register_custom_entry(second)

	# Versus hash consistency & tamper sensitivity.
	var wire_spec = JSON.parse_string(JSON.stringify(second_spec_of(second)))
	var v_host = Versus.new(0, [0, 0], 777, int(second["slot"]), true, wire_spec)
	var v_guest = Versus.new(1, [0, 0], 777, int(second["slot"]), true, wire_spec)
	check(v_host.battle.features.WALLS == v_guest.battle.features.WALLS and v_host._previous == v_guest._previous, "Versus peers share identical hash with mapSpec")
	var tampered: Dictionary = wire_spec.duplicate(true)
	tampered["w"] = (tampered["w"] as Array).slice(1)
	if (tampered["w"] as Array).size() == 0:
		tampered["w"] = [[0, 0, 60, 60]]
	var v_bad = Versus.new(1, [0, 0], 777, int(second["slot"]), true, tampered)
	check(v_host._previous != v_bad._previous, "Versus hash rejects tampered mapSpec")
	var v_std_a = Versus.new(0, [0, 0], 777, 10, true)
	var v_std_b = Versus.new(1, [0, 0], 777, 10, true)
	check(v_std_a._previous == v_std_b._previous, "standard Versus without mapSpec still matches")

	# Archive / resume row map_spec validation and snapshot replay.
	var sample_row := {
		"map": int(second["slot"]), "seat": 0,
		"map_spec": wire_spec,
	}
	check(CustomMaps.is_valid_spec(sample_row["map_spec"]), "snapshot spec passes validity")
	check(Features.is_valid_map_index(int(sample_row["map"])), "custom slot is valid map_index")

	# Spec JSON size suitable for LAN 2048-byte message budget.
	var wire_text := JSON.stringify(wire_spec)
	check(wire_text.length() < 1200, "compact mapSpec fits comfortably inside 2048-byte relay messages (%d chars)" % wire_text.length())

	print("custom_maps_check failures: ", failures)
	quit(1 if failures > 0 else 0)

func second_spec_of(entry: Dictionary) -> Dictionary:
	return CustomMaps.entry_to_spec(entry)
