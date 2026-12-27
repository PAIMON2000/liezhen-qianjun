extends RefCounted

# Main menu layout in logical coordinates.

const Pixels = preload("res://src/pixel_units.gd")
const UI = preload("res://src/pixel_ui.gd")
const AT = preload("res://src/ui_a_theme.gd")
const LocalRecord = preload("res://src/local_record.gd")
const PROJECT_URL := "https://github.com/PAIMON2000/liezhen-qianjun"
const PROFILE_FILE := "user://lzqj_menu_profile_v1.json"
const DEFAULT_NAME := "青岚校尉"
const CONTENT_LEFT := 96.0
const MENU_WIDTH := 202.0
const DAILY_LEFT := 358.0
const DAILY_WIDTH := 208.0
const DAILY_TOP := 66.0
const DAILY_HEIGHT := 250.0
const ROW_TOP := 100.0
const ROW_PITCH := 44.0
const FOOTER_TOP := 316.0

var name_action := false
var drawer := false
var _profile_record
var _name_loaded := false
var _local_name := DEFAULT_NAME
var _local_suffix := "1234"
var _connect_tried := false
var _manual_sync := false
var _g_ref: WeakRef


func draw(g, menu) -> void:
	if g.home.privacy_seen and not _connect_tried and g.ranks and g.ranks.sync:
		_connect_tried = true
		g.ranks.sync.connect_host()
	if _g_ref == null or _g_ref.get_ref() != g:
		_g_ref = weakref(g)
	if g.ranks and g.ranks.sync and not g.ranks.sync.player_name_changed.is_connected(_on_player_name_changed):
		g.ranks.sync.player_name_changed.connect(_on_player_name_changed)
	if menu.choosing_network:
		AT.camp(g)
	else:
		AT.home_backdrop(g)
	var ox: float = (g.w - 640.0) * 0.5
	if AT.mist(g):
		AT.hanging(g,Rect2(65+ox,-5,248,342))
		AT.menu(g, "camp_menu", false, true)
		AT.Art.rule(g, 94+ox, 55, 206)
		AT.tc(g, 233+ox, 40, "联机对战" if menu.choosing_network else "列阵千军", 17, UI.skin(g).accent)
	else:
		AT.menu(g, "camp_menu")
		AT.Art.surface(g, UI.skin(g), Rect2(90 + ox, 62, 214, 258), "cloth")
	_draw_nav(g, ox)
	_draw_leader(g, ox)
	_draw_modes(g, ox, menu.choosing_network)
	_draw_daily(g, ox)
	_draw_footer(g, ox)
	if name_action:
		_draw_name_action(g, ox)
	elif drawer:
		draw_menu(g, false)


# ---------------------------------------------------------------------------
# New-key dispatch. Returns true when the key was consumed.
# ---------------------------------------------------------------------------

func draw_menu(g, room: bool) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(UI.INK, 0.54))
	var keys := ["home", "book", "policies", "settings"] if room else ["honors", "ranks", "history", "book", "settings"]
	var names := ["返回主页", "兵种图鉴", "阵营国策", "设置"] if room else ["个人荣誉", "群英榜", "回放", "兵种图鉴", "设置"]
	var left := AT.menu_box(g).position.x
	var width := 156 if room else 214
	if AT.mist(g):
		AT.Art.veil(g, Rect2(left, 12, width, 250 if room else 308), 0.98)
	else:
		AT.Art.surface(g, UI.skin(g), Rect2(left, 62, width, 200 if room else 258), "cloth")
	AT.menu(g, "camp_menu", true, true)
	for i in keys.size():
		AT.labeled_button(g, keys[i], Rect2(left + 9, 72 + 46 * i, width - 18, 44), names[i], false, true, 14)


func handle_key(g, key: String) -> bool:
	if key == "camp_menu":
		drawer = not drawer
		g._cancel_gesture()
		g.queue_redraw()
		return true
	drawer = false
	if name_action:
		if key == "home_name_copy":
			var value := player_tag(g)
			DisplayServer.clipboard_set(value)
			name_action = false
			g._notify("已复制昵称：" + value)
		elif key == "home_name_sync":
			name_action = false
			if g.ranks and g.ranks.sync and g.ranks.sync.refresh_identity():
				_manual_sync = true
				g._notify("正在同步平台昵称")
			else:
				g._notify("当前环境未连接平台，无法同步昵称")
		elif key == "home_name_cancel":
			name_action = false
		g._cancel_gesture()
		g.queue_redraw()
		return true
	if key == "home_name_action":
		name_action = true
		g._cancel_gesture()
		g.queue_redraw()
		return true
	if key == "home_daily_play":
		if g.dialog == "" and g.room.active and g.home.mode == "" and not g.world and g.game.phase == "opening":
			g.daily.refresh()
			g.flow.play_daily(g)
			g._cancel_gesture()
			g.queue_redraw()
		return true
	if key == "home_daily_board":
		if g.dialog == "" and g.room.active and g.home.mode == "" and not g.world and g.game.phase == "opening":
			g.dialog = "ranks"
			g.ranks.open(g.pixels.factions[0], 4)
			g._cancel_gesture()
			g.queue_redraw()
		return true
	if key == "home_project_link":
		OS.shell_open(PROJECT_URL)
		g._cancel_gesture()
		return true
	return false


# ---------------------------------------------------------------------------
# platform account nickname tag + copy / sync dialog. Game nicknames follow the
# platform account so main menu, leaderboard rows and other players all agree.
# ---------------------------------------------------------------------------

func _ensure_profile() -> void:
	if _name_loaded:
		return
	_name_loaded = true
	var data: Dictionary = _profile_storage().read_data()
	if data.get("name") is String:
		var cached := str(data.get("name")).strip_edges()
		if cached != "":
			_local_name = cached.substr(0, 24)
	if data.get("suffix") is String:
		var suffix := str(data.get("suffix")).strip_edges()
		if suffix != "":
			_local_suffix = suffix.substr(0, 4)


func _profile_storage():
	if _profile_record == null:
		_profile_record = LocalRecord.new(PROFILE_FILE)
	return _profile_record


func _save_profile() -> void:
	_profile_storage().write_data({"name": _local_name, "suffix": _local_suffix})


func _display_parts(g) -> Array:
	_ensure_profile()
	var base := _local_name
	var suffix := _local_suffix
	if g != null and g.ranks and g.ranks.sync and g.ranks.sync.state == "ready":
		var alias := str(g.ranks.sync.alias_name).strip_edges()
		var nick := str(g.ranks.sync.player_name).strip_edges()
		if alias != "":
			var cut := alias.rfind(" ")
			if cut > 0 and cut < alias.length() - 1:
				suffix = alias.substr(cut + 1).strip_edges().substr(0, 4)
				base = alias.substr(0, cut).strip_edges()
		if nick != "":
			base = nick
			if _local_name != nick or _local_suffix != suffix:
				_local_name = nick
				_local_suffix = suffix
				_save_profile()
	return [base, suffix]


func player_tag(g) -> String:
	var parts := _display_parts(g)
	return str(parts[0]) + "#" + str(parts[1])


func _on_player_name_changed() -> void:
	var g = _g_ref.get_ref() if _g_ref != null else null
	if g == null or not is_instance_valid(g):
		return
	_display_parts(g)
	if _manual_sync:
		_manual_sync = false
		if g.ranks.sync.identity_sync_error:
			g._notify("昵称同步失败，请检查网络后重试")
		else:
			g._notify("已同步平台昵称：" + player_tag(g))
	g.queue_redraw()


func _draw_nav(g, ox: float) -> void:
	var labels := ["群英榜", "回放", "图鉴", "设置"]
	var keys := ["ranks", "history", "book", "settings"]
	if g.support:
		labels.append("支持我")
		keys.append("support")
	var pitch := 44.0 if g.support else 48.0
	for i in keys.size():
		var box := Rect2(197 + ox + (i - keys.size() * 0.5) * pitch, 276, pitch, AT.TOUCH_HEIGHT)
		if AT.mist(g):
			AT.ui_icon(g, ["crown","history","book","settings","heart"][i],Vector2(box.get_center().x,288),16,AT.TITLE)
		AT.tc(g, box.get_center().x, 312 if AT.mist(g) else 301, labels[i], 11, AT.IVORY, true)
		g.buttons[keys[i]] = box


func _draw_leader(g, ox: float) -> void:
	var left := CONTENT_LEFT + ox
	g.honors.draw_flag(g, Rect2(left + 11, 63, 26, 31))
	AT.tl(g, left + 48, 74, g.honors.display_title(), 10, AT.IVORY, MENU_WIDTH - 52)
	AT.tl(g, left + 48, 89, player_tag(g), 15, AT.IVORY, MENU_WIDTH - 52)
	g.buttons["honors"] = Rect2(left, 56, MENU_WIDTH, AT.TOUCH_HEIGHT)


func _draw_modes(g, ox: float, choosing_network: bool) -> void:
	var left := CONTENT_LEFT + ox
	var labels := ["人机对战", "联机对战", "战役 · 风云际会", "初战教学"]
	var keys := ["mode_ai", "network_select", "mode_pve", "lesson"]
	var icons := ["ai", "remote", "pve", "book"]
	if choosing_network:
		labels = ["本地联机", "远程联机", "返回"]
		keys = ["mode_lan", "mode_remote", "network_back"]
		icons = ["lan", "remote", "back"]
	for i in keys.size():
		var box := Rect2(left, ROW_TOP + i * ROW_PITCH, MENU_WIDTH, AT.TOUCH_HEIGHT)
		var cy := box.get_center().y
		g.draw_line(Vector2(left + 10, box.position.y), Vector2(box.end.x - 10, box.position.y), Color(UI.skin(g).trim, 0.54))
		if keys[i] == "lesson" and not g.tutorial.completed:
			AT.Art.ember(g, box.grow(-2))
			AT.right_text(g, box.end.x-32, cy+4, "推荐", 11, AT.TITLE)
		AT.ui_icon(g, icons[i], Vector2(left + 27, cy), 22.0 if AT.mist(g) else 17.0, AT.IVORY)
		AT.tl(g, left + 47, cy + 5, labels[i], 15 if AT.mist(g) else 14, AT.IVORY, 135)
		AT.arrow_right(g, Vector2(box.end.x - 18, cy), AT.IVORY)
		g.buttons[keys[i]] = box
	g.draw_line(Vector2(left + 10, 276), Vector2(left + MENU_WIDTH - 10, 276), Color(UI.skin(g).trim, 0.54))


func _draw_daily(g, ox: float) -> void:
	var card := Rect2(DAILY_LEFT + ox, DAILY_TOP, DAILY_WIDTH, DAILY_HEIGHT)
	var cx := card.get_center().x
	var top := card.position.y
	var ink := AT.IVORY if AT.mist(g) else AT.Art.INK
	if AT.mist(g):
		AT.hanging(g,Rect2(card.position.x-21,39,250,296))
	else:
		AT.Art.surface(g, UI.skin(g), card, "paper")

	var parts: PackedStringArray = str(g.daily.title).split(" · ")
	var place: String = parts[0] if parts.size() > 0 else str(g.daily.title)
	var factions: Array = g.daily._factions
	if factions.size() < 2:
		return
	AT.tc(g, cx, top + 24, "今日军令", 12, ink)
	AT.banner(g, int(factions[0]), cx - 73, top + 14, 34)
	AT.banner(g, int(factions[1]), cx + 73, top + 14, 34)
	var title_size := 22
	while title_size > 16 and AT.measure(g, place, title_size) > 104.0:
		title_size -= 1
	AT.tc(g, cx, top + 54, place, title_size, UI.skin(g).accent if AT.mist(g) else ink)
	AT.tc(g, cx - 73, top + 77, Pixels.NAMES[int(factions[0])], 10, ink)
	AT.tc(g, cx + 73, top + 77, Pixels.NAMES[int(factions[1])], 10, ink)
	AT.tc(g, cx, top + 95, "敌军阵容", 11, ink)
	_draw_enemy_grid(g, cx, top + 101, DAILY_WIDTH, 44)

	g.draw_line(Vector2(card.position.x + 10, top + 152), Vector2(card.end.x - 10, top + 152), Color(177/255.0, 146/255.0, 92/255.0, 0.35), 1.0)
	var played := int(g.daily.attempts) > 0
	var rank_text := "未上榜" if played else "未挑战"
	var board: Dictionary = {}
	if g.ranks and g.ranks.sync:
		board = g.ranks.sync.boards.get("daily", {})
	var me: Dictionary = board.get("me", {}) if board is Dictionary else {}
	if int(me.get("rank", 0)) > 0:
		rank_text = "第%d名" % int(me.get("rank", 0))
	var best_text := ("%d 分" % int(g.daily.best)) if int(g.daily.best) > 0 else "0 分"
	AT.tc(g, cx - 47.5, top + 168, "查看榜单", 11, ink)
	g._text(cx - 90.5, top + 189, 86, rank_text, 17, ink)
	AT.tc(g, cx + 47.5, top + 168, "今日最佳", 11, ink)
	g._text(cx + 4.5, top + 189, 86, best_text, 17, ink)
	g.draw_line(Vector2(cx, top + 160), Vector2(cx, top + 188), Color(177/255.0, 146/255.0, 92/255.0, 0.16), 1.0)
	g.buttons["home_daily_board"] = Rect2(cx - 85, top + 152, 170, AT.TOUCH_HEIGHT)

	var action := Rect2(cx - 76, top + 200, 152, AT.TOUCH_HEIGHT)
	AT.labeled_button(g, "home_daily_play", action, "再战今日残局" if played else "挑战今日残局", true, true, 16)


func _draw_enemy_grid(g, center_x: float, top: float, width: float, height: float) -> void:
	var roster: Dictionary = g.daily._roster
	var kinds: Array = roster.keys()
	var count_kinds := kinds.size()
	if count_kinds == 0:
		return
	var cols := count_kinds if count_kinds<=4 else ceili(count_kinds/2.0)
	var rows := ceili(float(count_kinds)/cols)
	var pitch := (width-14)/cols
	var ink := AT.IVORY if AT.mist(g) else AT.Art.INK
	for i in count_kinds:
		var kind := int(kinds[i])
		var row := floori(float(i)/cols)
		var slots := mini(cols,count_kinds-row*cols)
		var cx := center_x+(i%cols-(slots-1)*0.5)*pitch
		var cy := top+(row+0.5)*height/rows
		var extent := 30.0 if rows==1 else 20.0
		var name := str(g.game.unit(kind).name)
		var labelled := rows==1 and AT.measure(g,name,10)<pitch-3
		if labelled: cy-=6
		var region: Rect2 = Pixels.portrait_region(kind, int(g.daily._factions[1]))
		if region.size.x<=0: continue
		_portrait(g,kind,Vector2(cx-9,cy),extent*32.0/region.size.x)
		AT.tc(g,cx+extent*0.4,cy+4,"×%d" % int(roster[kinds[i]]),11,ink)
		if labelled: AT.tc(g,cx,cy+26,name,10,ink,true)


func _portrait(g, kind: int, center: Vector2, size: float) -> void:
	AT.portrait(g, g.pixels, int(g.daily._factions[1]), kind, center, size)


func _draw_footer(g, ox: float) -> void:
	var x := 344.0 + ox
	g.buttons["home_privacy"] = Rect2(x + 131, FOOTER_TOP, 70, AT.TOUCH_HEIGHT)
	g.buttons["home_project_link"] = Rect2(x, FOOTER_TOP, 130, AT.TOUCH_HEIGHT)
	AT.tc(g, x + 65, 345, "列阵千军 · 开源项目", 11, AT.IVORY, true)
	AT.tc(g, x + 165, 345, "隐私政策", 11, AT.IVORY, true)
	AT.tc(g, 197 + ox, 345, "适龄提示 12+", 10, AT.IVORY, true)


func _modal_button(g, key: String, rect: Rect2, title: String, primary := true) -> void:
	AT.labeled_button(g, key, rect, title, primary)


func _draw_name_action(g, ox: float) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(2/255.0, 7/255.0, 12/255.0, 0.66))
	var box := Rect2(150 + ox, 76, 340, 204)
	AT.chamfer(g, box, 8.0, Color(8/255.0, 23/255.0, 35/255.0, 0.97), Color(196/255.0, 160/255.0, 97/255.0, 0.95), Color(240/255.0, 209/255.0, 150/255.0, 0.10))
	AT.tc(g, 320 + ox, 106, "玩家昵称", 18, Color("f0d39d"))
	g._text(176 + ox, 138, 288, player_tag(g), 20, Color("f0e2c5"))
	AT.tc(g, 320 + ox, 160, "昵称与排行榜同步自平台账号", 9, Color("a99a83"))
	_modal_button(g, "home_name_copy", Rect2(176 + ox, 174, 137, AT.TOUCH_HEIGHT), "复制昵称")
	_modal_button(g, "home_name_sync", Rect2(327 + ox, 174, 137, AT.TOUCH_HEIGHT), "同步昵称")
	_modal_button(g, "home_name_cancel", Rect2(260 + ox, 228, 120, AT.TOUCH_HEIGHT), "取消", false)
