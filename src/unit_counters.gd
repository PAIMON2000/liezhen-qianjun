extends RefCounted

# Presentation-only role badges and post-battle summaries. Never feeds combat rules.

const MAX_BADGES := 3

static func _push(list: Array[String], value: String) -> void:
	if value != "" and value not in list and list.size() < MAX_BADGES:
		list.append(value)

static func badges(u: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var arch := str(u.get("type", u.get("id", "")))
	var special := str(u.get("special", ""))
	if special == "elephant":
		_push(out, "重甲")
		_push(out, "战象")
		return out
	if special == "saint":
		_push(out, "旗手")
		_push(out, "光环")
		return out
	if special == "mirage":
		_push(out, "幻阵")
		return out
	var shield := float(u.get("shield", 0.0))
	var arrow_shield := float(u.get("arrow_shield", shield))
	if shield > 0.0:
		_push(out, "挡箭" if arrow_shield >= 0.5 else "盾墙")
	if bool(u.get("brace", false)):
		_push(out, "反骑")
	match arch:
		"greatsword":
			_push(out, "横扫")
		"rider":
			_push(out, "冲锋")
		"archer":
			_push(out, "抛射")
		"musket":
			_push(out, "齐射")
		"crossbow", "burgher":
			_push(out, "贯穿" if int(u.get("pierce", 0)) > 0 else "直射")
		"catapult":
			_push(out, "对群")
		"cannon":
			_push(out, "贯穿")
		"reiter":
			_push(out, "撤射")
		_:
			if int(u.get("cleave", 0)) > 0:
				_push(out, "横扫")
			elif float(u.get("reach", 0)) > 26:
				_push(out, "远程")
			else:
				_push(out, "近战")
	if int(u.get("cleave", 0)) > 0:
		_push(out, "横扫")
	if float(u.get("splash", 0.0)) > 0.0:
		_push(out, "对群")
	if int(u.get("pierce", 0)) > 0:
		_push(out, "贯穿")
	if int(u.get("volley", 1)) > 1:
		_push(out, "齐射")
	if bool(u.get("skirmish", false)):
		_push(out, "撤射")
	if bool(u.get("stealth", false)):
		_push(out, "隐袭")
	if bool(u.get("iaido", false)):
		_push(out, "先手")
	if out.size() < 2 and not bool(u.get("brace", false)) and float(u.get("reach", 0)) > 26:
		_push(out, "远程")
	return out

static func strong_text(u: Dictionary) -> String:
	var arch := str(u.get("type", u.get("id", "")))
	if str(u.get("special", "")) == "elephant":
		return "步兵阵线"
	var parts: Array[String] = []
	if bool(u.get("brace", false)):
		parts.append("冲锋骑兵")
	if int(u.get("cleave", 0)) > 0 or float(u.get("splash", 0.0)) > 0.0:
		parts.append("密集阵型")
	if int(u.get("pierce", 0)) > 0:
		parts.append("密集队列")
	if float(u.get("arrow_shield", u.get("shield", 0.0))) >= 0.5:
		parts.append("正面箭雨")
	if arch == "rider":
		parts.append("侧后步兵")
	if parts.is_empty():
		var reach := float(u.get("reach", 0))
		if reach > 26:
			parts.append("无盾目标")
		else:
			parts.append("侧翼接敌")
	return "、".join(parts.slice(0, 2))

static func weak_text(u: Dictionary) -> String:
	var arch := str(u.get("type", u.get("id", "")))
	var special := str(u.get("special", ""))
	if special != "":
		return "集火与侧后"
	if float(u.get("shield", 0.0)) > 0.0:
		return "背冲与贯穿"
	if bool(u.get("brace", false)):
		return "抛射与侧后"
	if arch == "rider":
		return "正面架枪"
	var reach := float(u.get("reach", 0))
	if reach > 26 and arch != "catapult":
		return "骑兵近身"
	return "重盾正面"

static func profile(u: Dictionary) -> Dictionary:
	return {"badges": badges(u), "strong": strong_text(u), "weak": weak_text(u)}

# 纯展示口径检查用：给定兵种字段，返回一句诚实的“克制 / 弱点”说明。
static func hint_line(u: Dictionary) -> String:
	return "克制：%s   弱点：%s" % [strong_text(u), weak_text(u)]

static func rows_for_side(rows: Array, side: int, page: int, per_page: int, metric := "dealt") -> Dictionary:
	var items: Array = []
	for r in rows:
		if int(r.get("side", 0)) == side and not bool(r.get("is_misc", false)):
			items.append(r)
	for r in rows:
		if int(r.get("side", 0)) == side and bool(r.get("is_misc", false)) and float(r.get("dealt", 0)) >= 1.0:
			items.append(r)
	items.sort_custom(func(a, b):
		if bool(a.get("is_misc", false)) != bool(b.get("is_misc", false)):
			return not bool(a.get("is_misc", false))
		if int(a.get(metric, 0)) != int(b.get(metric, 0)):
			return int(a.get(metric, 0)) > int(b.get(metric, 0))
		if int(a.get("kills", 0)) != int(b.get("kills", 0)):
			return int(a.get("kills", 0)) > int(b.get("kills", 0))
		return int(a.get("index", 0)) < int(b.get("index", 0))
	)
	var size := maxi(1, per_page)
	var pages := maxi(1, ceili(float(items.size()) / size))
	var current := clampi(page, 0, pages - 1)
	return {"items": items.slice(current * size, mini(items.size(), (current + 1) * size)),
		"total": items.size(), "pages": pages, "page": current}

static func side_totals(rows: Array, side: int) -> Dictionary:
	var out := {"dealt": 0, "taken": 0, "kills": 0, "lost": 0, "left": 0, "ff": 0}
	for r in rows:
		if int(r.get("side", 0)) != side:
			continue
		out.dealt += int(r.get("dealt", 0))
		out.taken += int(r.get("taken", 0))
		out.kills += int(r.get("kills", 0))
		out.lost += int(r.get("lost", 0))
		out.left += int(r.get("left", 0))
		out.ff += int(r.get("ff", 0))
	return out

static func advice(rows: Array, my_side: int) -> Array[String]:
	var out: Array[String] = []
	var mvp := {}
	var worst := {}
	for r in rows:
		if int(r.get("side", 0)) != my_side or bool(r.get("is_misc", false)):
			continue
		if mvp.is_empty() or int(r.get("dealt", 0)) > int(mvp.get("dealt", 0)):
			mvp = r
		if int(r.get("lost", 0)) > 0 and (worst.is_empty() or int(r.get("taken", 0)) > int(worst.get("taken", 0))):
			worst = r
	if not mvp.is_empty():
		out.append("输出最高：%s（伤害 %d，歼敌 %d）" % [str(mvp.get("name", "")), int(mvp.get("dealt", 0)), int(mvp.get("kills", 0))])
	if not worst.is_empty() and str(worst.get("threat", "")) != "":
		out.append("承伤较高：「%s」承受 %d 伤害，主要来自「%s」" % [
			str(worst.get("name", "")), int(worst.get("taken", 0)), str(worst.get("threat", ""))])
	var totals := side_totals(rows, my_side)
	if int(totals.ff) >= 20:
		out.append("误伤友军 %d 点生命：注意直射遮挡与抛射落点" % int(totals.ff))
	return out
