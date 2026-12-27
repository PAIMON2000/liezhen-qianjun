extends Node2D

const Features = preload("res://src/field_features.gd")
const Model = preload("res://src/campaign_model.gd")

const W := 1440.0
const H := 900.0
const CANVAS_RECT := Rect2(12, 78, 1124, 744)
const PANEL_RECT := Rect2(1148, 78, 280, 744)
const HOUSE_NAMES := ["哨塔小院", "双拼民居", "主楼庭院", "长廊货栈", "街坊厅堂", "大宅院落"]
const HOUSE_SIZES := [Vector2(94, 80), Vector2(129, 92), Vector2(193, 146), Vector2(116, 84), Vector2(129, 83), Vector2(159, 111)]
const BASE_NAMES := ["林堡", "绯樱", "橡泉", "照川", "霜鸦", "日轮", "紫曜", "苍狼", "莲华"]

var font: Font
var table: Dictionary = {}
var base := 1
var woods: Array = []
var walls: Array = []
var undo_stack: Array = []
var next_id := 1
var dirty := false

var tool := "select" # select / wood / house / delete
var sym_enabled := true
var show_zones := true
var show_grid := true
var house_kind := 0
var variant_counter := 0

var view_center := Vector2(600, 310)
var view_zoom := 0.72

var buttons: Dictionary = {}
var hovered_button := ""
var selected_id := -1
var selected_type := "" # "wood" / "wall"
var dragging := false
var resizing := false
var panning := false
var drawing_wood := false
var drag_start_world := Vector2.ZERO
var drag_orig := Vector2.ZERO
var pair_orig := Vector2.ZERO
var draw_start_screen := Vector2.ZERO
var draw_cur_screen := Vector2.ZERO
var status_text := "就绪：编辑后点右上角「保存全部」写入 data/comp_maps.json"
var status_color := Color("b9d6c0")

func _ready() -> void:
	var win := get_window()
	win.title = "列阵千军 · 竞技地图编辑器"
	win.size = Vector2i(1440, 900)
	win.min_size = Vector2i(1120, 700)
	win.content_scale_size = Vector2i(1440, 900)
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["PingFang SC", "Noto Sans CJK SC", "SimHei"])
	font = sf
	_load_table()
	_load_base(base)
	set_process(true)
	queue_redraw()

func _process(_delta: float) -> void:
	queue_redraw()

func _load_table() -> void:
	table = Features.read_comp_table().duplicate(true)
	for b in range(1, 10):
		if not table.has(str(b)) or not (table[str(b)] is Dictionary):
			table[str(b)] = Features.default_comp_layout(b, 0)

func _load_base(b: int, keep_undo := false) -> void:
	base = clampi(b, 1, 9)
	var entry: Dictionary = table.get(str(base), Features.default_comp_layout(base, 0))
	woods.clear()
	walls.clear()
	next_id = 1
	for w in entry.get("woods", []):
		woods.append({"cx": float(w[0]), "cy": float(w[1]), "w": float(w[2]), "h": float(w[3]), "id": next_id, "pair": 0})
		next_id += 1
	var entry_houses: Array = entry.get("houses", [])
	var entry_lots: Array = entry.get("lots", [])
	for i in entry.get("walls", []).size():
		var item = entry["walls"][i]
		var pool: Array = Features.REGION_LOT_POOL[posmod(base - 2, Features.REGION_LOT_POOL.size())]
		walls.append({
			"x": float(item[0]), "y": float(item[1]), "w": float(item[2]), "h": float(item[3]),
			"kind": int(entry_houses[i]) if i < entry_houses.size() else 0,
			"lot": int(entry_lots[i]) if i < entry_lots.size() else int(pool[i % pool.size()]),
			"id": next_id, "pair": 0,
		})
		next_id += 1
	selected_id = -1
	selected_type = ""
	if not keep_undo:
		undo_stack.clear()

func _export_entry() -> Dictionary:
	var ws: Array = []
	for w in woods:
		ws.append([roundf(w["cx"]), roundf(w["cy"]), roundf(w["w"]), roundf(w["h"])])
	var rs: Array = []
	var kinds: Array = []
	var lots: Array = []
	for r in walls:
		rs.append([roundf(r["x"]), roundf(r["y"]), roundf(r["w"]), roundf(r["h"])])
		kinds.append(int(r["kind"]))
		lots.append(int(r["lot"]))
	return {"woods": ws, "walls": rs, "houses": kinds, "lots": lots}

func _snapshot() -> Dictionary:
	return _export_entry()

func _push_undo() -> void:
	undo_stack.append(_snapshot())
	if undo_stack.size() > 40:
		undo_stack.pop_front()

func _undo() -> void:
	if undo_stack.is_empty():
		_toast("没有可撤销的操作", Color("d8c48a"))
		return
	var snap: Dictionary = undo_stack.pop_back()
	table[str(base)] = snap
	_load_base(base, true)
	dirty = true
	_toast("已撤销上一步编辑", Color("b9d6c0"))

func _save_all() -> void:
	table[str(base)] = _export_entry()
	if Features.write_comp_table(table):
		dirty = false
		_toast("已保存全部竞技地图到 data/comp_maps.json，游戏内重进该图即生效", Color("9be3b0"))
	else:
		_toast("保存失败：无法写入 data/comp_maps.json", Color("ff9a8a"))

func _toast(msg: String, col: Color) -> void:
	status_text = msg
	status_color = col

func _world_to_screen(p: Vector2) -> Vector2:
	return CANVAS_RECT.get_center() + (p - view_center) * view_zoom

func _screen_to_world(p: Vector2) -> Vector2:
	return view_center + (p - CANVAS_RECT.get_center()) / view_zoom

func _find_wood(id: int) -> Dictionary:
	for w in woods:
		if int(w["id"]) == id:
			return w
	return {}

func _find_wall(id: int) -> Dictionary:
	for r in walls:
		if int(r["id"]) == id:
			return r
	return {}

func _remove_by_id(id: int, force_single: bool) -> void:
	var target := _find_wood(id)
	if target.is_empty():
		target = _find_wall(id)
	if target.is_empty():
		return
	_push_undo()
	var partner := int(target.get("pair", 0))
	var partner_w := _find_wood(partner)
	if not partner_w.is_empty():
		partner_w["pair"] = 0
	var partner_r := _find_wall(partner)
	if not partner_r.is_empty():
		partner_r["pair"] = 0
	woods = woods.filter(func(w): return int(w["id"]) != id and (force_single or not sym_enabled or partner == 0 or int(w["id"]) != partner))
	walls = walls.filter(func(r): return int(r["id"]) != id and (force_single or not sym_enabled or partner == 0 or int(r["id"]) != partner))
	selected_id = -1
	selected_type = ""
	dirty = true

func _pick_at(world_p: Vector2) -> Dictionary:
	for i in range(walls.size() - 1, -1, -1):
		var r := Rect2(float(walls[i]["x"]), float(walls[i]["y"]), float(walls[i]["w"]), float(walls[i]["h"]))
		if r.grow(4.0).has_point(world_p):
			return {"type": "wall", "id": int(walls[i]["id"])}
	var best_id := -1
	var best_d := INF
	for w in woods:
		var d := Vector2((world_p.x - float(w["cx"])) / (float(w["w"]) * 0.5), (world_p.y - float(w["cy"])) / (float(w["h"]) * 0.5)).length_squared()
		if d <= 1.0 and d < best_d:
			best_d = d
			best_id = int(w["id"])
	if best_id != -1:
		return {"type": "wood", "id": best_id}
	return {}

func _next_house_kind(exclude: int) -> int:
	for offset in range(1, 7):
		var k := posmod(exclude + offset, 6)
		if k != exclude:
			return k
	return 0

func _add_wood_at(center: Vector2, size: Vector2) -> void:
	_push_undo()
	var wid := next_id
	next_id += 1
	woods.append({"cx": roundf(center.x), "cy": roundf(center.y), "w": maxf(32.0, roundf(size.x)), "h": maxf(24.0, roundf(size.y)), "id": wid, "pair": 0})
	if sym_enabled:
		var rng := RandomNumberGenerator.new()
		rng.seed = int(Time.get_ticks_usec() % 2147483647)
		var pc := Vector2(1200.0 - center.x + rng.randf_range(-14.0, 14.0), center.y + rng.randf_range(-26.0, 26.0))
		var ps := Vector2(size.x * rng.randf_range(0.84, 1.12), size.y * rng.randf_range(0.84, 1.12))
		ps.x = clampf(roundf(ps.x), 36.0, 300.0)
		ps.y = clampf(roundf(ps.y), 28.0, 240.0)
		pc.y = clampf(pc.y, -180.0, 800.0)
		var pid := next_id
		next_id += 1
		woods.append({"cx": roundf(pc.x), "cy": roundf(pc.y), "w": ps.x, "h": ps.y, "id": pid, "pair": wid})
		woods[woods.size() - 2]["pair"] = pid
	selected_id = wid
	selected_type = "wood"
	dirty = true

func _place_wall(center: Vector2, kind: int) -> void:
	_push_undo()
	var sz: Vector2 = HOUSE_SIZES[clampi(kind, 0, 5)]
	var rect_arr := Features._fit_comp_wall(center.x - sz.x * 0.5, center.y - sz.y * 0.5, sz.x, sz.y, _wall_arrays())
	var pool: Array = Features.REGION_LOT_POOL[posmod(base - 2, Features.REGION_LOT_POOL.size())]
	var wid := next_id
	next_id += 1
	var lot := int(pool[(wid + kind) % pool.size()])
	walls.append({"x": rect_arr[0], "y": rect_arr[1], "w": rect_arr[2], "h": rect_arr[3], "kind": clampi(kind, 0, 5), "lot": lot, "id": wid, "pair": 0})
	if sym_enabled:
		var pk := _next_house_kind(kind)
		var psz: Vector2 = HOUSE_SIZES[pk]
		var pcx := 1200.0 - (float(rect_arr[0]) + float(rect_arr[2]) * 0.5)
		var pcy := float(rect_arr[1]) + float(rect_arr[3]) * 0.5 + 28.0
		var pr := Features._fit_comp_wall(pcx - psz.x * 0.5, pcy - psz.y * 0.5, psz.x, psz.y, _wall_arrays())
		var pid := next_id
		next_id += 1
		walls.append({"x": pr[0], "y": pr[1], "w": pr[2], "h": pr[3], "kind": pk, "lot": int(pool[(pid + pk) % pool.size()]), "id": pid, "pair": wid})
		walls[walls.size() - 2]["pair"] = pid
	selected_id = wid
	selected_type = "wall"
	dirty = true

func _wall_arrays() -> Array:
	var out: Array = []
	for r in walls:
		out.append([r["x"], r["y"], r["w"], r["h"]])
	return out

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_S and event.ctrl_pressed:
			_save_all()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_Z and event.ctrl_pressed:
			_undo()
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_DELETE or event.keycode == KEY_BACKSPACE:
			if selected_id != -1:
				_remove_by_id(selected_id, event.shift_pressed)
			return
		if event.keycode == KEY_R and selected_id != -1 and selected_type == "wall":
			_push_undo()
			var r := _find_wall(selected_id)
			if not r.is_empty():
				var nk := _next_house_kind(int(r["kind"]))
				var ns: Vector2 = HOUSE_SIZES[nk]
				var c := Vector2(float(r["x"]) + float(r["w"]) * 0.5, float(r["y"]) + float(r["h"]) * 0.5)
				var pr := Features._fit_comp_wall(c.x - ns.x * 0.5, c.y - ns.y * 0.5, ns.x, ns.y, _wall_arrays())
				r["kind"] = nk
				r["x"] = pr[0]
				r["y"] = pr[1]
				r["w"] = pr[2]
				r["h"] = pr[3]
				dirty = true
			return
		if event.keycode == KEY_ESCAPE:
			get_tree().quit()
			return

	if event is InputEventMouseMotion:
		hovered_button = ""
		for k in buttons.keys():
			if buttons[k]["rect"].has_point(event.position):
				hovered_button = str(k)
		if panning:
			view_center -= (event.position - draw_start_screen) / view_zoom
			draw_start_screen = event.position
			return
		if drawing_wood:
			draw_cur_screen = event.position
			return
		if selected_id != -1 and CANVAS_RECT.has_point(event.position):
			if resizing and selected_type == "wood":
				var w := _find_wood(selected_id)
				if not w.is_empty():
					var sz := (_screen_to_world(event.position) - Vector2(float(w["cx"]), float(w["cy"]))).abs() * 2.0
					w["w"] = clampf(roundf(sz.x), 40.0, 420.0)
					w["h"] = clampf(roundf(sz.y), 32.0, 320.0)
					dirty = true
					return
			elif dragging:
				var cur := _screen_to_world(event.position)
				var delta := cur - drag_start_world
				if selected_type == "wood":
					var w := _find_wood(selected_id)
					if not w.is_empty():
						w["cx"] = roundf(drag_orig.x + delta.x)
						w["cy"] = roundf(drag_orig.y + delta.y)
						if sym_enabled and int(w["pair"]) != 0:
							var pw := _find_wood(int(w["pair"]))
							if not pw.is_empty():
								pw["cx"] = roundf(pair_orig.x + delta.x)
								pw["cy"] = roundf(pair_orig.y + delta.y)
				else:
					var r := _find_wall(selected_id)
					if not r.is_empty():
						var nx := roundf((drag_orig.x - float(r["w"]) * 0.5) + delta.x)
						var ny := roundf((drag_orig.y - float(r["h"]) * 0.5) + delta.y)
						r["x"] = nx
						r["y"] = ny
						if sym_enabled and int(r["pair"]) != 0:
							var pr := _find_wall(int(r["pair"]))
							if not pr.is_empty() and _find_wall_index(int(pr["id"])) != _find_wall_index(selected_id):
								var pcx := roundf(pair_orig.x + delta.x)
								var pcy := roundf(pair_orig.y + delta.y)
								var pr_arr := Features._fit_comp_wall(pcx - float(pr["w"]) * 0.5, pcy - float(pr["h"]) * 0.5, float(pr["w"]), float(pr["h"]), _wall_arrays_except(int(pr["id"])))
								pr["x"] = pr_arr[0]
								pr["y"] = pr_arr[1]
				dirty = true

	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_zoom_at(event.position, 1.1)
			return
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_zoom_at(event.position, 0.9)
			return
		if event.button_index == MOUSE_BUTTON_MIDDLE:
			panning = event.pressed
			draw_start_screen = event.position
			return
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if event.shift_pressed and CANVAS_RECT.has_point(event.position):
					panning = true
					draw_start_screen = event.position
					return
				for k in buttons.keys():
					if buttons[k]["rect"].has_point(event.position):
						_on_button(str(k))
						return
				if CANVAS_RECT.has_point(event.position):
					_canvas_press(event.position)
			else:
				if drawing_wood:
					drawing_wood = false
					var a := _screen_to_world(draw_start_screen)
					var b := _screen_to_world(draw_cur_screen)
					var center := (a + b) * 0.5
					var sz := Vector2(maxf(40.0, absf(a.x - b.x)), maxf(32.0, absf(a.y - b.y)))
					if absf(a.x - b.x) < 30.0 or absf(a.y - b.y) < 24.0:
						sz = Vector2(150, 105)
					_add_wood_at(center, sz)
				dragging = false
				resizing = false
		if event.button_index == MOUSE_BUTTON_RIGHT and event.pressed and CANVAS_RECT.has_point(event.position):
			var hit := _pick_at(_screen_to_world(event.position))
			if not hit.is_empty():
				_remove_by_id(int(hit["id"]), event.shift_pressed)

func _wall_arrays_except(exclude_id: int) -> Array:
	var out: Array = []
	for r in walls:
		if int(r["id"]) != exclude_id:
			out.append([r["x"], r["y"], r["w"], r["h"]])
	return out

func _find_wall_index(id: int) -> int:
	for i in walls.size():
		if int(walls[i]["id"]) == id:
			return i
	return -1

func _zoom_at(screen_p: Vector2, factor: float) -> void:
	if not CANVAS_RECT.grow(40).has_point(screen_p):
		return
	var before := _screen_to_world(screen_p)
	view_zoom = clampf(view_zoom * factor, 0.22, 2.2)
	var after := _screen_to_world(screen_p)
	view_center += before - after

func _canvas_press(pos: Vector2) -> void:
	var wp := _screen_to_world(pos)
	match tool:
		"wood":
			drawing_wood = true
			draw_start_screen = pos
			draw_cur_screen = pos
		"house":
			_place_wall(wp, house_kind)
		"delete":
			var hit := _pick_at(wp)
			if not hit.is_empty():
				_remove_by_id(int(hit["id"]), Input.is_key_pressed(KEY_SHIFT))
		_:
			var sel := _find_wood(selected_id)
			if selected_type == "wood" and not sel.is_empty():
				var handle := _world_to_screen(Vector2(float(sel["cx"]) + float(sel["w"]) * 0.5, float(sel["cy"]) + float(sel["h"]) * 0.5))
				if pos.distance_to(handle) <= 12.0:
					_push_undo()
					resizing = true
					return
			var hit := _pick_at(wp)
			if hit.is_empty():
				selected_id = -1
				selected_type = ""
				return
			_push_undo()
			selected_id = int(hit["id"])
			selected_type = str(hit["type"])
			dragging = true
			drag_start_world = wp
			if selected_type == "wood":
				var w := _find_wood(selected_id)
				drag_orig = Vector2(float(w["cx"]), float(w["cy"]))
				var pw := _find_wood(int(w.get("pair", 0)))
				if not pw.is_empty():
					pair_orig = Vector2(float(pw["cx"]), float(pw["cy"]))
			else:
				var r := _find_wall(selected_id)
				drag_orig = Vector2(float(r["x"]) + float(r["w"]) * 0.5, float(r["y"]) + float(r["h"]) * 0.5)
				var pr := _find_wall(int(r.get("pair", 0)))
				if not pr.is_empty():
					pair_orig = Vector2(float(pr["x"]) + float(pr["w"]) * 0.5, float(pr["y"]) + float(pr["h"]) * 0.5)

func _on_button(key: String) -> void:
	match key:
		"map_prev": _switch_base(base - 1)
		"map_next": _switch_base(base + 1)
		"tool_select": tool = "select"
		"tool_wood": tool = "wood"
		"tool_house": tool = "house"
		"tool_delete": tool = "delete"
		"sym_toggle": sym_enabled = not sym_enabled
		"zones_toggle": show_zones = not show_zones
		"grid_toggle": show_grid = not show_grid
		"save_all": _save_all()
		"undo": _undo()
		"reset_view":
			view_center = Vector2(600, 310)
			view_zoom = 0.72
		"autogen":
			_push_undo()
			var e := Features.default_comp_layout(base, variant_counter)
			variant_counter += 1
			table[str(base)] = e
			_load_base(base, true)
			dirty = true
			_toast("已生成一版竞技草稿（未保存，可撤销或点保存生效）", Color("e6cf93"))
		"reset_default":
			_push_undo()
			table[str(base)] = Features.default_comp_layout(base, 0)
			_load_base(base, true)
			dirty = true
			_toast("已恢复默认竞技布局（未保存，可撤销）", Color("e6cf93"))
		"house_prev":
			house_kind = posmod(house_kind - 1, 6)
		"house_next":
			house_kind = (house_kind + 1) % 6
		"wood_big":
			_resize_selected_wood(1.14)
		"wood_small":
			_resize_selected_wood(0.88)
		_:
			if key.begins_with("base_pick_"):
				_switch_base(key.get_slice("_", 2).to_int())
			elif key.begins_with("house_kind_"):
				house_kind = key.get_slice("_", 2).to_int()
				tool = "house"

func _switch_base(b: int) -> void:
	if b < 1 or b > 9:
		return
	table[str(base)] = _export_entry()
	_load_base(b)
	dirty = true
	_toast("正在编辑「" + str(Features.MAP_NAMES[base]) + "」竞技版；切换地图时草稿保留在内存，记得保存全部写盘", Color("d8c48a"))

func _resize_selected_wood(factor: float) -> void:
	if selected_id == -1 or selected_type != "wood":
		return
	_push_undo()
	var w := _find_wood(selected_id)
	if w.is_empty():
		return
	w["w"] = clampf(roundf(float(w["w"]) * factor), 40.0, 420.0)
	w["h"] = clampf(roundf(float(w["h"]) * factor), 32.0, 320.0)
	dirty = true

func _stats() -> Dictionary:
	var model = Model.new(1)
	var home: Rect2 = model._zone_at(Vector2.ZERO, 0)
	var away: Rect2 = model._zone_at(Vector2.ZERO, 1)
	var wrects: Array = []
	for w in woods:
		wrects.append(Rect2(Vector2(float(w["cx"]), float(w["cy"])) - Vector2(float(w["w"]), float(w["h"])) * 0.5, Vector2(float(w["w"]), float(w["h"]))))
	var covers: Array = []
	for zone in [home, away]:
		var c := 0
		for x in model.COLS:
			for y in model.ROWS:
				var p: Vector2 = zone.position + (Vector2(x, y) + Vector2.ONE * 0.5) * model.PITCH
				if Model._point_in_woods(wrects, p):
					c += 1
		covers.append(float(c) / (model.COLS * model.ROWS))
	var in_board := 0
	var issues: Array = []
	var wall_rects: Array = []
	for i in walls.size():
		var r := Rect2(float(walls[i]["x"]), float(walls[i]["y"]), float(walls[i]["w"]), float(walls[i]["h"]))
		wall_rects.append(r)
		if Model.BOARD.intersects(r):
			in_board += 1
		if not Model.BATTLEFIELD.encloses(r):
			issues.append("建筑 #%d 超出战场外边界" % (i + 1))
		if home.grow(32.0).intersects(r) or away.grow(32.0).intersects(r):
			issues.append("建筑 #%d 侵入布阵区安全间距（橙框）" % (i + 1))
	for i in walls.size():
		for j in range(i + 1, walls.size()):
			if (wall_rects[i] as Rect2).grow(12.0).intersects(wall_rects[j]):
				issues.append("建筑 #%d 与 #%d 占地间距过近（<12）" % [i + 1, j + 1])
	if covers[0] > 0.15 or covers[1] > 0.15:
		issues.append("单侧布阵区林地覆盖率超过 15%")
	return {"cover0": covers[0], "cover1": covers[1], "in_board": in_board, "issues": issues}

func _draw() -> void:
	buttons.clear()
	draw_rect(Rect2(0, 0, W, H), Color("111820"))
	_draw_topbar()
	_draw_canvas()
	_draw_panel()
	_draw_bottom()

func _draw_topbar() -> void:
	draw_rect(Rect2(0, 0, W, 70), Color("0a1119"))
	draw_line(Vector2(0, 70), Vector2(W, 70), Color("b8914f"), 1.5)
	_tl("竞技地图编辑器", Vector2(18, 32), 20, Color("f3d58d"))
	_tl("编辑各图「竞技版」，保存即生效", Vector2(18, 55), 12, Color("9fb0b8"))
	_btn("map_prev", Rect2(196, 18, 36, 34), "<")
	_btn("map_next", Rect2(478, 18, 36, 34), ">")
	for i in 9:
		var b := i + 1
		var active := b == base
		_btn("base_pick_%d" % b, Rect2(238 + i * 27, 16, 25, 38), str(b), active, true)
	_tl(BASE_NAMES[base - 1] + " · 竞技版", Vector2(526, 33), 17, Color("f5deaa"))
	_tl("(占 " + str(Features.map_title(Features.comp_index(base))) + ")", Vector2(526, 55), 11, Color("9fb0b8"))
	_btn("undo", Rect2(1010, 16, 104, 38), "撤销 Ctrl+Z")
	_btn("save_all", Rect2(1124, 16, 164, 38), "保存全部 Ctrl+S", true, true, true)
	_btn("reset_view", Rect2(1298, 16, 124, 38), "重置视角")

func _draw_canvas() -> void:
	# Background clip region approximated with grass fill.
	var base_col := Color("617d47") if base != 1 else Color("6d8b50")
	draw_rect(CANVAS_RECT, base_col)
	# Visible world bounds
	var top_left := _screen_to_world(CANVAS_RECT.position)
	var bottom_right := _screen_to_world(CANVAS_RECT.end)
	var step_world := 32.0 * (2.0 if view_zoom < 0.45 else 1.0)
	if show_grid:
		var gx := floorf(top_left.x / step_world) * step_world
		while gx <= bottom_right.x:
			var sx := _world_to_screen(Vector2(gx, 0)).x
			draw_line(Vector2(sx, CANVAS_RECT.position.y), Vector2(sx, CANVAS_RECT.end.y), Color(1, 1, 1, 0.06), 1.0)
			gx += step_world
		var gy := floorf(top_left.y / step_world) * step_world
		while gy <= bottom_right.y:
			var sy := _world_to_screen(Vector2(0, gy)).y
			draw_line(Vector2(CANVAS_RECT.position.x, sy), Vector2(CANVAS_RECT.end.x, sy), Color(1, 1, 1, 0.06), 1.0)
			gy += step_world

	# Reference lanes from the standard map.
	var ref_features = Features.new(base)
	for lane in ref_features.lanes:
		var pts := PackedVector2Array()
		for p in lane:
			pts.append(_world_to_screen(p))
		if pts.size() >= 2:
			draw_polyline(pts, Color("c7ad7466"), maxf(3.0, 22.0 * view_zoom), true)

	# Battlefield border and board
	var bf := Rect2(_world_to_screen(Model.BATTLEFIELD.position), Model.BATTLEFIELD.size * view_zoom)
	draw_rect(bf, Color(0.05, 0.1, 0.12, 0.32), true)
	draw_rect(bf, Color(1, 1, 1, 0.22), false, 1.0)
	_draw_dashed_rect(Rect2(_world_to_screen(Vector2.ZERO), Model.BOARD.size * view_zoom), Color("f6dc86cc"), 2.0)
	_tc("战区 BOARD 1200×620（竞技固定中央战区）", CANVAS_RECT.position.x + 210, CANVAS_RECT.position.y + 20, 13, Color("ffe9a8"))

	if show_zones:
		var model = Model.new(1)
		for side in 2:
			var z: Rect2 = model._zone_at(Vector2.ZERO, side)
			var zs := Rect2(_world_to_screen(z.position), z.size * view_zoom)
			var zc := Color(0.25, 0.62, 0.95, 0.13) if side == 0 else Color(0.95, 0.32, 0.32, 0.13)
			draw_rect(zs, zc, true)
			draw_rect(zs, Color(zc.r, zc.g, zc.b, 0.7), false, 1.2)
			draw_rect(Rect2(_world_to_screen(z.grow(32.0).position), z.grow(32.0).size * view_zoom), Color(0.98, 0.72, 0.25, 0.22), false, 1.0)
			_tc("我方布阵区" if side == 0 else "敌方布阵区", zs.position.x + 48, zs.position.y + 18, 12, Color(0.88, 0.94, 1, 0.9) if side == 0 else Color(1, 0.88, 0.88, 0.9))

	# Auto-preserved outer standard scenery (reference backdrop only; not exported).
	var outer := Features._outer_scenery(base)
	for r: Rect2 in outer["woods"]:
		var oc := _world_to_screen(r.get_center())
		var orad := r.size * 0.5 * view_zoom
		var pts_o := PackedVector2Array()
		for k in 24:
			pts_o.append(oc + Vector2.from_angle(TAU * k / 24.0) * orad)
		draw_colored_polygon(pts_o, Color(0.16, 0.32, 0.2, 0.28))
	for r: Rect2 in outer["walls"]:
		draw_rect(Rect2(_world_to_screen(r.position), r.size * view_zoom), Color(0.42, 0.3, 0.22, 0.3), true)

	# Woods ellipses
	for w in woods:
		var center := _world_to_screen(Vector2(float(w["cx"]), float(w["cy"])))
		var rad := Vector2(float(w["w"]), float(w["h"])) * 0.5 * view_zoom
		_draw_ellipse(center, rad, Color("2d5a35d9"), Color("8fbf72aa"), int(w["id"]) == selected_id)

	# Walls
	var idx := 0
	for r in walls:
		idx += 1
		var sr := Rect2(_world_to_screen(Vector2(float(r["x"]), float(r["y"]))), Vector2(float(r["w"]), float(r["h"])) * view_zoom)
		var is_sel := int(r["id"]) == selected_id
		draw_rect(Rect2(sr.position + Vector2(3, 4), sr.size), Color(0, 0, 0, 0.28), true)
		draw_rect(sr, Color("b37850") if int(r["kind"]) % 2 == 0 else Color("a36846"), true)
		draw_rect(sr, Color("f4cf7a") if is_sel else Color("4b2f22"), false, 2.0 if is_sel else 1.2)
		draw_line(sr.position + Vector2(4, sr.size.y * 0.45), sr.end - Vector2(4, sr.size.y * 0.55), Color("e3a88388"), 1.5)
		_tc(str(idx) + ":" + str(r["kind"]), sr.get_center().x, sr.get_center().y + 4, 10, Color("fff4d6"))

	# Selection handles and drag preview
	if selected_id != -1 and selected_type == "wood":
		var sel := _find_wood(selected_id)
		if not sel.is_empty():
			var handle := _world_to_screen(Vector2(float(sel["cx"]) + float(sel["w"]) * 0.5, float(sel["cy"]) + float(sel["h"]) * 0.5))
			draw_rect(Rect2(handle - Vector2(6, 6), Vector2(12, 12)), Color("ffe28a"), true)
			draw_rect(Rect2(handle - Vector2(6, 6), Vector2(12, 12)), Color("3b2a10"), false, 1.5)
			_tc("宽高 %d × %d" % [int(sel["w"]), int(sel["h"])], handle.x + 42, handle.y - 8, 11, Color("fff2c4"))

	if drawing_wood:
		var a := draw_start_screen
		var b := draw_cur_screen
		var center := (a + b) * 0.5
		var rad := Vector2(maxf(20.0, absf(a.x - b.x) * 0.5), maxf(16.0, absf(a.y - b.y) * 0.5))
		_draw_ellipse(center, rad, Color(0.4, 0.9, 0.5, 0.25), Color("d6ff9ecc"), true)

	draw_rect(CANVAS_RECT, Color("b8914f"), false, 1.5)
	# In-canvas tool indicator
	var tool_names := {"select": "选择/拖动组件（拖动小黄块缩放森林）", "wood": "按住左键拖出椭圆密林", "house": "左键放置当前规格建筑（R 换选中建筑规格）", "delete": "点击组件删除（右键随时可删）"}
	_tl("当前工具：" + str(tool_names.get(tool, tool)), CANVAS_RECT.position + Vector2(12, CANVAS_RECT.size.y - 12), 13, Color("fff3cf"))

func _draw_ellipse(center: Vector2, rad: Vector2, fill: Color, edge: Color, selected: bool) -> void:
	var pts := PackedVector2Array()
	for i in 48:
		pts.append(center + Vector2.from_angle(TAU * i / 48.0) * rad)
	draw_colored_polygon(pts, fill)
	var outline := pts.duplicate()
	outline.append(pts[0])
	draw_polyline(outline, Color("f5d475") if selected else edge, 2.0 if selected else 1.4, true)
	# Decorative inner canopy rings (visual only; outline is exact gameplay ellipse).
	for k in 5:
		var ang := float(k) * TAU / 5.0
		var off := Vector2(cos(ang), sin(ang)) * rad * 0.32
		draw_circle(center + off, maxf(3.0, minf(rad.x, rad.y) * 0.36), Color(0.18, 0.38, 0.2, 0.55))
	draw_circle(center, maxf(3.0, minf(rad.x, rad.y) * 0.42), Color(0.24, 0.46, 0.24, 0.6))

func _draw_dashed_rect(rect: Rect2, col: Color, width: float) -> void:
	var step := 12.0
	var dash := 7.0
	var sides := [[rect.position, Vector2(rect.end.x, rect.position.y)], [Vector2(rect.end.x, rect.position.y), rect.end], [rect.end, Vector2(rect.position.x, rect.end.y)], [Vector2(rect.position.x, rect.end.y), rect.position]]
	for s in sides:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var len := a.distance_to(b)
		var dir := a.direction_to(b)
		var d := 0.0
		while d < len:
			draw_line(a + dir * d, a + dir * minf(len, d + dash), col, width)
			d += step

func _draw_panel() -> void:
	draw_rect(PANEL_RECT, Color("17212b"))
	draw_rect(PANEL_RECT, Color("4c5e6c"), false, 1.0)
	var px := PANEL_RECT.position.x + 12.0
	var pw := PANEL_RECT.size.x - 24.0
	var y := PANEL_RECT.position.y + 10.0
	_tc("编辑工具", PANEL_RECT.position.x + pw * 0.5 + 6, y + 16, 16, Color("f0cf83"))
	y += 28
	var tw := (pw - 8) * 0.5
	_btn("tool_select", Rect2(px, y, tw, 34), "选择/移动", tool == "select")
	_btn("tool_wood", Rect2(px + tw + 8, y, tw, 34), "添加森林", tool == "wood")
	y += 40
	_btn("tool_house", Rect2(px, y, tw, 34), "添加建筑", tool == "house")
	_btn("tool_delete", Rect2(px + tw + 8, y, tw, 34), "删除组件", tool == "delete")
	y += 44
	draw_line(Vector2(px, y), Vector2(px + pw, y), Color("334452"), 1.0)
	y += 10
	_tl("建筑规格（点击选定后放置）", Vector2(px, y + 12), 12, Color("b9c7d1"))
	y += 20
	for k in 6:
		var col := k % 3
		var row := k / 3
		var cell_w := (pw - 12) / 3.0
		_btn("house_kind_%d" % k, Rect2(px + col * (cell_w + 6.0), y + row * 34, cell_w, 30), "规格%d" % k, house_kind == k)
	y += 74
	_tl("当前：" + str(HOUSE_NAMES[house_kind]) + "  %d×%d" % [int(HOUSE_SIZES[house_kind].x), int(HOUSE_SIZES[house_kind].y)], Vector2(px, y + 12), 11, Color("e5d2a4"))
	_tl("快捷键 R：更换选中建筑的规格造型", Vector2(px, y + 28), 10, Color("8fa0ad"))
	y += 38
	_btn("wood_big", Rect2(px, y, tw, 30), "森林放大 +", false, selected_type == "wood" and selected_id != -1)
	_btn("wood_small", Rect2(px + tw + 8, y, tw, 30), "森林缩小 -", false, selected_type == "wood" and selected_id != -1)
	y += 40
	_btn("sym_toggle", Rect2(px, y, pw, 32), "对称辅助（位置对称/异形组件）：" + ("开" if sym_enabled else "关"), sym_enabled)
	y += 38
	var half_w := (pw - 8) * 0.5
	_btn("zones_toggle", Rect2(px, y, half_w, 28), "布阵框:" + ("显" if show_zones else "隐"), show_zones)
	_btn("grid_toggle", Rect2(px + half_w + 8, y, half_w, 28), "网格:" + ("显" if show_grid else "隐"), show_grid)
	y += 40
	_btn("autogen", Rect2(px, y, pw, 34), "自动换一版随机草稿")
	y += 40
	_btn("reset_default", Rect2(px, y, pw, 32), "恢复此图默认竞技布局")
	y += 42
	draw_line(Vector2(px, y), Vector2(px + pw, y), Color("334452"), 1.0)
	y += 8
	var st := _stats()
	_tl("战场内建筑：%d 栋（森林椭圆 %d 片）" % [int(st["in_board"]), woods.size()], Vector2(px, y + 12), 12, Color("e8eef2"))
	y += 20
	_tl("左布阵区树林：%.1f%%　右布阵区：%.1f%%" % [float(st["cover0"]) * 100.0, float(st["cover1"]) * 100.0], Vector2(px, y + 12), 11, Color("a8dfae") if maxf(st["cover0"], st["cover1"]) <= 0.12 else Color("f2c878"))
	y += 22
	var issues: Array = st["issues"]
	if issues.is_empty():
		_tl("✓ 布局几何校验通过", Vector2(px, y + 12), 12, Color("8fe3b0"))
	else:
		_tl("校验提示（%d 项）：" % issues.size(), Vector2(px, y + 12), 11, Color("ff9c8a"))
		y += 16
		for i in mini(issues.size(), 5):
			_tl("· " + str(issues[i]), Vector2(px, y + 11), 10, Color("ffb3a6"))
			y += 14

func _draw_bottom() -> void:
	draw_rect(Rect2(0, 830, W, H - 830), Color("0b121a"))
	draw_line(Vector2(0, 830), Vector2(W, 830), Color("4d5d68"), 1.0)
	_tl("操作：左键选择/拖拽 · 右键删除（Shift+右键只删单个） · Shift+左键或中键平移画布 · 滚轮缩放 · Delete 删除选中 · R 换建筑造型", Vector2(18, 852), 12, Color("b5c3cd"))
	_tl("未保存改动已保存在内存草稿中，切换页面不会丢；点右上角「保存全部」写入游戏配置。" if dirty else status_text, Vector2(18, 878), 12, status_color if not dirty else Color("f2d185"))

func _btn(key: String, rect: Rect2, label: String, active := false, enabled := true, primary := false) -> void:
	buttons[key] = {"rect": rect, "enabled": enabled}
	var fill := Color("1f2c3a")
	var border := Color("435869")
	var ink := Color("e9eef2")
	if not enabled:
		fill = Color("171f28")
		ink = Color("687580")
	elif primary:
		fill = Color("d4a856")
		border = Color("f3d58d")
		ink = Color("1b1308")
	elif active:
		fill = Color("2e4b3d")
		border = Color("9ad29f")
		ink = Color("f0ffe9")
	elif hovered_button == key:
		border = Color("d8b468")
	draw_rect(rect, fill, true)
	draw_rect(rect, border, false, 1.4 if active or primary else 1.0)
	_tc(label, rect.get_center().x, rect.get_center().y + 4.5, 12, ink)

func _tl(text: String, pos: Vector2, size: int, col: Color) -> void:
	if text != "":
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)

func _tc(text: String, cx: float, baseline: float, size: int, col: Color) -> void:
	if text == "":
		return
	var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_string(font, Vector2(cx - w * 0.5, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
