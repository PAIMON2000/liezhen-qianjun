extends RefCounted

# A-direction privacy/data sub-page. These labels and actions are required
# platform entry points; only their presentation lives here.

const AT = preload("res://src/ui_a_theme.gd")


static func draw(g, w: float, h: float, cloud_available: bool, armed: bool, message: String, cloud_paused := false, cloud_armed := false, account_open := false) -> void:
	if not AT.mist(g) and g.game.phase not in ["battle", "deploy"]: g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, w, h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	var x = w / 2 - 240
	var y = h / 2 - 173
	var panel = Rect2(x, y, 480, 346)
	if AT.mist(g): AT.hanging(g,Rect2(x-20,y-27,520,380))
	else: AT.chamfer(g, panel, 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	AT.tc(g, w / 2, y + 30, "隐私与数据", 20, AT.TITLE, true)
	AT.labeled_button(g, "data_back", Rect2(w / 2 - 91, h / 2 + 108, 182, 46), "返回", false, true, 15)
	AT.tc(g, w / 2, y + 57, "清除后无法恢复，请谨慎操作", 11, AT.MUTED)
	var cloud_label = "恢复云端同步" if cloud_paused else "清除云端存档"
	var cloud_desc = "恢复自动云同步（保留本机）" if cloud_paused else "删除云端存档并暂停同步"
	var rows_desc := [
		[Rect2(x + 18, y + 60, 188, 44), "data_cloud", cloud_label, cloud_paused, cloud_available, cloud_desc],
		[Rect2(x + 18, y + 105, 188, 44), "data_local", "清除本机数据", false, true, "设置、教学、战役、回放与战绩"],
		[Rect2(x + 18, y + 150, 188, 44), "data_privacy", "查看隐私政策", false, true, "数据清单与删除说明"],
		[Rect2(x + 18, y + 195, 188, 44), "data_account", "注销账号", false, true, "查看平台注销方法与说明"]]
	for item in rows_desc:
		var row: Rect2 = item[0]
		AT.labeled_button(g, str(item[1]), row, str(item[2]), bool(item[3]), bool(item[4]), 14)
		g.renderer.text(g, x + 222, row.get_center().y + 4, 240, str(item[5]), 11, AT.MUTED, g.font, HORIZONTAL_ALIGNMENT_LEFT)
	if armed:
		AT.tc(g, w / 2, y + 253, "再次点击「清除本机数据」确认，清除后无法恢复", 11, AT.TITLE)
	elif cloud_armed and not cloud_paused:
		AT.tc(g, w / 2, y + 253, "再次点击「清除云端存档」确认删除并暂停同步", 11, AT.TITLE)
	elif message != "":
		AT.tc(g, w / 2, y + 253, message, 11, AT.TITLE if message.contains("已") else AT.MUTED)
	AT.tc(g, w / 2, y + 276, "请联系当前版本的发布者", 10, AT.MUTED)
	if account_open:
		g.buttons.clear()
		g.draw_rect(Rect2(0, 0, w, h), Color(3/255.0, 11/255.0, 18/255.0, 0.90))
		var card = Rect2(x + 14, y + 46, 452, 274)
		AT.chamfer(g, card, 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.96), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
		var ix = card.position.x
		var iy = card.position.y
		AT.tc(g, card.get_center().x, iy + 30, "注销平台账号", 19, AT.TITLE, true)
		AT.tc(g, card.get_center().x, iy + 56, "账号注销不可恢复，请谨慎操作", 12, Color("ee8170"))
		g.renderer.text(g, ix + 20, iy + 86, card.size.x - 40, "1. 在平台应用内由账号本人验证身份并操作注销", 12, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_LEFT)
		g.renderer.text(g, ix + 20, iy + 108, card.size.x - 40, "2. 向当前发布者确认云端存档与举报记录清理情况", 12, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_LEFT)
		g.renderer.text(g, ix + 20, iy + 130, card.size.x - 40, "3. 关联数据清理或删榜需求请联系：", 12, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_LEFT)
		AT.tc(g, card.get_center().x, iy + 158, "请联系当前版本的发布者", 14, AT.EASY)
		AT.tc(g, card.get_center().x, iy + 180, "数据查询、更正与删除请以发布者的说明为准", 11, AT.MUTED)
		AT.labeled_button(g, "account_close", Rect2(ix + 24, iy + 200, 188, 44), "返回", false, true, 14)
		AT.labeled_button(g, "account_policy", Rect2(ix + 240, iy + 200, 188, 44), "查看隐私政策", false, true, 14)
