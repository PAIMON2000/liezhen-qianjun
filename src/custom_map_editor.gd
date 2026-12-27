extends RefCounted

# In-game touch-friendly custom map editor. Draws inside the map picker overlay and
# handles button keys via war_room.handle without modifying input/render pipelines.

const Features = preload("res://src/field_features.gd")
const CustomMaps = preload("res://src/custom_maps.gd")
const AT = preload("res://src/ui_a_theme.gd")
const Model = preload("res://src/campaign_model.gd")

const CANVAS_AREA := Rect2(60, 48, 320, 266)
const WORLD_ORIGIN := Vector2(600, 310)
const VIEW_SCALE := 0.285
const HOUSE_NAMES := ["哨塔小院", "双拼民居", "主楼庭院", "长廊货栈", "街坊厅堂", "大宅院落"]
const HOUSE_SIZES := [Vector2(94, 80), Vector2(129, 92), Vector2(193, 146), Vector2(116, 84), Vector2(129, 83), Vector2(159, 111)]
const WOOD_PRESETS := [Vector2(110, 78), Vector2(150, 102), Vector2(188, 124)]
const WOOD_PRESET_NAMES := ["小", "中", "大"]
const STYLE_TINTS := [
	Color("6e8d52"), Color("6d8b50"), Color("7e8b57"), Color("557d47"), Color("7b9a74"),
	Color("9db3b8"), Color("c9b176"), Color("a59d6b"), Color("8da476"), Color("5c8a68"),
]

var active := false
var entry: Dictionary = {}
var tool := "place_wood"
var house_kind := 0
var wood_preset := 1
var sym_enabled := true
var sel_type := "" # "wood" or "wall" or ""
var sel_id := -1
var next_uid := 1
var wood_uids: Array = []
var wall_uids: Array = []
var pair_map: Dictionary = {} # uid -> paired uid
var undo_stack: Array = []
var status_msg := ""
var dirty := false
var rename_open := false
var _ren_target := "editor" # "editor" or "picker"
var _ren_slot := -1
var _line_edit: LineEdit = null
var _g_ref: WeakRef = null
var _canvas := CANVAS_AREA

func _g():
	return _g_ref.get_ref() if _g_ref != null else null

func open_editor(g, base_entry: Dictionary, open_rename_first := false) -> void:
	_g_ref = weakref(g)
	entry = base_entry.duplicate(true)
	_rebuild_uids_from_entry()
	undo_stack.clear()
	tool = "place_wood"
	sel_type = ""
	sel_id = -1
	dirty = false
	status_msg = "点左侧画布放置组件；切到「选中/移动」后可点选与再点目标位置移动"
	active = true
	if open_rename_first:
		open_rename(g, "editor", -1)

func close_editor(g) -> void:
	active = false
	_close_line_edit()
	if g != null and g.has_method("queue_redraw"):
		g.queue_redraw()

func _rebuild_uids_from_entry() -> void:
	wood_uids.clear()
	wall_uids.clear()
	pair_map.clear()
	next_uid = 1
	for i in entry.get("woods", []).size():
		wood_uids.append(next_uid)
		next_uid += 1
	for i in entry.get("walls", []).size():
		wall_uids.append(next_uid)
		next_uid += 1

func _snapshot() -> Dictionary:
	return {
		"woods": entry["woods"].duplicate(true), "walls": entry["walls"].duplicate(true),
		"houses": entry["houses"].duplicate(true), "lots": entry["lots"].duplicate(true),
		"style": int(entry["style"]), "name": String(entry["name"]),
		"wu": wood_uids.duplicate(), "ru": wall_uids.duplicate(), "pairs": pair_map.duplicate(),
		"next_uid": next_uid,
	}

func _push_undo() -> void:
	undo_stack.append(_snapshot())
	if undo_stack.size() > 40:
		undo_stack.pop_front()

func _apply_snapshot(s: Dictionary) -> void:
	entry["woods"] = s["woods"].duplicate(true)
	entry["walls"] = s["walls"].duplicate(true)
	entry["houses"] = s["houses"].duplicate(true)
	entry["lots"] = s["lots"].duplicate(true)
	entry["style"] = s["style"]
	entry["name"] = s["name"]
	wood_uids = s["wu"].duplicate()
	wall_uids = s["ru"].duplicate()
	pair_map = s["pairs"].duplicate()
	next_uid = int(s["next_uid"])

func _pool() -> Array:
	return Features.REGION_LOT_POOL[posmod(int(entry["style"]) - 2, Features.REGION_LOT_POOL.size())]

func _w2s(p: Vector2) -> Vector2:
	return _canvas.get_center() + (p - WORLD_ORIGIN) * VIEW_SCALE

func _s2w(p: Vector2) -> Vector2:
	return WORLD_ORIGIN + (p - _canvas.get_center()) / VIEW_SCALE

func _pair_add_wood(c: Vector2, sz: Vector2) -> void:
	_push_undo()
	var id1 := next_uid
	next_uid += 1
	entry["woods"].append([int(roundf(c.x)), int(roundf(c.y)), int(sz.x), int(sz.y)])
	wood_uids.append(id1)
	sel_type = "wood"
	sel_id = id1
	if sym_enabled:
		var rng := RandomNumberGenerator.new()
		rng.seed = int(Time.get_ticks_usec() % 2000000000) + id1 * 31
		var pc := Vector2(1200.0 - c.x + rng.randf_range(-12.0, 12.0), clampf(c.y + rng.randf_range(-26.0, 26.0), 10.0, 610.0))
		var ps := Vector2(clampf(sz.x * rng.randf_range(0.84, 1.12), 60.0, 300.0), clampf(sz.y * rng.randf_range(0.84, 1.12), 48.0, 220.0))
		ps = Vector2(roundf(ps.x), roundf(ps.y))
		var id2 := next_uid
		next_uid += 1
		entry["woods"].append([int(roundf(pc.x)), int(roundf(pc.y)), int(ps.x), int(ps.y)])
		wood_uids.append(id2)
		pair_map[id1] = id2
		pair_map[id2] = id1
	dirty = true
	status_msg = "已放入一片树林" + ("（含对称异形伙伴）" if sym_enabled else "")

func _wall_arrays() -> Array:
	var out: Array = []
	for r in entry["walls"]:
		out.append(r)
	return out

func _add_wall(c: Vector2, kind: int) -> void:
	_push_undo()
	var sz: Vector2 = HOUSE_SIZES[clampi(kind, 0, 5)]
	var r := Features._fit_comp_wall(c.x - sz.x * 0.5, c.y - sz.y * 0.5, sz.x, sz.y, _wall_arrays())
	var pool := _pool()
	var id1 := next_uid
	next_uid += 1
	entry["walls"].append(r)
	entry["houses"].append(clampi(kind, 0, 5))
	entry["lots"].append(int(pool[(id1 + kind) % pool.size()]))
	wall_uids.append(id1)
	sel_type = "wall"
	sel_id = id1
	if sym_enabled:
		var pk := posmod(kind + 1 + (id1 % 2), 6)
		if pk == kind:
			pk = (pk + 1) % 6
		var psz: Vector2 = HOUSE_SIZES[pk]
		var pcx := 1200.0 - (float(r[0]) + float(r[2]) * 0.5)
		var pcy := float(r[1]) + float(r[3]) * 0.5 + 24.0
		var pr := Features._fit_comp_wall(pcx - psz.x * 0.5, pcy - psz.y * 0.5, psz.x, psz.y, _wall_arrays())
		var id2 := next_uid
		next_uid += 1
		entry["walls"].append(pr)
		entry["houses"].append(pk)
		entry["lots"].append(int(pool[(id2 + pk) % pool.size()]))
		wall_uids.append(id2)
		pair_map[id1] = id2
		pair_map[id2] = id1
	dirty = true
	status_msg = "已放入建筑：" + str(HOUSE_NAMES[clampi(kind, 0, 5)])

func _find_wood_by_uid(id: int) -> int:
	return wood_uids.find(id)

func _find_wall_by_uid(id: int) -> int:
	return wall_uids.find(id)

func _pick_world(p: Vector2) -> Dictionary:
	for i in range(entry["walls"].size() - 1, -1, -1):
		var w: Array = entry["walls"][i]
		if Rect2(float(w[0]), float(w[1]), float(w[2]), float(w[3])).grow(10.0).has_point(p):
			return {"type": "wall", "id": int(wall_uids[i])}
	for i in entry["woods"].size():
		var w: Array = entry["woods"][i]
		var d := Vector2((p.x - float(w[0])) / (float(w[2]) * 0.5), (p.y - float(w[1])) / (float(w[3]) * 0.5)).length_squared()
		if d <= 1.0:
			return {"type": "wood", "id": int(wood_uids[i])}
	return {}

func _remove_uid(id: int) -> void:
	var idx_w := _find_wood_by_uid(id)
	if idx_w >= 0:
		entry["woods"].remove_at(idx_w)
		wood_uids.remove_at(idx_w)
	var idx_r := _find_wall_by_uid(id)
	if idx_r >= 0:
		entry["walls"].remove_at(idx_r)
		entry["houses"].remove_at(idx_r)
		entry["lots"].remove_at(idx_r)
		wall_uids.remove_at(idx_r)
	pair_map.erase(id)
	if sel_id == id:
		sel_id = -1
		sel_type = ""

func _delete_selected_target(p: Vector2) -> void:
	var hit := _pick_world(p)
	if hit.is_empty() and sel_id != -1:
		hit = {"type": sel_type, "id": sel_id}
	if hit.is_empty():
		return
	_push_undo()
	var id := int(hit["id"])
	var partner := int(pair_map.get(id, 0))
	_remove_uid(id)
	if sym_enabled and partner != 0:
		_remove_uid(partner)
	dirty = true
	status_msg = "已移除组件"

var _move_armed := false

func _move_click(p: Vector2) -> void:
	if not _move_armed or sel_id == -1:
		var hit := _pick_world(p)
		if hit.is_empty():
			sel_id = -1
			sel_type = ""
			status_msg = "未点中组件，请点击树林或建筑选中"
			return
		sel_type = str(hit["type"])
		sel_id = int(hit["id"])
		_move_armed = true
		status_msg = "已选中组件，再点画布上的目标位置即可移过去（也可用放大缩小调尺寸）"
		return
	# Move selected to target p.
	_push_undo()
	var partner := int(pair_map.get(sel_id, 0))
	if sel_type == "wood":
		var i := _find_wood_by_uid(sel_id)
		if i >= 0:
			var old := Vector2(float(entry["woods"][i][0]), float(entry["woods"][i][1]))
			var delta := Vector2(roundf(p.x - old.x), roundf(p.y - old.y))
			entry["woods"][i][0] = int(roundf(old.x + delta.x))
			entry["woods"][i][1] = int(roundf(old.y + delta.y))
			_move_partner_wood(partner, delta)
	else:
		var i := _find_wall_by_uid(sel_id)
		if i >= 0:
			var w: Array = entry["walls"][i]
			var c := Vector2(float(w[0]) + float(w[2]) * 0.5, float(w[1]) + float(w[3]) * 0.5)
			var delta := Vector2(roundf(p.x - c.x), roundf(p.y - c.y))
			w[0] = int(w[0]) + int(delta.x)
			w[1] = int(w[1]) + int(delta.y)
			_move_partner_wall(partner, delta)
	_move_armed = false
	dirty = true
	status_msg = "已移动到新位置" + ("，对称伙伴同步移动" if (sym_enabled and partner != 0) else "")

func _move_partner_wood(pid: int, delta: Vector2) -> void:
	if not sym_enabled or pid == 0:
		return
	var i := _find_wood_by_uid(pid)
	if i >= 0:
		entry["woods"][i][0] = int(roundf(float(entry["woods"][i][0]) + delta.x))
		entry["woods"][i][1] = int(roundf(float(entry["woods"][i][1]) + delta.y))

func _move_partner_wall(pid: int, delta: Vector2) -> void:
	if not sym_enabled or pid == 0:
		return
	var i := _find_wall_by_uid(pid)
	if i >= 0:
		entry["walls"][i][0] = int(entry["walls"][i][0]) + int(roundf(delta.x))
		entry["walls"][i][1] = int(entry["walls"][i][1]) + int(roundf(delta.y))

func _resize_selected(factor: float) -> void:
	if sel_id == -1:
		status_msg = "先用「选中/移动」点选一个树林或建筑"
		return
	_push_undo()
	if sel_type == "wood":
		var i := _find_wood_by_uid(sel_id)
		if i >= 0:
			entry["woods"][i][2] = int(clampf(roundf(float(entry["woods"][i][2]) * factor), 36.0, 360.0))
			entry["woods"][i][3] = int(clampf(roundf(float(entry["woods"][i][3]) * factor), 28.0, 260.0))
	else:
		var i := _find_wall_by_uid(sel_id)
		if i >= 0:
			var kind := int(entry["houses"][i])
			var next_k := clampi(kind + (1 if factor > 1.0 else -1), 0, 5)
			var sz: Vector2 = HOUSE_SIZES[next_k]
			var w: Array = entry["walls"][i]
			var c := Vector2(float(w[0]) + float(w[2]) * 0.5, float(w[1]) + float(w[3]) * 0.5)
			w[0] = int(roundf(c.x - sz.x * 0.5))
			w[1] = int(roundf(c.y - sz.y * 0.5))
			w[2] = int(sz.x)
			w[3] = int(sz.y)
			entry["houses"][i] = next_k
	dirty = true
	status_msg = "已调整选中组件尺寸"

func _restyle_selected() -> void:
	_push_undo()
	if sel_type == "wall":
		var i := _find_wall_by_uid(sel_id)
		if i >= 0:
			# Cycle lot art variant while keeping collision size; or cycle kind for fort style.
			if int(entry["style"]) == 1:
				entry["houses"][i] = (int(entry["houses"][i]) + 1) % 6
			else:
				var pool := _pool()
				var cur_lot := int(entry["lots"][i])
				var at := pool.find(cur_lot)
				entry["lots"][i] = int(pool[(at + 1) % pool.size()]) if at >= 0 else int(pool[0])
			dirty = true
			status_msg = "已更换选中建筑造型贴图"
			return
	if sel_type == "wood":
		# Shift wood slightly narrower/taller for shape variety.
		var i := _find_wood_by_uid(sel_id)
		if i >= 0:
			entry["woods"][i][2] = int(clampf(float(entry["woods"][i][2]) * 0.88, 36.0, 360.0))
			entry["woods"][i][3] = int(clampf(float(entry["woods"][i][3]) * 1.14, 28.0, 260.0))
			dirty = true
			status_msg = "已改变选中树林形状"
			return
	status_msg = "请先点选一个建筑再换造型"

func save_to_library() -> bool:
	entry["name"] = CustomMaps.clean_map_name(entry["name"])
	var clean_entry := CustomMaps.normalize_entry(entry)
	if clean_entry.is_empty():
		status_msg = "保存失败：地图数据格式异常"
		return false
	entry = clean_entry
	_rebuild_uids_from_entry()
	if CustomMaps.commit_entry(entry):
		Features.register_custom_entry(entry)
		dirty = false
		status_msg = "已保存到「自定义」页！点「返回」即可选用"
		return true
	status_msg = "保存失败：无法写入本地存储"
	return false

# Rename dialog helpers (shared with picker custom tab).
func open_rename(g, target: String, slot: int) -> void:
	_g_ref = weakref(g)
	_ren_target = target
	_ren_slot = slot
	rename_open = true
	if _line_edit == null or not is_instance_valid(_line_edit):
		_line_edit = LineEdit.new()
		_line_edit.top_level = true
		_line_edit.max_length = CustomMaps.MAX_NAME_LEN
		_line_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
		var f: Font = g.font
		_line_edit.add_theme_font_override("font", f)
		_line_edit.add_theme_font_size_override("font_size", 18)
		_line_edit.add_theme_color_override("font_color", Color("f5e6c8"))
		_line_edit.add_theme_color_override("font_placeholder_color", Color("8fa0ad"))
		_line_edit.add_theme_color_override("caret_color", Color("f4cf7a"))
		_line_edit.add_theme_color_override("selection_color", Color(213 / 255.0, 172 / 255.0, 103 / 255.0, 0.35))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color("0f1b26")
		sb.border_color = Color("b8934f")
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 8
		sb.content_margin_right = 8
		_line_edit.add_theme_stylebox_override("normal", sb)
		_line_edit.add_theme_stylebox_override("focus", sb)
		_line_edit.text_submitted.connect(func(_t): commit_rename())
		g.add_child(_line_edit)
	if target == "editor":
		_line_edit.text = String(entry.get("name", "我的地图"))
	else:
		var e := CustomMaps.get_entry(slot)
		_line_edit.text = String(e.get("name", "我的地图")) if not e.is_empty() else "我的地图"
	_layout_line_edit(g)
	_line_edit.visible = true
	_line_edit.call_deferred("grab_focus")

func _layout_line_edit(g) -> void:
	if _line_edit == null or not is_instance_valid(_line_edit):
		return
	var rect := _rename_input_rect(g)
	# top_level Control inside a scaled Node2D uses global canvas coordinates.
	_line_edit.position = g.to_global(rect.position)
	_line_edit.size = rect.size * g.scale
	_line_edit.scale = Vector2.ONE

func _rename_input_rect(g) -> Rect2:
	var cx: float = float(g.w) * 0.5
	return Rect2(cx - 130, g.h * 0.5 - 40, 260, 34)

func commit_rename() -> void:
	if not rename_open or _line_edit == null:
		return
	var g = _g()
	var clean := CustomMaps.clean_map_name(_line_edit.text)
	if _ren_target == "editor":
		entry["name"] = clean
		dirty = true
		status_msg = "名称已改为「" + clean + "」（记得点保存写入地图库）"
	elif _ren_target == "picker" and _ren_slot >= 0:
		var e := CustomMaps.get_entry(_ren_slot)
		if not e.is_empty():
			e["name"] = clean
			if CustomMaps.commit_entry(e):
				Features.register_custom_entry(e)
				if g != null:
					g.room.map_index = _ren_slot
	close_rename(g)

func close_rename(g = null) -> void:
	if g == null:
		g = _g()
	rename_open = false
	_close_line_edit()
	if g != null and g.has_method("queue_redraw"):
		g.queue_redraw()

func _close_line_edit() -> void:
	if _line_edit != null and is_instance_valid(_line_edit):
		_line_edit.visible = false
		_line_edit.queue_free()
	_line_edit = null

func handle_key(key: String, room, _pixels) -> bool:
	var g = _g()
	if rename_open:
		if key == "cme_ren_ok":
			commit_rename()
			return true
		if key == "cme_ren_cancel":
			close_rename(g)
			return true
		if key.begins_with("cme_"):
			return true
		return false
	if key.begins_with("cme_canvas"):
		if active and g != null:
			var lp: Vector2 = g.drag_point if (g.get("drag_point") is Vector2) else Vector2.ZERO
			_canvas_tap(_s2w(lp))
			g.queue_redraw()
		return true
	if not active or not key.begins_with("cme_"):
		return false
	match key:
		"cme_back":
			close_editor(g)
			if g != null:
				room.picker = "map"
				room.map_tab = 2
		"cme_tool_wood": tool = "place_wood"; status_msg = "在左侧画布上点击要放树林的位置"
		"cme_tool_wall": tool = "place_wall"; status_msg = "在左侧画布上点击要放建筑的位置（自动避开布阵区）"
		"cme_tool_move": tool = "move"; _move_armed = false; status_msg = "先点一个组件选中它，再点目标位置移动"
		"cme_tool_del": tool = "delete"; status_msg = "点击画布上的组件将其移除"
		"cme_kind_prev": house_kind = posmod(house_kind - 1, 6); tool = "place_wall"
		"cme_kind_next": house_kind = (house_kind + 1) % 6; tool = "place_wall"
		"cme_size": wood_preset = (wood_preset + 1) % 3; tool = "place_wood"
		"cme_sym": sym_enabled = not sym_enabled
		"cme_big": _resize_selected(1.14)
		"cme_small": _resize_selected(0.88)
		"cme_restyle": _restyle_selected()
		"cme_style":
			_push_undo()
			entry["style"] = posmod(int(entry["style"]), 9) + 1
			dirty = true
			status_msg = "地貌风格已切换为「" + str(Features.MAP_NAMES[int(entry["style"])]) + "」"
		"cme_autogen":
			_push_undo()
			var fresh := Features.default_comp_layout(int(entry["style"]), int(Time.get_ticks_msec() % 99991) + 3)
			var keep_name := String(entry["name"])
			var keep_slot := int(entry["slot"])
			entry = CustomMaps.normalize_entry({
				"slot": keep_slot, "name": keep_name, "style": int(entry["style"]),
				"woods": fresh["woods"], "walls": fresh["walls"], "houses": fresh["houses"], "lots": fresh["lots"],
			})
			_rebuild_uids_from_entry()
			sel_id = -1
			sel_type = ""
			dirty = true
			status_msg = "已换一版自动对称草稿（可撤销）"
		"cme_undo":
			if not undo_stack.is_empty():
				_apply_snapshot(undo_stack.pop_back())
				sel_id = -1
				sel_type = ""
				dirty = true
				status_msg = "已撤销上一步操作"
			else:
				status_msg = "没有可撤销的操作"
		"cme_rename":
			if g != null:
				open_rename(g, "editor", -1)
		"cme_clear":
			_push_undo()
			entry["woods"] = []
			entry["walls"] = []
			entry["houses"] = []
			entry["lots"] = []
			_rebuild_uids_from_entry()
			sel_id = -1
			sel_type = ""
			dirty = true
			status_msg = "画布已清空，可以重新点放组件"
		"cme_save":
			save_to_library()
	if g != null:
		g.queue_redraw()
	return true

func _canvas_tap(world_p: Vector2) -> void:
	match tool:
		"place_wood":
			_pair_add_wood(world_p, WOOD_PRESETS[wood_preset])
		"place_wall":
			_add_wall(world_p, house_kind)
		"move":
			_move_click(world_p)
		"delete":
			var hit := _pick_world(world_p)
			if not hit.is_empty():
				_delete_selected_target(world_p)

func _button(g, key: String, rect: Rect2, label: String, lit := false, primary := false) -> void:
	if lit and not primary:
		g.buttons[key] = rect
		AT.button(g, rect, true, false, g.pressed_key == key and not g.moved)
		AT.tc(g, rect.get_center().x, rect.get_center().y + 4, label, 11, AT.IVORY)
	else:
		AT.labeled_button(g, key, rect, label, primary, true, 11)

func draw(g, room) -> void:
	var ox: float = (g.w - 640.0) * 0.5
	_canvas = Rect2(CANVAS_AREA.position + Vector2(ox, 0), CANVAS_AREA.size)
	AT.camp(g, 0.70)
	_button(g, "cme_back", Rect2(60 + ox, 7, 66, 27), "返回")
	AT.tl(g, 136 + ox, 25, "自建地图 · " + String(entry.get("name", "我的地图")), 14, Color("f2d8a0"), 400.0)

	# Canvas background (approximates terrain tint).
	var style := int(entry["style"])
	g.draw_rect(_canvas, STYLE_TINTS[clampi(style, 0, STYLE_TINTS.size() - 1)], true)
	# Board and zones reference.
	_draw_world_rect(g, Rect2(0, 0, 1200, 620), Color("f3d58daa"), false)
	var model = Model.new(1)
	for side in 2:
		var z: Rect2 = model._zone_at(Vector2.ZERO, side)
		_draw_world_rect(g, z, Color(0.4, 0.75, 1.0, 0.42) if side == 0 else Color(1.0, 0.45, 0.4, 0.42), false)
	# Subtle grid.
	var gx := 0.0
	while gx <= 1200.0:
		var a := _w2s(Vector2(gx, 0))
		var b := _w2s(Vector2(gx, 620))
		g.draw_line(a, b, Color(1, 1, 1, 0.07), 1.0)
		gx += 120.0

	# Outer standard scenery (auto-surround, read-only backdrop, not part of saved core data).
	var outer := Features._outer_scenery(style)
	for r: Rect2 in outer["woods"]:
		var oc := _w2s(r.get_center())
		var orad := r.size * 0.5 * VIEW_SCALE
		var op := PackedVector2Array()
		for k in 20:
			op.append(oc + Vector2.from_angle(TAU * k / 20.0) * orad)
		g.draw_colored_polygon(op, Color(0.14, 0.28, 0.16, 0.38))
	for r: Rect2 in outer["walls"]:
		g.draw_rect(Rect2(_w2s(r.position), r.size * VIEW_SCALE), Color(0.36, 0.28, 0.2, 0.45), true)

	# Woods ellipses.
	for i in entry["woods"].size():
		var w: Array = entry["woods"][i]
		var c := _w2s(Vector2(float(w[0]), float(w[1])))
		var rad := Vector2(float(w[2]), float(w[3])) * 0.5 * VIEW_SCALE
		var poly := PackedVector2Array()
		for k in 24:
			poly.append(c + Vector2.from_angle(TAU * k / 24.0) * rad)
		var is_sel: bool = sel_type == "wood" and _find_wood_by_uid(int(sel_id)) == i
		g.draw_colored_polygon(poly, Color("2d5e35", 0.92))
		var loop := poly.duplicate()
		loop.append(poly[0])
		g.draw_polyline(loop, Color("ffe08a") if is_sel else Color("8ec97e"), 2.0 if is_sel else 1.2, true)

	# Walls.
	for i in entry["walls"].size():
		var w: Array = entry["walls"][i]
		var sr := Rect2(_w2s(Vector2(float(w[0]), float(w[1]))), Vector2(float(w[2]), float(w[3])) * VIEW_SCALE)
		var is_sel: bool = sel_type == "wall" and _find_wall_by_uid(int(sel_id)) == i
		g.draw_rect(sr, Color("b6784f"), true)
		g.draw_rect(sr, Color("ffe08a") if is_sel else Color("4a2b1b"), false, 2.0 if is_sel else 1.0)
		AT.tc(g, sr.get_center().x, sr.get_center().y + 3, str(i + 1), 8, Color("fff3d4"))

	g.draw_rect(_canvas, Color("b8914f"), false, 1.2)
	g.buttons["cme_canvas"] = _canvas

	# Right controls (kept below y=62 to clear the 150x56 host corner).
	var x0 := 390.0 + ox
	var bw := 91.0
	var bx2 := 487.0 + ox
	_button(g, "cme_tool_wood", Rect2(x0, 62, bw, 26), "放森林", tool == "place_wood")
	_button(g, "cme_tool_wall", Rect2(bx2, 62, bw, 26), "放建筑", tool == "place_wall")
	_button(g, "cme_tool_move", Rect2(x0, 92, bw, 26), "选中/移动", tool == "move")
	_button(g, "cme_tool_del", Rect2(bx2, 92, bw, 26), "移除组件", tool == "delete")
	_button(g, "cme_kind_prev", Rect2(x0, 122, bw, 26), "规格 ‹", false)
	_button(g, "cme_kind_next", Rect2(bx2, 122, bw, 26), "规格 ›", false)
	_button(g, "cme_size", Rect2(x0, 152, bw, 26), "林团:" + str(WOOD_PRESET_NAMES[wood_preset]))
	_button(g, "cme_sym", Rect2(bx2, 152, bw, 26), "对称:" + ("开" if sym_enabled else "关"), sym_enabled)
	_button(g, "cme_big", Rect2(x0, 182, bw, 26), "放大选中", false)
	_button(g, "cme_small", Rect2(bx2, 182, bw, 26), "缩小选中", false)
	_button(g, "cme_restyle", Rect2(x0, 212, bw, 26), "换造型")
	_button(g, "cme_style", Rect2(bx2, 212, bw, 26), "换地貌")
	_button(g, "cme_autogen", Rect2(x0, 242, bw, 26), "随机草稿")
	_button(g, "cme_undo", Rect2(bx2, 242, bw, 26), "撤销", false)
	_button(g, "cme_rename", Rect2(x0, 272, bw, 26), "重命名")
	_button(g, "cme_clear", Rect2(bx2, 272, bw, 26), "清空画布")
	_button(g, "cme_save", Rect2(x0, 304, 188, 30), "保存到我的地图", false, true)

	# Status labels inside left bottom below canvas and inside header strip.
	AT.tl(g, 60 + ox, 332, "外围浅色底景自动保留 · 地貌:" + str(Features.MAP_NAMES[style]), 10, Color("f0deb8"), 320)
	AT.tl(g, 60 + ox, 346, status_msg.left(44), 9, Color("b9cdbd"), 320)

func _draw_world_rect(g, wr: Rect2, col: Color, fill: bool) -> void:
	g.draw_rect(Rect2(_w2s(wr.position), wr.size * VIEW_SCALE), col, fill)

func draw_rename(g, _room) -> void:
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(5 / 255.0, 12 / 255.0, 20 / 255.0, 0.96))
	var box := Rect2(g.w * 0.5 - 170, g.h * 0.5 - 78, 340, 156)
	AT.chamfer(g, box, 8.0, Color("0f1b26"), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	AT.tc(g, box.get_center().x, box.position.y + 28, "给地图起个名字", 16, Color("f2d8a0"))
	AT.tc(g, box.get_center().x, box.position.y + 48, "1～14 个字；用于房间列表展示时需符合社区规范", 9, Color("b6a587"))
	_layout_line_edit(g)
	if _line_edit != null and is_instance_valid(_line_edit):
		_line_edit.visible = true
	var by := box.end.y - 40
	_button(g, "cme_ren_ok", Rect2(box.position.x + 22, by, 132, 30), "确定", true)
	_button(g, "cme_ren_cancel", Rect2(box.end.x - 154, by, 132, 30), "取消")
