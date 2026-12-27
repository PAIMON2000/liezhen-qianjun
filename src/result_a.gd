extends RefCounted

# A-direction result card for ordinary bot, daily, campaign and duel rounds.
# Replays keep their dedicated replay-end card and bar.

const AT = preload("res://src/ui_a_theme.gd")
const BattleReview = preload("res://src/battle_review.gd")


static func draw(g) -> void:
	if g.world:
		_draw_world(g)
		return
	if g.flow.daily_active:
		_draw_daily(g)
		return
	_draw_round(g)


static func verdict(model, me: int) -> String:
	if model.life[me] == 0: return "我方生命归零，对战结束"
	if model.life[1 - me] == 0: return "敌方生命归零，对战结束"
	if model.life[me] != model.life[1 - me]: return "回合打满，剩余生命高的一方获胜"
	if model.wins[me] != model.wins[1 - me]: return "剩余生命相同，胜场多的一方获胜"
	return "双方剩余生命与胜场均相同"

static func round_summary(model, me: int) -> String:
	var label := "第 %d 回合" % model.round_no
	if model.outcome < 0: return label + "平局，双方生命不变"
	var lost: int = 1 - model.outcome
	label += "取胜  ·  敌方" if model.outcome == me else "失利  ·  我方"
	if model.opening_life.size() != 2: return label + "受到 %d 点伤害" % model.damage
	return label + "生命 %d → %d" % [model.opening_life[lost], model.life[lost]]

static func _loss_notes(g, me: int) -> Array:
	var rows: Array = g.game.sim.company_stats()
	var worst := {}
	var lost := 0
	var enemy_lost := 0
	var count := 0
	var enemy_count := 0
	for row in rows:
		if row.is_misc: continue
		if row.side != me:
			enemy_count += row.total
			enemy_lost += row.lost
			continue
		count += row.total
		lost += row.lost
		if worst.is_empty() or row.lost > worst.lost or (row.lost == worst.lost and row.taken > worst.taken):
			worst = row
	var summary := "我方 %d 人减员 %d  ·  敌方 %d 人减员 %d" % [count,lost,enemy_count,enemy_lost]
	var notes := [summary]
	if not worst.is_empty() and worst.lost > 0:
		var source := "，主要承伤来自%s" % worst.threat if worst.threat != "" else ""
		notes.append("%s减员 %d/%d%s" % [worst.name,worst.lost,worst.total,source])
	if g.game.gold[me] > 0 and g.options.can_recruit(g.game,me):
		notes[0] += "  ·  未用 %d 金" % g.game.gold[me]
	return notes

static func _draw_round(g) -> void:
	var ox: float = (g.w - 640.0) * 0.5
	_backdrop(g)
	AT.header(g, "会战结算", "menu", "菜单", ["battle_stats", "report"] if g.duel else ["battle_stats"])

	var cx: float = 320.0 + ox
	_summary(g,ox)

	var moment: String = g.effects.peak_text
	if g.game.sim.result == g.game.sim.STALEMATE:
		moment = "双方长期无法接战，按剩余战力结算"
	if moment == "":
		moment = "战斗时长  %.1f 秒" % (float(g.game.tick) / g.game.HZ)
	g.renderer.text(g, 100 + ox, 79, 440, moment, 12, Color("dfcfb5"), g.font, HORIZONTAL_ALIGNMENT_CENTER)

	var me: int = g.duel.seat if g.duel else 0
	var winner: int = g.game.match_winner if g.game.match_over else g.game.outcome
	var title := "平局" if winner < 0 else ("我方胜利" if winner == me else "敌方胜利")
	var final_ai: bool = g.game.match_over and g.options.standard_ai(g)
	if final_ai:
		title = "整局平局" if winner < 0 else ("整局胜利" if winner == me else "整局落败")
	for side in 2:
		var away: bool = side == 1 and int(g.pixels.factions[0]) == int(g.pixels.factions[1])
		AT.banner(g, int(g.pixels.factions[side]), cx - 74 if side == 0 else cx + 74, 78, 30, away)
	AT.tc(g, cx, 96, "对战结束" if g.game.match_over else preload("res://src/round_type.gd").title(g.game.round_no)+"结束", 11, Color("bdab8e"))
	AT.tc(g, cx, 123, title, 26, Color("f2d8a0"), true)
	AT.ornament(g, cx, 133, 238, Color(199/255.0, 162/255.0, 98/255.0, 0.55))

	AT.tc(g, cx - 99, 151, "我方", 9, Color("a99a83"))
	AT.tc(g, cx - 99, 169, "生命 %d · %d 胜" % [g.game.life[me], g.game.wins[me]], 15, g.pixels.inks[me])
	AT.tc(g, cx + 99, 151, "敌方", 9, Color("a99a83"))
	AT.tc(g, cx + 99, 169, "生命 %d · %d 胜" % [g.game.life[1 - me], g.game.wins[1 - me]], 15, g.pixels.inks[1 - me])
	g.draw_line(Vector2(cx - 199, 179), Vector2(cx + 199, 179), Color(177/255.0, 146/255.0, 92/255.0, 0.20), 1.0)

	var review: Array = [] if g.duel else BattleReview.lines(g.game, me)
	if g.options.standard_ai(g) and g.game.outcome == 1 - me:
		review = _loss_notes(g, me)
	if final_ai:
		AT.tc(g, cx, 195, verdict(g.game, me), 13, Color("f0d39d"))
		AT.tc(g, cx, 214, round_summary(g.game, me), 13, AT.IVORY)
	elif g.game.outcome < 0:
		AT.tc(g, cx, 199 if review.is_empty() else 194, "本回合平局，双方生命不变", 12, Color("cfc2a7"))
	else:
		var survivors := PackedStringArray()
		for tier in range(1, g.TIERS.size()):
			if g.game.survivors_by_tier.has(tier):
				survivors.append("%s × %d" % [g.TIERS[tier], g.game.survivors_by_tier[tier]])
		var victor := "我方" if g.game.outcome == me else "敌方"
		var loser := "敌方" if g.game.outcome == me else "我方"
		var remaining := "%s余兵    %s" % [victor, "  +  ".join(survivors)]
		var damage := "%s失去 %d 命" % [loser, g.game.damage]
		if review.is_empty():
			AT.tc(g, cx, 194, remaining, 11, Color("bdab8e"))
			AT.tc(g, cx, 212, damage, 12, Color("f0d39d"))
		else:
			g.renderer.text(g, cx - 214, 194, 428, remaining + "  ·  " + damage, 12, Color("f0d39d"), g.font, HORIZONTAL_ALIGNMENT_CENTER)
	if not final_ai and not review.is_empty():
		g.renderer.text(g, cx - 214, 214, 428, str(review[0]), 13, Color("a8d9c1"), g.font, HORIZONTAL_ALIGNMENT_CENTER)

	AT.ornament(g, cx, 224, 200, Color(199/255.0, 162/255.0, 98/255.0, 0.35))
	if g.duel:
		_button(g, "leave", Rect2(cx - 180, 230, 106, 44), "退出联机", false)
		var label := "返回主菜单" if g.duel.verified else "正在同步战果"
		_button(g, "leave_end", Rect2(cx - 66, 230, 250, 44), label, true, g.duel.verified)
	else:
		var if_review: bool = int(g.flow.result_index) >= 0
		_button(g, "confirm_home", Rect2(cx - 214, 231, 92, 44), "主菜单", false)
		_button(g, "restart_final", Rect2(cx - 116, 231, 96, 44), "调整阵容", false)
		_button(g, "review_round", Rect2(cx - 14, 231, 96, 44), "精彩回放", false, if_review)
		_button(g, "rematch_ai", Rect2(cx + 88, 231, 126, 44), "同配置再战" if g.options.previous_opening(g.game) >= 0 else "重选军团再战", true)

	var detail: String = g.effects.power_text(g)
	g.renderer.text(g, cx - 205, 286, 410, detail, 11, Color("a99a83"), g.font, HORIZONTAL_ALIGNMENT_CENTER)
	if g.duel:
		var status := "战果已核对" if g.duel.verified else "正在核对战果"
		g.renderer.text(g, cx - 205, 300, 410, status, 10, Color("a8d9c1") if g.duel.verified else Color("f0d39d"), g.font, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		var tip := "各队按存活比例折算兵价"
		if str(g.flow.unlocked) != "":
			tip = "新成就  ·  " + str(g.flow.unlocked)
		elif not g.archive.storage_ok():
			tip = "回放未能保存到本机"
		g.renderer.text(g, cx - 205, 300, 410, tip, 9, Color("a8d9c1") if (str(g.flow.unlocked) != "" or g.archive.storage_ok()) else Color("a99a83"), g.font, HORIZONTAL_ALIGNMENT_CENTER)
		if final_ai and not review.is_empty():
			if review.size() > 1:
				g.renderer.text(g, cx - 205, 340, 410, str(review[1]), 12, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_CENTER)
			g.renderer.text(g, cx - 205, 320, 410, str(review[0]), 13, Color("a8d9c1"), g.font, HORIZONTAL_ALIGNMENT_CENTER)
		elif review.size() > 1:
			g.renderer.text(g, cx - 205, 320, 410, str(review[1]), 11, Color("a99a83"), g.font, HORIZONTAL_ALIGNMENT_CENTER)


static func _button(g, key: String, area: Rect2, label: String, primary: bool, enabled := true) -> void:
	AT.labeled_button(g, key, area, label, primary, enabled, 15, true)


static func _summary(g, ox: float) -> void:
	if AT.mist(g):
		AT.hanging(g,Rect2(73+ox,36,494,326))
	else:
		AT.chamfer(g, Rect2(80 + ox, 48, 480, 300), 8.0, Color(5/255.0, 15/255.0, 25/255.0, 0.88), AT.CARD_BORDER, AT.BUTTON_HIGHLIGHT)


static func _backdrop(g) -> void:
	if AT.mist(g) and g.game.sim and g.game.phase == "result":
		var flags: bool = g.flags_visible
		g.flags_visible = false
		g._board()
		g.flags_visible = flags
		g.draw_rect(Rect2(0,0,g.w,g.h),Color("18132148"))
	else:
		AT.camp(g, 0.35)


static func _draw_daily(g) -> void:
	var ox: float = (g.w - 640.0) * 0.5
	var cx: float = 320.0 + ox
	_backdrop(g)
	AT.header(g, "每日残局", "daily_exit", "主菜单")
	_summary(g,ox)
	AT.tc(g, cx, 77, "每日残局  ·  " + str(g.daily.day_key), 10, Color("b2a187"))
	var winner: int = g.game.match_winner if g.game.match_over else g.game.outcome
	var title := "平局" if winner < 0 else ("我方胜利" if winner == 0 else "敌方胜利")
	for side in 2:
		var away: bool = side == 1 and int(g.pixels.factions[0]) == int(g.pixels.factions[1])
		AT.banner(g, int(g.pixels.factions[side]), cx - 74 if side == 0 else cx + 74, 78, 30, away)
	AT.tc(g, cx, 122, title, 26, Color("f2d8a0"), true)
	AT.ornament(g, cx, 133, 238, Color(199/255.0, 162/255.0, 98/255.0, 0.55))
	AT.tc(g, cx, 154, "歼敌 %d 分   ·   余兵 %d 分" % [g.daily.enemy_points, g.daily.survivor_points], 14, AT.IVORY)
	AT.tc(g, cx, 174, "基础 %d 分 × %d%%" % [g.daily.enemy_points + g.daily.survivor_points, g.daily.result_percent], 14, Color("bdab8e"))
	AT.tc(g, cx, 201, "本次 %d 分   ·   今日最佳 %d 分" % [g.daily.score, g.daily.best], 18, Color("a8d9c1"))
	if not g.daily.storage_ok():
		AT.tc(g, cx, 224, "存储不可用，成绩仅本次有效", 11, Color("ee8170"))
	elif g.daily.record:
		AT.tc(g, cx, 224, "刷新今日最佳", 11, Color("bdab8e"))
	_at_button(g, "daily_board", Rect2(cx - 196, 248, 110, 44), "排行榜", false)
	_at_button(g, "review_round", Rect2(cx - 75, 248, 122, 44), "精彩回放", false, int(g.flow.result_index) >= 0)
	_at_button(g, "daily_retry", Rect2(cx + 58, 248, 138, 44), "再次挑战", true)


static func _draw_world(g) -> void:
	var ox: float = (g.w - 640.0) * 0.5
	var cx: float = 320.0 + ox
	_backdrop(g)
	AT.tc(g, cx, 30, "会战结算", 18, AT.TITLE, true)
	_summary(g,ox)
	var r = g.world.r
	AT.tc(g, cx, 77, str(r.sites[r.dest][0]) + "会战", 11, Color("bdab8e"))
	var winner: int = g.game.match_winner if g.game.match_over else g.game.outcome
	var title := "平局" if winner < 0 else ("我方胜利" if winner == 0 else "敌方胜利")
	for side in 2:
		var away: bool = side == 1 and int(g.pixels.factions[0]) == int(g.pixels.factions[1])
		AT.banner(g, int(g.pixels.factions[side]), cx - 74 if side == 0 else cx + 74, 78, 30, away)
	AT.tc(g, cx, 122, title, 26, Color("f2d8a0"), true)
	AT.ornament(g, cx, 134, 238, Color(199/255.0, 162/255.0, 98/255.0, 0.55))
	var recap: String = "双方按实际存活队伍原地休整"
	var extra := ""
	if winner >= 0:
		var loser: int = r.enemy() if winner == 0 else r.player
		var side_text: String = "敌方" if winner == 0 else "我方"
		var site: int = r.source if r.owner[r.source] == loser else r.dest
		var states: Array = g.game.realm_result()
		var keep: int = int(states[1 if site == r.dest else 0].troops.size())
		if site == r.dest and r.owner.count(loser) == 1:
			recap = side_text + "最后一座城邦失守"
		else:
			var home: int = r.capitals[loser]
			if home == site and site == r.dest:
				for j in r.owner.size():
					if j != site and r.owner[j] == loser:
						home = j
						break
			recap = "%s损失 %d 队，%d 队撤回%s" % [side_text, r.army[site].size() - keep, keep, r.sites[home][0]]
			if loser == r.player and keep < r.army[site].size():
				extra = "战后可为伤兵补员 · 拒绝则带伤休整"
	g.renderer.text(g, cx - 210, 174, 420, recap, 14, AT.IVORY, g.font, HORIZONTAL_ALIGNMENT_CENTER)
	if extra != "":
		AT.tc(g, cx, 200, extra, 11, Color("f0d39d"))
	_at_button(g, "settle", Rect2(cx - 168, 246, 336, 44), "返回大地图", true)


static func _at_button(g, key: String, area: Rect2, label: String, primary: bool, enabled := true) -> void:
	AT.labeled_button(g, key, area, label, primary, enabled, 15, true)
