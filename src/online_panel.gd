extends RefCounted

const AT = preload("res://src/ui_a_theme.gd")

const REASONS = ["cheating", "stalling", "abuse", "other"]
const LABELS = ["疑似作弊", "恶意拖延", "不当言行", "其他问题"]
var opened := false
var selected := -1
var sending := false
var completed := false
var has_receipt := false
var message := ""


func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size)

func blocks(g) -> bool:
	return opened or g.duel.reconnecting != "" or g.duel.failed != ""

func button(g, area: Rect2) -> void:
	_a_button(g, "report", area, "查看举报" if completed else "举报对手", false, true, 14)

func _can_report(g) -> bool:
	return g.home.mode != "lan" or (g.link != null and g.link.lanReportsEnabled())

func handle(g, key: String) -> bool:
	if key == "report":
		opened = true
	elif not opened:
		return false
	elif key == "report_back":
		opened = false
	elif not sending and not completed and _can_report(g):
		if key.begins_with("reason_"):
			selected = REASONS.find(key.trim_prefix("reason_"))
			message = ""
		elif key == "report_send" and selected >= 0:
			var duel = g.duel
			var model = duel.battle
			var summary = JSON.stringify({"tick": model.tick, "phase": model.phase,
				"factions": model.factions, "digest": duel.report, "error": duel.failed.left(48)})
			sending = true
			has_receipt = false
			message = "正在提交…"
			g.link.report(REASONS[selected], model.round_no, summary)
	g._cancel_gesture()
	return true

func result(event: Dictionary) -> void:
	sending = false
	has_receipt = event.get("manual", false)
	completed = event.ok or has_receipt
	message = event.text.left(46)

func draw(g) -> void:
	g.buttons.clear()
	g.flags.clear()
	g.locators.clear()
	g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	var cx = g.w / 2
	var cy = g.h / 2
	if not opened:
		AT.chamfer(g, Rect2(cx - 208, cy - 74, 416, 164), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
		g._text(cx - 182, cy - 47, 364, "正在恢复对局", 21, g.GOLD)
		g._text(cx - 191, cy - 14, 382, g.duel.reconnecting, 15)
		g._text(cx - 191, cy + 14, 382, "请保留当前页面，最多等待 45 秒", 14, g.DIM)
		_a_button(g, "leave", Rect2(cx - 89, cy + 30, 178, 46), "退出联机")
		return
	var x = cx - 215
	var y = cy - 154
	AT.chamfer(g, Rect2(x - 6, y - 8, 442, 306), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	g._text(x + 12, y + 35, 406, "举报对手", 21, g.GOLD)
	var note = "附上本局房间、双方编号与战况，不会暂停对局"
	g._text(x + 12, y + 62, 406, note, 14, g.DIM)
	var enabled := _can_report(g)
	for i in REASONS.size():
		var box = Rect2(x + 18 + i % 2 * 201, y + 77 + (i / 2) * 49, 193, 44)
		_a_button(g, "reason_" + REASONS[i], box, LABELS[i], selected == i, enabled and not sending and not completed)
	var notice = "未确认提交时，尝试在本机保留最近 8 条凭证并复制"
	var contact = "请联系当前版本的发布者，可在设置中清理本机记录"
	if g.home.mode == "lan":
		notice = "自测模式下，举报记录将保存在房主设备" if enabled else "房主未开启举报接收"
		contact = "请联系房主删除记录" if enabled else "如有问题，请直接联系房主"
	g._text(x + 12, y + 186, 406, notice, 13, g.GOLD)
	g._text(x + 12, y + 204, 406, contact, 12, g.DIM)
	var hint = "请选择一项原因，每局可举报一次" if enabled else "本局无法提交举报"
	if message != "": hint = message
	g._text(x + 12, y + 226, 406, hint, 14, g.GREEN if completed and not has_receipt else g.GOLD)
	_a_button(g, "report_back", Rect2(x + 18, y + 240, 193, 46), "返回", completed)
	_a_button(g, "report_send", Rect2(x + 219, y + 240, 193, 46), "确认举报", true,
		enabled and selected >= 0 and not sending and not completed)
