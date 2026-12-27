extends RefCounted

const Pixels = preload("res://src/pixel_units.gd")
const WORDMARK = preload("res://skins/wordmark.png")
const STUDIO_MARK = preload("res://skins/studio_mark.svg")
const UI = preload("res://src/pixel_ui.gd")
const AT = preload("res://src/ui_a_theme.gd")
var showcase := [Pixels.GAUL, Pixels.VICTORIA]

# A launch changes only the title art. Never advance the match RNG or edit a draft.
func rotate_showcase(path := "user://lzqj_showcase_v1.json") -> void:
	var record = preload("res://src/local_record.gd").new(path)
	var count := Pixels.NAMES.size()
	var next = record.read_data().get("next", 0)
	var first := int(next) if record.whole(next, 0, count - 1) else 0
	showcase = [first, (first + 5) % count]
	record.write_data({"next": (first + 3) % count})

var choosing_network := false
var mode = ""
var launch_note = ""
var a_menu = preload("res://src/main_menu_a.gd").new()


func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size)

const NOTICE_FILE = "user://world_notice_v1.txt"
const PRIVACY_FILE = "user://privacy_consent_v7.txt"
var notice_open = false
# Two-stage first launch: privacy consent first, then the world notice.
var privacy_seen := true
var declined := false
var exit_hint := false
var privacy_doc := false

func _flag(path: String) -> bool:
	return FileAccess.file_exists(path) and FileAccess.get_file_as_string(path) == "1"

func _store_flag(path: String) -> void:
	var marker = FileAccess.open(path, FileAccess.WRITE)
	if marker:
		marker.store_string("1")
		marker.close()

func first_launch():
	if OS.has_feature("web"):
		var storage = JavaScriptBridge.get_interface("LzqjNotice")
		privacy_seen = storage != null and storage.privacySeen()
		notice_open = not privacy_seen or not (storage and storage.seen())
	else:
		privacy_seen = _flag(PRIVACY_FILE)
		notice_open = not privacy_seen or not _flag(NOTICE_FILE)

func acknowledge():
	notice_open = false
	if OS.has_feature("web"):
		var storage = JavaScriptBridge.get_interface("LzqjNotice")
		if storage: storage.confirm()
	else:
		_store_flag(NOTICE_FILE)

func agree_privacy():
	declined = false
	exit_hint = false
	if OS.has_feature("web"):
		var storage = JavaScriptBridge.get_interface("LzqjNotice")
		if storage:
			storage.confirmPrivacy()
			privacy_seen = true
			notice_open = not storage.seen()
	else:
		_store_flag(PRIVACY_FILE)
		privacy_seen = true
		notice_open = not _flag(NOTICE_FILE)

func open_privacy() -> void:
	if OS.has_feature("web"):
		var bridge = JavaScriptBridge.get_interface("LzqjPrivacy")
		if bridge:
			bridge.open()
			return
	privacy_doc = true

var licenses_doc := false

func open_licenses() -> void:
	if OS.has_feature("web"):
		var bridge = JavaScriptBridge.get_interface("LzqjLicenses")
		if bridge:
			bridge.open()
			return
	licenses_doc = true

func draw_licenses_doc(g):
	g.buttons.clear()
	g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	var card = Rect2(g.w/2-262,g.h/2-164,524,328)
	AT.chamfer(g, card, 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	var x = card.position.x
	g._text(x,g.h/2-132,card.size.x,"制作名单与许可（摘要）",20,g.GOLD)
	var studio_name := "Link-稚子工作室"
	var studio_size := 22
	var pixel_size := maxi(1, roundi(studio_size * g.scale.x))
	var name_width: float = g.font.get_string_size(studio_name, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size).x / g.scale.x
	var mark_size := 28.0
	var studio_x: float = g.w/2 - (mark_size + 8 + name_width) / 2
	g.draw_texture_rect(STUDIO_MARK, Rect2(Vector2(studio_x, g.h/2-114).round(), Vector2.ONE * mark_size), false)
	_text_left(g, studio_x + mark_size + 8, g.h/2-91, studio_name, studio_size, g.GOLD)
	var lines = [
		"原版配乐：Alexander Nakarada，采用 CC BY 4.0 授权。",
		"曲目：Adventure Awaits / Celtic Atmosphere /",
		"Blacksmith / The Great Battle（选段循环并调整音量）。",
		"许可：https://creativecommons.org/licenses/by/4.0/",
		"来源：https://creatorchords.com（完整链接见许可弹窗）。",
		"字体：Noto Sans SC（SIL OFL）；引擎：Godot Engine；音效程序合成。",
		"源码：github.com/PAIMON2000/liezhen-qianjun",
	]
	var lx = _left_block_x(g, lines, 14)
	for i in lines.size():
		_text_left(g, lx, g.h/2-60+i*23, lines[i], 14, g.WHITE)
	_a_button(g, "licenses_doc_close", UI.settings_back_box(g.w, g.h), "返回", true, true, 16)

func draw_notice(g):
	var y = (g.h-306)/2
	g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	AT.Art.surface(g, UI.skin(g), Rect2(g.w / 2 - 260, y, 520, 306), "cloth")
	if not privacy_seen:
		_draw_privacy(g, y)
	else:
		_draw_world_notice(g, y)
	if privacy_doc:
		draw_privacy_doc(g)

func _text_left(g, x: float, baseline: float, value: String, size: int, color: Color):
	g.draw_set_transform(Vector2.ZERO, 0, Vector2.ONE / g.scale)
	g.draw_string(g.font, (Vector2(x, baseline) * g.scale).round(), value, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(1, roundi(size * g.scale.x)), color)
	g.draw_set_transform(Vector2.ZERO)

func _left_block_x(g, lines: Array, size: int) -> float:
	var pixel_size = maxi(1, roundi(size * g.scale.x))
	var widest = 0.0
	for line in lines:
		widest = maxf(widest, g.font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, pixel_size).x / g.scale.x)
	return g.w/2 - minf(widest, UI.CONTENT_WIDTH) / 2.0

func _draw_privacy(g, y: float):
	var cx = g.w/2
	for side in [-1,1]:
		var mark = Vector2(cx+side*152,y+33)
		g.draw_line(mark,Vector2(cx+side*242,mark.y),g.LINE)
		g.draw_colored_polygon([mark+Vector2(-4,0),mark+Vector2(0,-4),mark+Vector2(4,0),mark+Vector2(0,4)],g.GOLD)
	g._text(0,y+40,g.w,"隐私政策与个人信息保护",22,g.GOLD)
	var lines = [
		"· 联机昵称与玩家编号：用于对局展示与玩家区分",
		"· 对战战绩与云存档：用于功勋录与换设备同步",
		"· 本机数据：设置、进度、回放与网页运行记录",
		"· 举报凭证：双方编号、原因与战况，可能存入本机",
		"可选平台功能包括登录、排行榜、云存档与统计",
		"使用平台服务前，请查阅当前版本的数据说明",
	]
	var lx = _left_block_x(g, lines, 14)
	for i in lines.size():
		_text_left(g, lx, y+74+i*20, lines[i], 14, g.WHITE)
	g._text(0,y+204,g.w,"未满 14 周岁请在监护人陪同下同意　·　适龄提示 12+",13,g.GOLD)
	_a_button(g, "privacy_view", Rect2(cx-260, y+230, 172, 52), "查看隐私政策", false, true, 15)
	_a_button(g, "privacy_agree", Rect2(cx-86, y+230, 172, 52), "同意并继续", true, true, 15)
	_a_button(g, "privacy_decline", Rect2(cx+88, y+230, 172, 52), "不同意", false, true, 15)
	if declined:
		g.buttons.clear()
		var panel = Rect2(cx-205,y+40,410,170)
		g.renderer.page_ground(g)
		g._text(panel.position.x,y+86,panel.size.x,"未同意隐私政策，游戏无法继续运行",18,g.GOLD)
		g._text(panel.position.x,y+116,panel.size.x,"你可以返回查看隐私政策或退出游戏",14)
		if exit_hint:
			g._text(panel.position.x,y+142,panel.size.x,"请关闭当前页面",14,g.DIM)
			_a_button(g, "privacy_back",Rect2(cx-91,y+152,182,46),"返回",true,true,16)
		else:
			_a_button(g, "privacy_back",Rect2(cx-186,y+146,180,46),"返回",true,true,16)
			_a_button(g, "privacy_exit",Rect2(cx+6,y+146,180,46),"退出游戏",false,true,16)

func _draw_world_notice(g, y: float):
	var cx = g.w/2
	UI.divider(g, Vector2(cx, y + 62), 78)
	for side in [-1,1]:
		var mark = Vector2(cx+side*108,y+39)
		g.draw_line(mark,Vector2(cx+side*230,mark.y),g.LINE)
		g.draw_colored_polygon([mark+Vector2(-4,0),mark+Vector2(0,-4),mark+Vector2(4,0),mark+Vector2(0,4)],g.GOLD)
	g._text(0,y+47,g.w,"架空世界声明",23,g.GOLD)
	g._text(0,y+93,g.w,"本游戏采用架空世界设定。",17,g.WHITE)
	g._text(0,y+135,g.w,"部分兵种与文化元素取材于历史。",16,g.WHITE)
	g._text(0,y+162,g.w,"游戏中的阵营关系、战争及故事情节均为虚构。",16,g.WHITE)
	g._text(0,y+205,g.w,"我们倡导公平竞技，尊重不同民族与文化。",17,g.GOLD)
	_a_button(g, "notice_confirm",Rect2(cx-106,y+230,212,52),"我知道了",true,true,18)
	g._text(cx-260,y+298,150,"适龄提示 12+",13,g.DIM)

# Desktop fallback when the web policy dialog is unavailable: key points of
# docs/privacy.md. The full text ships with the desktop build.
func draw_privacy_doc(g):
	g.buttons.clear()
	g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	var card = Rect2(g.w/2-262,g.h/2-164,524,328)
	AT.chamfer(g, card, 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	var x = card.position.x
	g._text(x,g.h/2-128,card.size.x,"隐私政策（摘要）",20,g.GOLD)
	var lines = [
		"开源版默认将设置、进度与战绩保存在本机。",
		"如果你使用联机功能，房间成员将交换对局信息。",
		"局域网默认不接收举报。自测开启时，记录保存在房主设备。",
		"平台举报未确认时会尝试存本机并复制凭证。",
		"在设置中可清理本机存档，操作前请做好备份。",
		"接入这些服务后，数据规则以当前发布者和平台说明为准。",
		"未成年人请在监护人指导下使用。",
		"需要查询、更正或删除数据时，请联系当前版本的发布者。",
	]
	var lx = _left_block_x(g, lines, 14)
	for i in lines.size():
		_text_left(g, lx, g.h/2-96+i*26, lines[i], 14, g.WHITE)
	_a_button(g, "privacy_doc_close", UI.settings_back_box(g.w, g.h), "返回", true, true, 16)

func _banner(g) -> float:
	g.room.backdrop(g, 1)
	var base: float = g.h - 97
	var width := minf(clampf((g.w - 360) * 0.5, 140, 154), (base - 52) * 44 / 54)
	var offset := minf(g.w * 0.5 - width * 0.5 - 6, 270)
	for side in 2:
		var dir := 1 - 2 * side
		var cx: float = g.w / 2 - dir * offset
		var nation: int = showcase[side]
		g.room.standard(g, nation, Vector2(cx, base - width * 54 / 44 - 9), width)
		for i in 3:
			var feet := Vector2(cx + dir * (i - 1) * 55, base)
			g.draw_rect(Rect2(feet - Vector2(12, 2), Vector2(24, 3)), Color("19241199"))
			var kind: int = g.room.SHOWCASE[nation][i]
			g.pixels.portrait(g, nation, kind, feet - Pixels.foot_offset(kind, 32), side == 1)

	return offset * 2 - width

func _icon_link(g, key: String, box: Rect2, label: String, size := 14) -> void:
	var down: bool = g.pressed_key == key and not g.moved
	var glyph := "menu" if key == "settings" else key
	g.renderer.ribbon.draw_icon(g, glyph, Vector2(box.position.x + 16, box.get_center().y + (2 if down else 0)), down, 26.0 if size >= 16 else (19.0 if size < 14 else 23.0))
	_link(g, key, Rect2(box.position + Vector2(30, 0), box.size - Vector2(34, 0)), label, size, Color("e8bc73"))
	g.buttons[key] = box

func _link(g, key: String, box: Rect2, label: String, size: int, ink: Color) -> void:
	g.buttons[key] = box
	var down: bool = g.pressed_key == key and not g.moved
	var baseline := box.get_center().y + size * 0.35 + (2 if down else 0)
	g.renderer.inscription(g, box.position.x, baseline, box.size.x, label, size, g.GOLD if down else ink)

func _navigation(g) -> void:
	var right: float = g.w - UI.CORNER_SIZE.x
	_link(g, "honors", Rect2(48, 3, 92, 46), g.honors.display_title(), 20, g.GOLD)
	g.buttons["honors"] = Rect2(6, 3, 140, 46)
	g.honors.draw_flag(g, Rect2(9, 5, 42, 42))
	if g.support: _link(g, "support", Rect2(6, 55, 140, 34), "支持我", 14, g.WHITE)
	var links := [["ranks", "群英榜", 94.0], ["history", "回放", 78.0], ["book", "图鉴", 78.0], ["settings", "设置", 78.0]]
	var width := 328.0
	var left := 150.0 + (right - 150.0 - width) / 2
	for item in links:
		var box := Rect2(left, 3, item[2], 46)
		_icon_link(g, item[0], box, item[1], 16)
		left += item[2]
	if g.sound.muted: g.draw_rect(Rect2(g.buttons.settings.end.x - 24, 29, 5, 5), g.RED)

func _modes(g) -> void:
	var items := [["daily", "每日残局"], ["mode_ai", "人机对战"], ["network_select", "联机对战"], ["mode_pve", "战役"], ["lesson", "初战教学"]]
	if choosing_network:
		items = [["mode_lan", "本地联机"], ["mode_remote", "远程联机"], ["network_back", "返回"]]
	var slots := items.size()
	var pitch := minf(148, floorf((g.w - 48) / (3 if choosing_network else 5)))
	var left: float = (g.w - pitch * slots) / 2
	for i in items.size():
		var box := Rect2(left + pitch * i, g.h - 90, pitch, 52)
		_link(g, items[i][0], box, items[i][1], 22, Color("ffe9be"))
		if i > 0:
			g.draw_rect(Rect2(box.position.x, box.position.y + 15, 1, 22), Color("ffe2a766"))

func draw(g):
	if mode != "":
		var width := UI.content_bounds(g.w).size.x
		var content_x := UI.content_bounds(g.w).position.x
		g._text(content_x, g.h - 8, 150, "适龄提示 12+", 12, g.DIM)
		_network(g, (g.w - width) / 2, (g.h - 350) / 2, width)
		return
	a_menu.draw(g, self)

func available(g):
	return g.link != null and g.link.available(mode)

func launcher():
	return ProjectSettings.globalize_path("res://").path_join("双机试玩.cmd")

func can_launch():
	return OS.get_name()=="Windows" and FileAccess.file_exists(launcher())

func _network(g, x: float, y: float, width: float):
	var local = mode == "lan"
	var accent = UI.AQUA if local else g.BLUE
	var cx = g.w / 2
	AT.camp(g, 0.45)
	var base: float = y + 185
	for side in 2:
		var dir := 1 - 2 * side
		var nation: int = g.pixels.factions[side]
		var center: float = cx - dir * minf(width * 0.31, 228)
		g.room.standard(g, nation, Vector2(center, y + 65), 80, side == 1 and nation == g.pixels.factions[0])
		for i in 3:
			var kind: int = g.room.SHOWCASE[nation][i]
			var at := Vector2(center + dir * (i - 1) * 50, base + 4)
			g.pixels.paint(g, at - Pixels.foot_offset(kind, 32), kind, side, 32, side == 1)
	AT.header(g, "本地联机" if local else "远程联机", "home", "主菜单", ["book", "settings"])
	if not available(g):
		var heading = "两台手机连接同一 Wi-Fi" if local else "请在支持联机的平台中打开"
		var hint = "启动「双机试玩」，两台手机扫码进入。" if local else "双方用不同账号打开同一版本，选择「远程联机」。"
		var launch = local and can_launch()
		if not launch_note.is_empty():
			hint = launch_note
		g.renderer.text(g, x, y + 229, width, heading, 18, AT.TITLE, g.font, HORIZONTAL_ALIGNMENT_CENTER)
		g.renderer.text(g, x, y + 257, width, hint, 14, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_CENTER)
		var action = Rect2(cx - 146, y + 282, 292, 60)
		AT.labeled_button(g, "launch_lan" if launch else "mode_ai", action, "生成双机试玩码" if launch else "进入人机对战", true, true, 18)
		return
	var faction = Pixels.NAMES[g.pixels.factions[0]]
	var area = Rect2(x, y + 205, floorf(width * 0.44), 69)
	AT.labeled_button(g, "faction_0", area, "", false, true, 14)
	g.room._emblem(g, g.room.CIVILIZATIONS.find(faction), area.position + Vector2(39, 34), 60)
	g._text(x + 67, y + 231, area.size.x - 105, "我方阵营", 13, accent)
	g._text(x + 67, y + 257, area.size.x - 105, faction, 19)
	UI.icon(g, "next", area.end - Vector2(23, 35), AT.ICON_GOLD, 1.7)
	var queue = Rect2(area.end.x + 8, y + 205, x + width - area.end.x - 8, 69)
	AT.labeled_button(g, "match", queue, "", true, true, 14)
	UI.icon(g, mode, queue.get_center() - Vector2(92, 0), AT.ICON_GOLD, 2.6)
	g._text(queue.position.x + 42, y + 234, queue.size.x - 64, "快速匹配", 20, AT.TITLE)
	g._text(queue.position.x + 42, y + 256, queue.size.x - 64, "林堡·竞技  ·  快速 7 回合", 14, AT.IVORY)
	var step = (width + 8) / 3
	AT.labeled_button(g, "create", Rect2(x, y + 282, step - 8, 60), "创建房间", false, true, 18)
	AT.labeled_button(g, "join", Rect2(x + step, y + 282, step - 8, 60), "多人大厅", false, true, 18)
	AT.labeled_button(g, "code", Rect2(x + step * 2, y + 282, step - 8, 60), "代号加入", false, true, 18)
	if not g.room.picker.is_empty():
		g.room._options(g)
