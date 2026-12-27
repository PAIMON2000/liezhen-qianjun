extends RefCounted

static func _add(candidates: Array, score: float, text: String) -> void:
	candidates.append({"score":score, "text":text})

static func lines(game, me: int = 0) -> Array[String]:
	var out: Array[String] = []
	if game.sim == null:
		return out
	var candidates: Array = []
	var shield_damage := {}
	var brace_damage := {}
	var best_overkill = null
	var best_window = null
	for f in game.fighters:
		if f.side != me or f.has("special"):
			continue
		var c = f.company
		var s: Dictionary = game.sim.review_stats[f.unit]
		brace_damage[c.name] = brace_damage.get(c.name, 0.0) + s.brace_damage
		shield_damage[c.name] = shield_damage.get(c.name, 0.0) + s.blocked_damage
		var raw: float = s.damage_dealt + s.overkill
		if raw >= 100.0 and s.overkill / raw >= 0.16 and (best_overkill == null or s.overkill > best_overkill[0].overkill):
			best_overkill = [s, c.name]
		var opening_rounds := float(s.precontact_shots) / maxf(1.0, float(c.total))
		if c.ranged and game.sim.contact >= 0 and opening_rounds >= 2.0 and (best_window == null or opening_rounds > best_window[0]):
			best_window = [opening_rounds, c.name]
	# Show only an observed combination, never infer a rear strike from arrival.
	var trace = game.sim.timeline
	var has_guard := false
	for f in game.fighters:
		if f.side == me and f.company.kind == "guard":
			has_guard = true
			break
	for cut in trace.cuts:
		if not has_guard: break
		if int(cut.rider >= game.sim.split) != me: continue
		var rear := false
		for hit in trace.rears:
			if hit.rider == cut.rider and hit.target == cut.bow and hit.tick == cut.tick:
				rear = true
				break
		var verb := "背冲敌弓" if rear else "切到敌弓"
		var line := "%.1f秒%s · 当时仍在交战的盾兵%d人" % [
			float(cut.tick) / game.sim.hz, verb, cut.active]
		out.append(line)
		break
	for unit_name in brace_damage:
		var damage: float = brace_damage[unit_name]
		if damage >= 40.0:
			_add(candidates, 100.0 + damage, "%s架枪反击共造成 %d 伤害，侧后方仍需保护。" % [unit_name, roundi(damage)])
	for unit_name in shield_damage:
		var damage: float = shield_damage[unit_name]
		if damage >= 80.0:
			_add(candidates, 80.0 + damage, "%s合计格挡约 %d 箭伤，侧射或直射会降低格挡收益。" % [unit_name, roundi(damage)])
	if best_overkill != null:
		var s: Dictionary = best_overkill[0]
		var share: float = s.overkill / (s.damage_dealt + s.overkill)
		_add(candidates, 70.0 + share * 100.0, "%s：过量伤害 %d（%d%%）；高单发在低生命目标上浪费较多。" % [best_overkill[1], roundi(s.overkill), roundi(share * 100.0)])
	if best_window != null:
		_add(candidates, 65.0 + best_window[0], "%s：首次近战前约出手 %.1f 轮；后排距离换来了输出窗口。" % [best_window[1], best_window[0]])
	candidates.sort_custom(func(a, b): return a.score > b.score if a.score != b.score else a.text < b.text)
	for i in mini(2 - out.size(), candidates.size()):
		out.append(candidates[i].text)
	if out.is_empty():
		var alive := [0, 0]
		for f in game.fighters:
			if not f.has("special") and f.company.alive > 0:
				alive[f.side] += 1
		out.append("本回合存活  ·  我方 %d 队，敌方 %d 队" % [alive[me], alive[1 - me]])
	return out
