extends RefCounted

# A-direction settings overlay. The toggles still read the live sound model
# and use the exact same keys as pixel_ui.settings, so input handling and
# persistence are untouched.

const AT = preload("res://src/ui_a_theme.gd")


static func draw(g, sound, can_replay_lesson := false) -> void:
	if not AT.mist(g) and g.game.phase not in ["battle", "deploy"]: g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.38 if g.game.phase in ["battle","deploy"] else 0.72))
	var ox: float = (g.w - 640.0) * 0.5
	var card := Rect2(110 + ox, 4, 420, 336)
	if AT.mist(g): AT.hanging(g,Rect2(90+ox,-10,460,369))
	else: AT.chamfer(g, card, 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	AT.tc(g, 320 + ox, 30, "战斗设置" if g.game.phase == "battle" else "游戏设置", 20, AT.TITLE, true)
	AT.ornament(g, 320 + ox, 41, 230, Color(199/255.0, 162/255.0, 98/255.0, 0.55))

	var rows := [
		["cinematic", "单机关键时刻特写", sound.cinematic, "已开启" if sound.cinematic else "已关闭"],
		["sound", "游戏声音", not sound.muted, "已静音" if sound.muted else "已开启"],
		["music", "背景音乐", sound.music_enabled, "已开启" if sound.music_enabled else "已关闭"],
		["effects", "游戏音效", sound.effects_enabled, "已开启" if sound.effects_enabled else "已关闭"]]
	var inner_x := 128 + ox
	var inner_w := 384.0
	var switch_x := inner_x + inner_w - 56.0
	var status_x := inner_x + inner_w - 150.0
	for i in rows.size():
		var item: Array = rows[i]
		var row := Rect2(inner_x, 56 + i * 45, inner_w, AT.TOUCH_HEIGHT)
		g.buttons[item[0]] = row
		var down: bool = g.pressed_key == item[0] and not g.moved
		if AT.mist(g):
			AT.Art.rule(g,row.position.x,row.end.y-1,row.size.x)
			if down: AT.Art.ember(g,row.grow(-1))
		else: AT.chamfer(g, row, 5.0, Color(8/255.0, 24/255.0, 38/255.0, 0.84) if down or i % 2 == 0 else Color(5/255.0, 15/255.0, 25/255.0, 0.68), AT.CARD_BORDER if down else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		AT.tl(g, row.position.x + 12, row.get_center().y + 15 * 0.34, str(item[1]), 15, AT.IVORY, 214)
		AT.right_text(g, status_x + 80, row.get_center().y + 11 * 0.34, str(item[3]), 11, AT.GOOD if item[2] else AT.MUTED)
		var sw := Rect2(switch_x, row.get_center().y - 10, 44, 20)
		if AT.mist(g):
			AT.ui_icon(g,("sound" if item[2] else "mute") if i>0 else ("play" if item[2] else "pause"),sw.get_center(),20,AT.IVORY)
			continue
		AT.chamfer(g, sw, 4.0, Color(8/255.0, 24/255.0, 38/255.0, 0.86), AT.CARD_BORDER if item[2] else AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		var knob := Rect2(sw.end.x - 19 if item[2] else sw.position.x + 4, sw.position.y + 4, 15, 12)
		AT.chamfer(g, knob, 2.5, AT.ICON_GOLD if item[2] else Color("857b6c"), Color.TRANSPARENT)

	var link_y := 240.0
	var link_w := 121.0
	var keys := ["settings_privacy", "settings_data", "settings_licenses"]
	var names := ["隐私政策", "数据与注销", "制作名单"]
	for i in 3:
		AT.labeled_button(g, keys[i], Rect2(inner_x + i * (link_w + 10.0), link_y, link_w, AT.TOUCH_HEIGHT), names[i], false, true, 14)
	var done := Rect2(inner_x, 289, inner_w, AT.TOUCH_HEIGHT)
	if can_replay_lesson:
		var bottom_w := 186.0
		AT.labeled_button(g, "lesson_replay", Rect2(inner_x, 289, bottom_w, AT.TOUCH_HEIGHT), "重练教学", false, true, 15)
		done = Rect2(inner_x + 198, 289, 186, AT.TOUCH_HEIGHT)
	AT.labeled_button(g, "settings_close", done, "完成", true, true, 15)
	AT.tc(g, 320 + ox, 352, "适龄提示 12+", 10, AT.MUTED)
