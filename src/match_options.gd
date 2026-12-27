extends RefCounted

const BotBrain = preload("res://src/bot_brain.gd")
const Storage = preload("res://src/local_record.gd")
const AT = preload("res://src/ui_a_theme.gd")
const PATH := "user://lzqj_match_options_v1.json"

# The local room has its own format. Network drafts keep the shared limits.
const AI_CLASSIC_ROUNDS := 15
const AI_CLASSIC_LIFE := 10
const AI_CLASSIC_GOLD := 550
const AI_QUICK_GOLD := 460
const QUICK_ROUNDS := 7
const QUICK_LIFE := 5

var quick := false
var difficulty := BotBrain.DEFAULT_LEVEL
var _tier := 1
var _opening_ids := {}
var _store := Storage.new("")
var _round := 0
var _opening_snapshot := {}
var _edits: Array[Dictionary] = []

func restore_opening(model, index: Variant) -> void:
	_opening_snapshot.clear()
	if Storage.whole(index, 0, model.openings(0).size() - 1):
		_opening_snapshot = {"model_id": model.get_instance_id(), "index": int(index), "defer_tip": false}

func capture_edit(g, label: String) -> Dictionary:
	var model = g.game
	if not standard_ai(g) or model.phase != "deploy": return {}
	return {"model_id": model.get_instance_id(), "round": model.round_no, "label": label,
		"tier": model.tiers[0], "policy": model.policy[0], "gold": model.gold[0],
		"army": model.armies[0].duplicate(true), "anchors": model.formation_anchors.duplicate()}

func clear_edits() -> void:
	_edits.clear()

func record_edit(g, before: Dictionary) -> void:
	if before.is_empty() or before.army == g.game.armies[0]: return
	before["after"] = g.game.armies[0].duplicate(true)
	before["balance"] = g.game.gold[0]
	_edits.append(before)
	if _edits.size() > 100: _edits.pop_front()

func recent_edit(model) -> Dictionary:
	if _edits.is_empty() or model.phase != "deploy": return {}
	var edit: Dictionary = _edits.back()
	if edit.model_id != model.get_instance_id() or edit.round != model.round_no \
		or edit.tier != model.tiers[0] or edit.policy != model.policy[0] \
		or edit.balance != model.gold[0] or edit.after != model.armies[0]: return {}
	return edit

func undo_edit(g) -> void:
	if not standard_ai(g) or g.preview != g.NO_CELL or g.dialog != "" or g.policies.editing: return
	var edit := recent_edit(g.game)
	if edit.is_empty(): return
	_edits.pop_back()
	g.game.armies[0].assign(edit.army)
	g.game.formation_anchors = edit.anchors
	g.game.gold[0] = edit.gold
	g._clear_selection()
	g.sound.play_effect("coin" if edit.gold > edit.balance else "back")
	g._notify("已撤销" + edit.label)

func can_recruit(model, side: int) -> bool:
	if model.armies[side].size() >= model.company_limit(side): return false
	for kind in model.recruits(side):
		if model.unlocked(side, kind) and model.price(side, kind) <= model.gold[side]: return true
	return false

func direct_recruit(g) -> bool:
	return g.renderer.has_method("compact_draft") and g.renderer.compact_draft(g)

func recruit_action(g) -> String:
	return "点兵牌招募，或拖入阵地" if direct_recruit(g) else "点兵牌，再点我方空地预览"

func draft_tip(model, direct := false) -> String:
	if can_recruit(model, 0):
		return "点兵牌招募，拖兵牌定点，拖部队移位" if direct else "点兵牌再点空地预览，拖到己方空地松手招募"
	if model.armies[0].size() >= model.company_limit(0):
		return "军团已满编 %d/%d，可调整阵型" % [model.armies[0].size(), model.company_limit(0)]
	var cheapest := -1
	for kind in model.recruits(0):
		if not model.unlocked(0, kind): continue
		var price: int = model.price(0, kind)
		if cheapest < 0 or price < cheapest: cheapest = price
	var reason := "暂无可招募部队" if cheapest < 0 else "最低 %d 金，还差 %d 金" % [cheapest, maxi(0, cheapest - model.gold[0])]
	if model.can_upgrade(0): return reason + " · 可先动员解锁"
	if model.round_no == model.cfg.rounds: return reason + " · 末轮余金不再使用"
	return "%s · %d 金可留至下回合" % [reason, model.gold[0]]


func choose_ai_opening(model, index: int) -> bool:
	var budget: int = model.gold[0]
	var first_id: int = model.next_id
	if not model.choose_opening(index, 0): return false
	_opening_snapshot = {
		"model_id": model.get_instance_id(), "index": index, "budget": budget, "first_id": first_id,
		"defer_tip": not can_recruit(model, 0), "remaining": model.gold[0], "tier": model.tiers[0], "army": model.armies[0].duplicate(true)
	}
	return true

func needs_recruit_tip(model) -> bool:
	return model.round_no == 2 and previous_opening(model) >= 0 and _opening_snapshot.defer_tip and can_recruit(model, 0)

func previous_opening(model) -> int:
	if _opening_snapshot.get("model_id", 0) != model.get_instance_id(): return -1
	return _opening_snapshot.index

func can_reselect(model) -> bool:
	var s := _opening_snapshot
	return model.phase == "deploy" and model.round_no == 1 and s.has("army") \
		and s.model_id == model.get_instance_id() and model.gold[0] == s.remaining \
		and model.tiers[0] == s.tier and model.armies[0] == s.army and model.armies[1].is_empty()

func reselect(model) -> bool:
	if not can_reselect(model): return false
	model.armies[0].clear()
	model.formation_anchors.clear()
	clear_edits()
	model.next_id = _opening_snapshot.first_id
	model.gold[0] = _opening_snapshot.budget
	model.phase = "opening"
	_opening_snapshot.clear()
	return true

func setup(live: bool, path: String = PATH) -> void:
	_store = Storage.new(path if live else "")
	var saved: Variant = _store.read_data().get("difficulty", BotBrain.DEFAULT_LEVEL)
	if BotBrain.valid_level(saved):
		difficulty = int(saved)

func choose_difficulty(g, level: int) -> void:
	if not BotBrain.valid_level(level):
		return
	difficulty = level
	g.game.ai_difficulty = level
	_store.write_data({"difficulty": difficulty})

static func configure(model, short_game: bool) -> void:
	if short_game:
		model.cfg.rounds = QUICK_ROUNDS
		model.cfg.initial_gold = AI_QUICK_GOLD
		model.gold = [model.cfg.initial_gold, model.cfg.initial_gold]
	model.cfg.life = QUICK_LIFE if short_game else AI_CLASSIC_LIFE
	model.life = [model.cfg.life, model.cfg.life]

static func configure_ai(model, short_game: bool, level: int = BotBrain.DEFAULT_LEVEL) -> void:
	model.use_deployment_layout(model.CURRENT_LAYOUT)
	model.cfg.rounds = QUICK_ROUNDS if short_game else AI_CLASSIC_ROUNDS
	model.cfg.life = QUICK_LIFE if short_game else AI_CLASSIC_LIFE
	model.cfg.initial_gold = AI_QUICK_GOLD if short_game else AI_CLASSIC_GOLD
	model.gold = [model.cfg.initial_gold, model.cfg.initial_gold]
	model.life = [model.cfg.life, model.cfg.life]
	model.ai_difficulty = clampi(level, 1, BotBrain.MAX_LEVEL)

func choose(g, short_game: bool) -> void:
	if quick == short_game:
		return
	quick = short_game
	var fresh = g.Model.new(-1, true)
	fresh.features = g.game.features
	fresh.factions = g.pixels.factions.duplicate()
	configure_ai(fresh, quick, difficulty)
	g.game = fresh

# The three companies supplied by an opening don't count as extra purchases.
# Repositioning them still leaves the entire initial budget intact.
func begin_draft(model, side: int = 0) -> void:
	clear_edits()
	_round = model.round_no
	_tier = model.tiers[side]
	_opening_ids.clear()
	for c in model.armies[side]:
		_opening_ids[c.id] = true

func warning(model, side: int = 0) -> String:
	if model.phase != "deploy" or _round != model.round_no or model.armies[side].is_empty():
		return ""
	if model.tiers[side] > _tier:
		return ""
	for c in model.armies[side]:
		if not _opening_ids.has(c.id):
			return ""
	var upgrade = model.can_upgrade(side)
	var recruit = can_recruit(model, side)
	var world: bool = model.get("realm") != null
	if upgrade:
		var target = model.TIER_NAMES[model.tiers[side] + 1]
		if recruit:
			return "本次会战尚未招募新兵，也未升本%s。" % target if world else "本回合尚未招募新兵，也未动员%s。" % target
		return "当前国库足够升本%s。" % target if world else "当前金币足够动员%s。" % target
	if recruit:
		return "本次会战尚未招募新兵，仍有可招募的兵种。" if world else "本回合尚未招募新兵，仍有可招募的兵种。"
	return ""

func standard_ai(g) -> bool:
	return not g.duel and not g.world and not g.flow.daily_active and not g.flow.replaying and not g.tutorial.lesson

func affordable_example(model, side: int) -> int:
	if not can_recruit(model, side): return -1
	for kind in model.recruits(side):
		if not model.unlocked(side, kind) or model.price(side, kind) > model.gold[side]: continue
		for y in model.GRID.y:
			for x in model.GRID.x:
				if model.placement_error(side, kind, Vector2i(x,y)) == "": return kind
	return -1

func prompt(g) -> void:
	g.buttons.clear()
	g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.82))
	var x = g.w / 2 - 216
	var y = g.h / 2 - 113
	var me: int = g._my_side()
	AT.chamfer(g, Rect2(x - 12, y - 18, 456, 250), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.94), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)
	var title := "还剩 %d 金" % g.game.gold[me]
	var title_w := AT.measure(g, title, 22)
	var total := 28.0 + title_w
	var title_x: float = (g.w - total) * 0.5
	g._coin(Vector2(title_x + 10, y + 24), 9)
	AT.tl(g, title_x + 28, y + 33, title, 22, Color("f2d8a0"), title_w + 8.0, true)
	AT.ornament(g, g.w / 2, y + 52, 200, Color(199/255.0, 162/255.0, 98/255.0, 0.55))
	g.renderer.text(g, x + 12, y + 89, 408, warning(g.game, me), 17, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_CENTER)
	var last = g.game.round_no == g.game.cfg.rounds
	var detail = "这是最后一回合，剩余金币将不再使用。" if last else "可以继续布阵，也可以把金币留到下一回合。"
	var example := affordable_example(g.game, me) if standard_ai(g) else -1
	var danger: bool = standard_ai(g) and not last and g.game.life[me] <= 1
	if example >= 0:
		detail = "可招%s（%d 金） · %s" % [g.game.unit(example).name, g.game.price(me,example), recruit_action(g)]
	if danger: detail = "仅剩 %d 生命，本轮若被淘汰，余金将无法使用。" % g.game.life[me]
	if g.world: detail = "可以补充兵力，也可以把金币留在国库。"
	if g.flow.daily_active: detail = "残局只有一回合，余款不会计入成绩。"
	g.renderer.text(g, x + 12, y + 121, 408, detail, 15, AT.MUTED, g.font, HORIZONTAL_ALIGNMENT_CENTER)
	var commit := "直接开战" if g.flow.daily_active or (last and not g.world) else "留金开战"
	if g.duel: commit = "确认锁定"
	elif standard_ai(g):
		commit = "仍然进场" if danger else ("直接进场" if last else "留金进场")
		g.renderer.text(g, x + 12, y + 144, 408, "进场后不能再招兵，可先下令再开战", 13, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_CENTER)
	for item in [["close", "继续布阵"], ["commit_draft", commit]]:
		var key: String = item[0]
		var area := Rect2(x + (18 if key == "close" else 220), y + 153, 194, 54)
		AT.labeled_button(g, key, area, str(item[1]), key == ("close" if danger or example >= 0 else "commit_draft"))
