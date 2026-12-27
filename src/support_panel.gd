extends RefCounted

# Set to true and rebuild after platform approves rewarded video.
const ENABLED = false

signal changed

const UI = preload("res://src/pixel_ui.gd")
const Storage = preload("res://src/local_record.gd")
const AT = preload("res://src/ui_a_theme.gd")
const FIRST_PLAY_MS = 60000

var stars := 0
var pending := false
var _store: Storage
var _bridge
var _callback
var _state := ""
var _ready_at := 0
var _seconds := 0

func _init(path: String, returning_player: bool) -> void:
	_store = Storage.new(path)
	var count = _store.read_data().get("stars", 0)
	if Storage.whole(count, 0, 2147483647):
		stars = int(count)
	if not returning_player and stars == 0:
		_ready_at = Time.get_ticks_msec() + FIRST_PLAY_MS
	if OS.has_feature("web"):
		_bridge = JavaScriptBridge.get_interface("LzqjSupport")
		_callback = JavaScriptBridge.create_callback(_finish)

func open(played_round: bool) -> void:
	if not _bridge or not _bridge.available():
		_state = "offline"
	elif not played_round and stars == 0:
		_state = "first"
	else:
		_state = "waiting"
		tick()

func tick() -> void:
	if _state != "waiting":
		return
	var left := ceili((_ready_at - Time.get_ticks_msec()) / 1000.0)
	if left <= 0:
		_state = "ready"
	elif left == _seconds:
		return
	_seconds = left
	changed.emit()

func watch() -> void:
	if pending or _state != "ready":
		return
	pending = _bridge.show(_callback) == true
	_state = "loading" if pending else "failed"

func try_close() -> bool:
	# Only a pending load can be cancelled. platform owns the video once shown.
	if pending and not _bridge.cancel():
		return false
	pending = false
	_state = ""
	return true

func _finish(args: Array) -> void:
	if not pending:
		return
	pending = false
	_state = "failed"
	if args == ["earned"]:
		stars += 1
		_state = "earned" if _store.write_data({"stars": stars}) else "unsaved"
	elif args == ["skipped"]:
		_state = "skipped"
	changed.emit()

# Keep the total in the collection. Only the first five decorate the title.
func draw_stars(g, center: Vector2) -> void:
	if stars == 0:
		UI.divider(g, center, 103)
		return
	var count := mini(5, stars)
	for side in [-1, 1]:
		g.draw_line(center + Vector2(side * (count * 10 + 5), 0), center + Vector2(side * 103, 0), UI.EDGE)
	for i in count:
		var at := center + Vector2((i - (count - 1) * 0.5) * 20, 0)
		UI.icon(g, "star", at + Vector2(0, 2), UI.INK, 1.4)
		UI.icon(g, "star", at, UI.GOLD, 1.4)

func draw(g) -> void:
	g.buttons.clear()
	g.renderer.page_ground(g)
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	var cx = g.w / 2
	var y = g.h / 2 - 127
	AT.chamfer(g, Rect2(cx - 228, y - 14, 456, 260), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	UI.icon(g, "heart", Vector2(cx - 45, y + 32), g.RED, 2)
	g._text(cx - 26, y + 40, 80, "支持我", 22, g.GOLD)
	AT.ornament(g, cx, y + 55, 270, Color(199/255.0, 162/255.0, 98/255.0, 0.55))
	UI.icon(g, "star", Vector2(cx - 53, y + 84), g.GOLD, 1.8)
	g._text(cx - 39, y + 90, 105, "纪念星 × %d" % stars, 17, g.GOLD)

	var message := "喜欢这款游戏，可以看一段广告支持我。"
	var note := "看完获得 1 颗纪念星，仅作装饰，不影响对战。"
	match _state:
		"offline":
			message = "谢谢你来玩《%s》！" % ProjectSettings.get_setting("application/config/name")
			note = "当前环境无法播放激励视频。"
		"first":
			message = "先玩一场会战吧！"
			note = "完成首次会战后，可以自愿看广告支持我。"
		"waiting":
			message = "感谢你的支持！"
			note = "%d 秒后可以自愿观看广告。" % _seconds
		"loading":
			message = "正在加载广告…"
			note = "加载期间可以取消。"
		"earned", "unsaved":
			message = "谢谢你的支持！获得 1 颗纪念星。"
			if _state == "unsaved":
				note = "本机保存失败，本次游戏中仍可查看。"
		"skipped":
			message = "广告已关闭，未获得纪念星。"
			note = "随时可以继续游戏。"
		"failed":
			message = "暂时没有可播放的广告。"
			note = "可以稍后再试，感谢你的支持！"
	g._text(cx - 190, y + 133, 380, message, 18)
	g._text(cx - 190, y + 163, 380, note, 15, g.DIM)
	if _state in ["ready", "waiting"]:
		AT.labeled_button(g, "support_close", Rect2(cx - 180, y + 186, 174, 48), "返回", false, true, 16)
		AT.labeled_button(g, "support_watch", Rect2(cx + 6, y + 186, 174, 48), "观看广告", true, _state == "ready", 16)
	else:
		AT.labeled_button(g, "support_close", Rect2(cx - 91, y + 186, 182, 48), "取消" if pending else "返回", true, true, 16)
