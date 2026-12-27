extends RefCounted

const Pixels = preload("res://src/pixel_units.gd")
const Actors = preload("res://src/policy_actors.gd")
const Combat = preload("res://src/campaign_combat.gd")
const BattleRules = preload("res://src/campaign_battle_rules.gd")
const Sites = preload("res://src/policy_sites.gd")
const PolicyArt = preload("res://src/policy_art.gd")
const PolicyRules = preload("res://src/policy_combat.gd")
const Economy = preload("res://src/policy_economy.gd")
const PolicyBook = preload("res://src/policy_book.gd")
const Counters = preload("res://src/unit_counters.gd")
const UnitBehavior = preload("res://src/unit_behavior.gd")
const AT = preload("res://src/ui_a_theme.gd")
const CODE_KINDS = ["被动", "奇观", "经济", "战术"]
const COUNTERPART = {
	"guard":"militia", "militia":"guard", "blade":"greatsword", "greatsword":"blade",
	"pike":"halberd", "halberd":"pike", "landsknecht":"halberd", "archer":"burgher",
	"crossbow":"burgher", "burgher":"crossbow", "reiter":"rider", "rider":"reiter",
	"catapult":"cannon", "cannon":"catapult", "imperial":"guard"
}
# The side being edited owns the bright gold rim; the other side is only a
# comparison target, so its blue marker must stay dimmer than the selection.
const COMPARE_EDGE := Color(129/255.0, 205/255.0, 255/255.0, 0.42)
const COMPARE_INK := Color(129/255.0, 205/255.0, 255/255.0, 0.86)
const LABELS = ["单体生命","单次攻击","攻击间隔","攻击距离","移动速度","全队生命","部署占格","士气恢复","护甲","基础组织","重量"]
const SPECIAL_SKILLS = {
	"saint": ["金泉旗", "距旗手 180 以内的友军", "受到的伤害降低 15%。", "守护范围随旗手移动。", "旗手自身不享受这项减伤。"],
	"elephant": ["战象冲锋", "生命为披甲战象的 {elephant} 倍，攻击为 {elephant_power} 倍。", "快速移动时冲击半径 {trample_radius} 内的敌军。", "冲击伤害为基础攻击的 {trample_fraction}。", "同一目标每 {trample_seconds} 秒最多受一次冲击。"],
	"shadow": ["幻影卫士", "复制距标记最近的一队友军。", "此来源单体生命 {shadow}、攻击 {shadow_power}。", "分身保留原兵种的战斗方式。", "可与原队分开指挥。"],
	"mirage": ["海市蜃楼", "开战时生成三队幻象吸引敌军。", "此来源单体生命 {mirage_hp}，不能攻击。", "各自承伤，生命耗尽时单独消散。", "{mirage_seconds} 秒后剩余幻象消散。"]
}
const SITE_ORDER = ["victoria", "rhine", "north_sea", "zhendan", "pharaoh", "jade", "crowns", "holy_see"]
const SITE_DETAILS = {
	"victoria": ["箭塔齐射", "每秒射 4 箭，单支伤害 32", "射程 400，只打敌方士兵", "箭塔射击可被箭盾格挡", "投石或火炮可远程拆毁"],
	"rhine": ["车堡支援", "2 座车堡各每秒射 2 箭", "单支伤害 36.4，射程 300", "敌方士兵无法穿过车堡", "被毁车堡的阻挡同时消失"],
	"north_sea": ["渡鸦战旗", "周围 180 内友军不溃退", "光环以战旗位置为中心", "战旗被毁后光环失效", "战旗不反击，可远程拆毁"],
	"zhendan": ["铁壁城墙", "5 段 2×3 格城墙区域", "经过后 6 秒内减伤 25%", "同期间移速提高 20%", "单段被毁只失效该区域"],
	"pharaoh": ["方尖碑祝福", "开战后前 32 秒生效", "180 内每 8 秒恢复 3%", "不复活已倒下的士兵", "方尖碑被毁后停止治疗"],
	"jade": ["翡翠密林", "覆盖 4×6 格树林区域", "其中的己方部队获隐蔽", "敌军贴近或开火会揭露", "密林被毁后不再隐蔽"],
	"crowns": ["双子炮塔", "2 座小炮塔各每 4 秒 1 发", "单发伤害 50.4，射程 485", "炮弹不受普通箭盾格挡", "两座炮塔可分别被拆毁"],
	"holy_see": ["曦光庇护", "开战时神殿 180 内友军", "获得 15% 最大生命的护盾", "护盾优先吸收伤害", "神殿被毁清空剩余护盾"]
}
const PAGE_SIZE = 7
const SPECIAL_BY_FACTION = {"gaul":"saint", "peacock":"elephant", "fusang":"shadow", "sultanate":"mirage"}
var pair = []
var active = 0
var faction = 0
var rules = false
var sites_mode = false
var choosing = false
var page = 0
var rosters = []
var names = []
var inks = []
var taglines = []
var countries = {}
var extras := {}
var extra_by_key := {}
var match_sides = []
# Keyed by comparison column. A copy and its original share a roster ID.
var special_units := {}
var _skill_rules: Dictionary
var _special_rules: Dictionary
var _behavior_profiles: Dictionary
var _preview := Pixels.Frames.Preview.new()
var body_scale := 1.0

func _font_size(size: float) -> int:
	return maxi(1, roundi(size * body_scale))

func replay_attack() -> void:
	_preview.replay()

func preview_pose(slot: int = -1) -> int:
	return _preview.pose(slot)

func animate(delta: float) -> bool:
	return not rules and not choosing and not sites_mode and _preview.advance(delta)

func page_count() -> int:
	var count: int = rosters[faction].size()
	return ceili(float(count) / PAGE_SIZE) if count > PAGE_SIZE + 1 else 1

func turn_page(delta: int) -> bool:
	if rules or choosing or sites_mode:
		return false
	var target: int = page + delta
	if target < 0 or target >= page_count():
		return false
	page = target
	return true

func country(kind: int) -> int:
	return countries[kind]

func _load_rosters(model):
	_skill_rules = model.cfg.skill_rules
	_special_rules = model.cfg.special_units
	_behavior_profiles = model.cfg.behavior_profiles
	match_sides.clear()
	special_units.clear()
	extras.clear()
	extra_by_key.clear()
	active = 0
	rules = false
	sites_mode = false
	choosing = false
	countries.clear()
	rosters.clear()
	names.clear()
	inks.clear()
	taglines.clear()
	for i in model.cfg.factions.size():
		var entry = model.cfg.factions[i]
		rosters.append(entry.recruits)
		names.append(entry.get("name",Pixels.NAMES[i] if i < Pixels.NAMES.size() else entry.id))
		taglines.append(str(entry.get("tagline","")))
		var color = Pixels.HOME_INK[i] if i < Pixels.HOME_INK.size() else Color.from_hsv(fmod(i*0.618,1.0),0.42,1.0)
		inks.append(Color.from_string(entry.get("ink",""),color))
		for recruit in entry.recruits:
			countries[recruit] = i
	for i in model.cfg.factions.size():
		var fid: String = model.cfg.factions[i].id
		var list: Array = []
		if SPECIAL_BY_FACTION.has(fid) and not rosters[i].is_empty():
			var sid: String = SPECIAL_BY_FACTION[fid]
			var su := _special_unit_template(model, i, sid)
			list.append({"type":"special", "key":"book_special_" + sid, "kind":su.get("base_kind", rosters[i][0]),
				"name":su.name, "entry_id":"special:" + sid, "nation":i, "stats":su})
		if PolicyRules.STRUCTURE_HP.has(fid) and Economy.SITES.has(fid) and not rosters[i].is_empty():
			var su_site := _site_template(i, fid)
			list.append({"type":"site", "key":"book_site_" + fid, "kind":rosters[i][0],
				"name":su_site.name, "entry_id":"site:" + fid, "nation":i, "stats":su_site})
		extras[i] = list
		for item in list:
			extra_by_key[item.key] = item

func _special_unit_template(model, f: int, special_id: String) -> Dictionary:
	var base_kind: int = rosters[f][0]
	match special_id:
		"elephant":
			base_kind = rosters[f].back()
		"shadow":
			for k in rosters[f]:
				if not Economy.mounted(model.cfg, model.unit(k)):
					base_kind = k
					break
	var u: Dictionary = model.unit(base_kind).duplicate(true)
	u["base_kind"] = base_kind
	u["special"] = special_id
	u["nation"] = f
	u["entry_id"] = "special:" + special_id
	BattleRules.apply_special(model.cfg, u, special_id)
	if special_id in ["saint", "elephant"]:
		u.cells = Economy.SITES[model.cfg.factions[f].id][1]
	return u

func _site_template(f: int, key: String) -> Dictionary:
	var spec: Array = Economy.SITES[key]
	var batt: Dictionary = Sites.BATTERIES.get(key, {})
	return {
		"id": key, "type": "site", "site_key": key, "name": PolicyRules.STRUCTURE_NAMES[key],
		"nation": f, "entry_id": "site:" + key,
		"hp": float(PolicyRules.STRUCTURE_HP[key]),
		"power": float(batt.get("power", 0.0)), "period": float(batt.get("period", 1.0)),
		"reach": float(batt.get("reach", 0.0)), "speed": 0.0,
		"count": int(spec[0]), "cells": spec[1], "armor": 0, "tier": 0, "cost": 0,
	}

func _select_extra(item: Dictionary) -> void:
	pair[active] = item.kind
	special_units[active] = item.stats.duplicate(true)
	faction = int(item.nation)
	replay_attack()

func open(model, kind: int, other: int = -1):
	_load_rosters(model)
	if not countries.has(kind): kind = countries.keys()[0]
	if not countries.has(other): other = _counterpart(model,kind,countries.keys(),false)
	pair = [kind,other]
	_show_faction(country(kind))

func open_match(model,me:int,selected:int,inspected:int,recruit:int):
	# Draft and battle models both use canonical seat order.
	var live = model.phase == "battle"
	var foe = 1-me
	var own = model.fighter(selected) if live else model.find_company(me,selected)
	var enemy = model.fighter(inspected) if live else model.find_company(foe,inspected)
	var mine = own.get("kind",recruit)
	if mine not in model.recruits(me): mine = model.recruits(me)[0]
	_load_rosters(model)
	match_sides = [me,foe]
	var options = model.recruits(foe)
	if live:
		var visible = []
		var friendly = []
		for f in model.fighters:
			if f.company.alive <= 0 or f.company.routed >= 0: continue
			if f.side == me: friendly.append(f.kind)
			elif not f.company.concealed: visible.append(f.kind)
		if not visible.is_empty(): options = visible
		if own.is_empty() and not friendly.is_empty() and mine not in friendly:
			mine = friendly[0]
		if not enemy.is_empty() and (enemy.company.concealed or enemy.company.alive<=0 or enemy.company.routed>=0):
			enemy = {}
		if enemy.is_empty() and not own.is_empty():
			var c = own.company
			var target = c.focus
			if not c.orders.is_empty() and c.orders[0].target >= 0: target = c.orders[0].target
			if target < 0: target = c.target
			if target >= 0 and target < model.fighters.size():
				var f = model.fighters[target]
				if f.side == foe and not f.company.concealed and f.company.alive>0 and f.company.routed<0:
					enemy = f
		for side in 2:
			var fighter = own if side == 0 else enemy
			if fighter.has("special"):
				var u = BattleRules.new(model, [fighter]).stats(0)
				u.special = fighter.special
				special_units[side] = u
			elif int(fighter.get("density", 0)) == 1:
				var u = BattleRules.new(model, [fighter]).stats(0)
				u.cells = model.footprint_of(fighter.kind, int(fighter.get("rot", 0)), 1)
				special_units[side] = u
	# Before reveal, compare public unit types without reading private deployment.
	pair = [mine,enemy.kind if not enemy.is_empty() else _counterpart(model,mine,options,true)]
	active = int(inspected>=0 and not enemy.is_empty())
	_show_faction(country(pair[active]))

func _counterpart(model,kind: int,candidates:Array,in_match:bool) -> int:
	var unit = model.unit(kind)
	var archetype = unit.get("type",unit.id)
	var peer = unit.get("book",{}).get("peer",COUNTERPART.get(unit.id,archetype))
	var best = kind
	var best_score = -1
	for candidate in candidates:
		if in_match and candidate == kind: return candidate
		if candidate == kind: continue
		var other = model.unit(candidate)
		if other.id == peer: return candidate
		var score = 4 if other.get("type",other.id) == archetype else 0
		if in_match:
			if (other.reach>26)==(unit.reach>26): score += 3
			if unit.get("brace",false) and other.get("brace",false): score += 5
			if unit.get("shield",0)>0 and other.get("shield",0)>0: score += 5
		if country(candidate) != country(kind): score += 2
		if other.tier == unit.tier: score += 1
		if score > best_score:
			best = candidate
			best_score = score
	return best

func _show_faction(index: int):
	faction = index
	page = 0
	var roster: Array = rosters[index]
	if not special_units.has(active) and roster.size() > PAGE_SIZE + 1 and pair[active] in roster:
		page = roster.find(pair[active]) / PAGE_SIZE
	choosing = false

func _pick(kind: int) -> void:
	special_units.erase(active)
	pair[active] = kind
	replay_attack()

func _choose_faction(index: int) -> void:
	var roster: Array = rosters[index]
	if roster.is_empty():
		return
	# A flag switch is also a unit choice: keep the active side on a real
	# member of the new roster instead of leaving the old faction's unit up.
	if index != faction:
		_pick(roster[0])
	_show_faction(index)

func handle(key: String):
	if key == "book_civics" or key == "book_sites":
		sites_mode = true
		rules = false
		choosing = false
		return
	if key == "book_units":
		sites_mode = false
		rules = false
		choosing = false
		return
	if key == "book_swap":
		if not rules and not choosing and not sites_mode:
			handle("book_side_%d" % (1 - active))
		return
	if key == "book_rules":
		rules = not rules
		sites_mode = false
		choosing = false
		return
	if key == "book_factions":
		choosing = not choosing
		return
	if choosing:
		if key.begins_with("book_nation_"):
			_choose_faction(key.get_slice("_", 2).to_int())
		return
	if key == "book_wonder_stat":
		if not extras.get(faction, []).is_empty():
			var item: Dictionary = extras[faction][0]
			sites_mode = false
			rules = false
			_select_extra(item)
		return
	if key.begins_with("book_site_") or key.begins_with("book_special_"):
		if extra_by_key.has(key):
			_select_extra(extra_by_key[key])
		return
	if sites_mode:
		return
	var index = key.get_slice("_",2).to_int()
	match key.get_slice("_",1):
		"side":
			active = index
			_show_faction(int(special_units.get(active, {}).get("nation", country(pair[active]))))
			replay_attack()
		"nation":
			_choose_faction(index)
		"page":
			if index >= 0 and index < page_count():
				page = index
		"pick":
			_pick(index)

func stats(model, kind: int, side := -1) -> Array:
	# Direct queries can precede opening the catalogue.
	if countries.is_empty(): _load_rosters(model)
	var u = special_units.get(side, model.unit(kind))
	if u.get("site_key", "") != "":
		var cells: Vector2i = u.cells
		var firing: bool = u.power > 0.0
		return [u.hp, u.power if firing else "无", u.period if firing else "无",
			u.reach if firing else "无", u.speed, u.hp * u.count,
			"%d × %d" % [cells.x, cells.y], "—", u.get("armor", 0), "—", "—"]
	var cells = u.get("cells", model.footprints[kind])
	var special = u.get("special", "")
	if special in ["saint", "elephant"]:
		if u.has("cells"):
			cells = u.cells
		elif match_sides.size() > side:
			cells = model.site_size(match_sides[side])
	var area = "自动" if special in ["shadow", "mirage"] else "%d × %d" % [cells.x, cells.y]
	var recovery = "永不溃退" if u.get("never_rout", false) else float(u.get("morale_recovery", 0.1)) * 100.0
	# Comparison columns can show either army, including a faction outside the match.
	var organization = u.get("organization", model.organization_for_faction(country(kind), kind))
	if special == "mirage":
		return [u.hp, u.power, "无", "无", u.speed, u.hp * u.count, area, "无", u.get("armor", 0), organization, u.get("weight", "—")]
	return [u.hp, u.power, u.period, u.reach, u.speed, u.hp * u.count, area, recovery, u.get("armor", 0), organization, u.get("weight", "—")]

func number(value: float) -> String:
	return String.num(value,2).trim_suffix(".0")

func pct(value: float) -> String:
	return number(value*100.0)+"%"

# Format authored descriptions from the same numbers used by the simulation.
func _skill_values(u: Dictionary) -> Dictionary:
	var trample: Dictionary = _skill_rules.trample
	var mirage: Dictionary = _special_rules.mirage
	var shadow: Dictionary = _special_rules.shadow
	var mirage_profile: Dictionary = mirage.get("source_overrides", {}).get(u.id, {})
	var shadow_profile: Dictionary = shadow.get("source_overrides", {}).get(u.id, {})
	var values := {
		"counter": number(u.power * Combat.COUNTER_MULTIPLIER),
		"opening": number(_skill_rules.iaido.multiplier),
		"fury_health": pct(_skill_rules.fury.health_fraction),
		"fury_bonus": pct(_skill_rules.fury.multiplier - 1.0),
		"cleave_fraction": pct(_skill_rules.cleave.fraction),
		"trample_radius": number(trample.radius),
		"trample_fraction": pct(trample.fraction),
		"trample_seconds": number(trample.cooldown_seconds),
		"stealth_seconds": number(_skill_rules.stealth.seconds),
		"mirage_seconds": str(int(mirage_profile.get("duration_seconds", mirage.get("duration_seconds", PolicyRules.MIRAGE_SECONDS)))),
		"mirage_hp": pct(mirage_profile.get("scale", {}).get("hp", mirage.get("scale", {}).get("hp", 1.0))),
		"mirage_cover": pct(mirage_profile.get("cover", 0.0)),
		"mirage_radius": number(mirage_profile.get("cover_radius", PolicyRules.AURA)),
		"elephant": number(_special_rules.elephant.scale.hp),
		"elephant_power": number(_special_rules.elephant.scale.power),
		"shadow": pct(shadow_profile.get("scale", {}).get("hp", shadow.scale.hp)),
		"shadow_power": pct(shadow_profile.get("scale", {}).get("power", shadow.scale.power))
	}
	for field in ["power", "cleave", "splash", "burst", "volley", "ammo"]:
		if u.has(field): values[field] = number(u[field])
	return values

func skills(u: Dictionary) -> Array:
	if u.get("site_key", "") != "":
		return SITE_DETAILS[u.site_key]
	var lines: Array
	if u.has("special"):
		lines = SPECIAL_SKILLS[u.special].duplicate()
		if u.special == "mirage" and _special_rules.mirage.get("source_overrides", {}).get(u.id, {}).get("cover", 0.0) > 0.0:
			lines[3] = "替 {mirage_radius} 内友军承伤 {mirage_cover}。"
			lines[4] = "生命耗尽或 {mirage_seconds} 秒后消散。"
	else:
		lines = _mechanics(u)
		var config: Dictionary = u.get("book", {})
		if config.has("skill"): lines[0] = config.skill
		var details = config.get("lines", [])
		for i in mini(4, details.size()): lines[i + 1] = details[i]
		if config.has("tip"): lines[4] = config.tip
	var values := {}
	for i in lines.size():
		if "{" in lines[i]:
			if values.is_empty(): values = _skill_values(u)
			lines[i] = lines[i].format(values)
	# Keep the rule visible even when a unit has its own authored skill lines.
	var behavior: String = _behavior_profiles.get(u.get("type", u.id), {}).get("behavior", "")
	if behavior == "cannon":
		lines[0] += " · 落点全额友伤"
	elif UnitBehavior.ranged(behavior) or behavior == "thrower":
		lines[0] += " · 友伤减半"
	return lines

func _mechanics(u: Dictionary) -> Array:
	var archetype = u.get("type",u.id)
	if u.has("shield"):
		var block = u.get("arrow_shield",u.shield)
		var title = {"guard":"盾墙","militia":"小圆盾","imperial":"禁卫重盾"}.get(archetype,"盾牌防护")
		var tip = {"guard":"挡住正面箭雨，保护后排。","militia":"人数多、价格低，单兵较脆。","imperial":"单兵攻防突出，推进较慢。"}.get(u.id,u.role)
		return [title,"挡普通箭  正面 %s · 侧面 %s" % [pct(Combat.BLOCK_FRONT*block),pct(Combat.BLOCK_SIDE*block)],
			"近战减伤  正面 %s · 侧面 %s" % [pct(Combat.MELEE_FRONT*u.shield),pct(Combat.MELEE_SIDE*u.shield)],
			"背后无防护。直射格挡为普通箭的%s。" % pct(Combat.DIRECT_BLOCK),tip]
	if u.get("brace",false):
		var tip = {"pike":"人数多，枪长，适合铺开防线。","halberd":"开局即可反骑，近战距离略短。","landsknecht":"攻击距离最远的步兵，适合守线。"}.get(u.id,u.role)
		return ["架枪反骑","空闲时自动转向附近的冲锋骑兵。","架枪后正面抵消冲锋加成，",
			"反击 %s 点。侧后无效。" % number(u.power * Combat.COUNTER_MULTIPLIER),tip]
	match archetype:
		"blade":
			return ["快速近战","单体攻击，接敌后持续近战。","没有盾牌格挡，也不会架枪。","移动较快，适合从侧面接敌。","面对密集步兵时没有溅射伤害。"]
		"greatsword":
			return ["重剑横扫","波及目标周围 %d 内的其他敌兵。" % u.cleave,"每人承受主目标伤害的 %s。" % pct(_skill_rules.cleave.fraction),
				"横扫不会伤及友军。","重击击退目标；密集处横扫收益更高。"]
		"rider":
			match u.get("cavalry_role","saber"):
				"shock":
					return ["冲击骑兵","助跑后首次攻击：正面 2 倍、背冲 2.5 倍。","冲乱阵型并击退敌军，接敌后持续追击。","冲锋后持续近战，重新助跑可再次冲击。","被架枪时冲锋中断，持续近战并遭到反击。"]
				"shield":
					return ["盾骑兵","有 %s 概率规避远程命中。" % pct(u.get("ranged_evasion",0)),"保留 1.5 倍冲锋与 2 倍背冲。","接敌后持续追击，不自动拉开。","规避与固定护甲分别结算。"]
			return ["刀骑兵","接敌后持续追击并近战攻击，不自动拉开。","连续跑动后，正面冲锋 1.5 倍、背冲 2 倍。","行进中可再次拖动，消耗 1 点改道。","正面冲击架枪部队会遭到反击。"]
		"archer":
			return ["区域抛射","开火时保存目标方阵区域，不预判移动。","每箭波及 %s 内的敌我单位。" % number(u.arrow_area),"高速移动和疏阵可降低命中收益。","敌人靠近时停射并尝试撤离。"]
		"musket":
			var pass_own = u.get("pass_company",false)
			return ["火枪齐射","全队共享装填，直线快照弹道有散布。",
				"直线平射，本队不挡弹。" if pass_own else "直线平射，前后排和友军都会挡弹。",
				"其他友军仍会遮挡，途中子弹会误伤。" if pass_own else "单发高伤，被挡下的子弹也会误伤队友。","近身撤离；民房石墙挡直射。"]
		"crossbow","burgher":
			var pass_own = u.get("pass_company",false)
			return ["同队穿射" if pass_own else "慢射强弩",
				"射线可穿过本军团的队友。" if pass_own else "单发高伤、装填较慢，适合压制重甲。",
				"另一队弩手或其他友军仍会遮挡。" if pass_own else "直线快照弹道有散布，受敌我遮挡。",
				"直射更难被盾挡，途中可误伤。","近身撤离；民房石墙挡直射。"]
		"reiter":
			var pass_own = u.get("pass_company",false)
			if u.get("cavalry_role","") == "bow":
				return ["弓箭骑兵","与步弓共用区域抛射，不预判移动。","高速移动和疏阵可降低箭雨命中收益。","敌人进入阵心 %d 内自动撤射。" % Combat.DANGER,"点地近敌绕行，不触发骑兵冲锋。"]
			return ["火枪骑兵","直线快照有散布，首个敌我都会受伤。","近敌自动撤射，拉开后继续开火。","点地近敌绕行，不触发骑兵冲锋。","同队不遮挡，其他友军仍会遮挡。" if pass_own else "直射怕遮挡，射程短，不宜对射。"]
		"catapult":
			return ["定点抛射","锁定地面，不预判移动目标。","落地波及半径 %d 内的敌我双方。" % u.splash,
				"中心伤害最高，向边缘衰减。","弹道慢，适合打击密集阵形。"]
		"cannon":
			return ["直线轰击","直线快照射击，穿过友军无伤。","撞敌兵、建筑、墙或到终点即爆炸。",
				"爆点半径 %s 内敌我全额伤害。" % number(Combat.CANNON_IMPACT_RADIUS),"炮击无视盾牌格挡。"]
	return [u.name,u.get("role",""),"","",""]

func _emblem(g,title: String,at: Vector2,extent: float,enabled = true):
	var index: int = Pixels.NAMES.find(title)
	if index >= 0:
		g.room.standard(g, index, Vector2(at.x, at.y - extent * 0.5), extent * 44.0 / 54.0, false, false, enabled)
	else:
		g.draw_circle(at,extent*0.44,g.LINE)
		g._text(at.x-extent/2,at.y+extent*0.15,extent,title.left(1),int(extent*0.45),g.WHITE)

func portrait(g, kind: int, at: Vector2, extent: float, away := false, slot := -1, special := ""):
	var pose := preview_pose(slot)
	if special in ["saint", "elephant"]:
		Actors.draw(g, special, at, Actors.extent_for(special, extent), false, away, Color.WHITE, pose)
		return
	var nation = country(kind)
	var region = Pixels.portrait_region(kind,nation)
	if not region.has_area() or nation >= Pixels.NAMES.size() or names[nation] != Pixels.NAMES[nation]:
		_emblem(g,names[nation],at,extent)
		return
	# Decoys approach the enemy but never swing.
	if special == "mirage" and pose >= Pixels.Frames.READY and pose < Pixels.Frames.IDLE:
		pose -= Pixels.Frames.READY
	var cell = Pixels.Frames.region(Pixels.unit_row(kind, nation), pose, false, 32)
	var density: float = g.scale.x
	var pixels := Pixels.frame_pixels(extent, density)
	var corner := (at * density - Vector2.ONE * pixels).round() / density
	var size := Vector2.ONE * 2.0 * pixels / density
	g.draw_texture_rect_region(g.pixels.animation(nation, away), Rect2(corner, size), Rect2(cell), Actors.tint_for(special))

func _tile(g, key: String, box: Rect2, tint: Color, selected: bool, enabled = true, edge := Color.TRANSPARENT):
	# Draw and register the same fixed cell, even when its label or contents change.
	var accent: Color = g.GOLD if selected else edge
	var down: bool = enabled and g.pressed_key == key and not g.moved
	if enabled:
		g.buttons[key] = box
	var fill: Color = Color(8/255.0, 24/255.0, 38/255.0, 0.92) if selected or down else Color(5/255.0, 15/255.0, 25/255.0, 0.78)
	var border: Color = g.GOLD if selected else (accent if accent.a > 0 else AT.BUTTON_BORDER)
	if AT.mist(g):
		if selected or down: AT.Art.ember(g,box.grow(-1))
		elif not key.begins_with("book_pick_") and not key.begins_with("book_nation_"):
			AT.Art.veil(g,box)
		if accent.a > 0: g.draw_rect(Rect2(box.position+Vector2(1,5),Vector2(2,box.size.y-10)),accent)
		return
	AT.chamfer(g, box, 5.0, fill, border, AT.BUTTON_HIGHLIGHT if enabled else Color.TRANSPARENT)
	if selected:
		# AT.CARD_BORDER is too close to the idle rim; draw the active choice as
		# a fully lit, thicker gold frame so it always outshines the compare side.
		var rim: PackedVector2Array = AT.chamfer_points(box, 5.0)
		rim.append(rim[0])
		g.draw_polyline(rim, g.GOLD, 2.0, true)
	if accent.a > 0:
		g.draw_rect(Rect2(box.position + Vector2(3, 3), Vector2(3 if selected else 2, box.size.y - 6)), accent)

func _chevron(g, at: Vector2, color: Color):
	for i in 5:
		g.draw_rect(Rect2(at + Vector2(3 - 2 * abs(i - 2), 2 * i - 5), Vector2(3, 3)), color)

func _draw_factions(g, area: Rect2):
	if AT.mist(g): AT.Art.veil(g,area,0.84)
	# Match by title because the emblem atlas and campaign have different orders.
	var titles = g.room.CIVILIZATIONS.duplicate()
	for title in names:
		if title in titles:
			continue
		var slot = titles.find_custom(func(t): return t not in names)
		if slot >= 0:
			titles[slot] = title
		else:
			titles.append(title)
	var step = (area.size + Vector2(6, 6)) / Vector2(4, ceili(titles.size() / 4.0))
	for i in titles.size():
		var index = names.find(titles[i])
		var enabled = index >= 0 and not rosters[index].is_empty()
		var tile = Rect2(area.position + Vector2(i % 4, i / 4) * step, step - Vector2(6, 6))
		var ink = inks[index] if enabled else g.DIM
		_tile(g, "book_nation_%d" % index, tile, ink, index == faction, enabled)
		var center = tile.get_center()
		var size = minf(tile.size.y - 14, tile.size.x * 0.36) * body_scale
		_emblem(g, titles[i], Vector2(tile.position.x + size / 2 + 6, center.y), size, enabled)
		var tx = tile.position.x + size + 8
		var tw = tile.end.x - tx - 4
		g._text(tx, center.y - 2, tw, titles[i], _font_size(16), g.WHITE if enabled else g.DIM)
		g._text(tx, center.y + 19, tw, faction_note(index), _font_size(12), g.GOLD if index == faction else ink)


func faction_note(index: int) -> String:
	if index < 0 or index >= rosters.size() or rosters[index].is_empty():
		return "未收录"
	if index < taglines.size() and not taglines[index].is_empty():
		return taglines[index]
	return "已收录"

var _site_portrait_bounds := {}

func _site_portrait(g, key: String, area: Rect2, _side: int, away := false) -> void:
	var texture := PolicyArt.texture(key, 0, away) if key == "zhendan" else Sites._texture(key, away, 0)
	var cache_key := texture.get_instance_id()
	if not _site_portrait_bounds.has(cache_key):
		_site_portrait_bounds[cache_key] = Rect2(texture.get_image().get_used_rect())
	var bounds: Rect2 = _site_portrait_bounds[cache_key]
	if not bounds.has_area():
		return
	var ratio := minf(area.size.x / bounds.size.x, area.size.y / bounds.size.y)
	var size := bounds.size * ratio
	var origin := Vector2(area.get_center().x - size.x * 0.5, area.end.y - size.y)
	g.draw_texture_rect_region(texture, Rect2(origin.round(), size.round()), bounds)

func comparison_extent(area_size: Vector2) -> float:
	# Fit the shared visible envelope, including the giant actor, once for
	# both comparison slots. The transparent margins need no extra space.
	var envelope := Vector2(62, 56) * Actors.GIANT_SCALE
	return maxf(1.0, minf(area_size.x / envelope.x, area_size.y / envelope.y) * 32.0)

func _grounded_portrait(g, kind: int, area: Rect2, away: bool, special: String, extent: float, slot := -1) -> void:
	# All entries in a comparison panel share a fixed ground line. Reserve
	# room for the full banner and the elephant's raised trunk across poses.
	var foot: int = Pixels.foot_y(kind)
	if special == "saint":
		foot = 46
	elif special == "elephant":
		foot = 55
	var drawn_extent := Actors.extent_for(special, extent)
	var at := Vector2(area.get_center().x, area.end.y - (foot - 32) * drawn_extent / 32.0)
	portrait(g, kind, at, extent, away, slot, special)

func _draw_roster(g, area: Rect2):
	if AT.mist(g): AT.Art.veil(g,area,0.85)
	var recruits = rosters[faction]
	var extra_list: Array = extras.get(faction, [])
	# 国策单位单独占底部固定槽位，不占普通兵种格子、不触发额外切页。
	var strip_h := 44.0
	var grid_area := area if extra_list.is_empty() else Rect2(area.position, area.size - Vector2(0, strip_h + 4))
	var paged = recruits.size() > PAGE_SIZE + 1
	var first = page * PAGE_SIZE
	var step = (grid_area.size + Vector2(4, 4) - Vector2(0, 48 if paged else 0)) / Vector2(2, 4)
	# A faction without a policy strip has taller slots, but uses the same
	# unit scale as a faction that has that strip.
	var shared_pager: bool = rosters.any(func(roster): return roster.size() > PAGE_SIZE + 1)
	var shared_height: float = (area.size.y - strip_h - (48 if shared_pager else 0)) / 4.0 - 4.0
	# The native preview poses have at most 62×56 visible pixels. A shared
	# 64×58 envelope leaves clearance while making the whole roster larger.
	var roster_extent := maxf(1.0, minf((step.x - 12) / 64.0, (shared_height - 18) / 58.0) * 32.0) * body_scale
	for i in mini(PAGE_SIZE if paged else PAGE_SIZE + 1, recruits.size() - first):
		var kind = recruits[first + i]
		var u = g.game.unit(kind)
		var tile = Rect2(grid_area.position + Vector2(i % 2, i / 2) * step, step - Vector2(4, 4))
		var focus = pair[active] == kind and not special_units.has(active)
		var other = not focus and pair[1 - active] == kind and not special_units.has(1 - active)
		_tile(g, "book_pick_%d" % kind, tile, COMPARE_INK if other else (g.GOLD if focus else inks[faction]), focus, true, COMPARE_EDGE if other else Color.TRANSPARENT)
		var portrait_area := Rect2(tile.position + Vector2(2, 2), tile.size - Vector2(8, 20))
		_grounded_portrait(g, kind, portrait_area, false, "", roster_extent, -1 if focus else i)
		# Pixel marks show tech level without reducing the tap target or name width.
		for rank in int(u.tier):
			g.draw_rect(Rect2(tile.position + Vector2(7 + rank * 4, 8), Vector2(2, 6)), g.GOLD)
		g._unit_icon(Rect2(tile.end.x - 22, tile.position.y + 6, 12, 12), kind, g.GOLD if focus else inks[faction])
		g._text(tile.position.x + 3, tile.end.y - 8, tile.size.x - 6, u.name, _font_size(13), g.GOLD if focus else (COMPARE_INK if other else g.WHITE))
	if paged and page > 0 and mini(PAGE_SIZE, recruits.size() - first) <= 4:
		var hint_top: float = grid_area.position.y + 2 * step.y + 4
		var hint_h := maxf(0.0, grid_area.end.y - 50 - hint_top)
		if hint_h >= 18:
			g._text(grid_area.position.x, hint_top + hint_h * 0.5, grid_area.size.x, "点选即可加入对比", _font_size(11), g.DIM)
	if paged:
		var pages = page_count()
		var width = floorf((grid_area.size.x - 48) / 2)
		var top = grid_area.end.y - 44
		_a_button(g, "book_page_%d" % (page - 1), Rect2(grid_area.position.x, top, width, 44), "<", false, page > 0, _font_size(17))
		g._text(grid_area.position.x + width, top + 27, grid_area.size.x - width * 2, "%d / %d" % [page + 1, pages], _font_size(13), g.WHITE)
		_a_button(g, "book_page_%d" % (page + 1), Rect2(grid_area.end.x - width, top, width, 44), ">", false, page + 1 < pages, _font_size(17))
	if not extra_list.is_empty():
		var pitch := (area.size.x + 4.0) / float(extra_list.size())
		for idx in extra_list.size():
			var item: Dictionary = extra_list[idx]
			var box := Rect2(area.position.x + idx * pitch, area.end.y - strip_h, pitch - 4.0, strip_h)
			var focus: bool = special_units.get(active, {}).get("entry_id", "") == item.entry_id
			var other: bool = not focus and special_units.get(1 - active, {}).get("entry_id", "") == item.entry_id
			_tile(g, item.key, box, COMPARE_INK if other else (g.GOLD if focus else inks[faction]), focus, true, COMPARE_EDGE if other else Color.TRANSPARENT)
			var icon_box := Rect2(box.position.x + 6, box.position.y + 5, box.size.y - 10, box.size.y - 10)
			if item.type == "site":
				_site_portrait(g, item.stats.site_key, icon_box, 1 if other else 0, false)
			else:
				_grounded_portrait(g, item.kind, icon_box, false, str(item.stats.get("special", "")), comparison_extent(icon_box.size))
			var label_x := icon_box.end.x + 5.0
			g.renderer.text(g, label_x, box.position.y + 25, box.end.x - label_x - 6.0, "国策 · " + str(item.name), _font_size(12), g.GOLD if focus else g.WHITE, null, HORIZONTAL_ALIGNMENT_LEFT)

func _draw_swap(g, box: Rect2) -> void:
	var down: bool = g.pressed_key == "book_swap" and not g.moved
	# The switch is a utility control, not the current choice: keep it in the
	# ordinary button style so it never reads as the lit selection.
	AT.button(g, box, false, false, down)
	var center: Vector2 = box.get_center()
	var ink: Color = Color.WHITE if down else AT.TITLE
	g.draw_line(center + Vector2(-7, -5), center + Vector2(6, -5), ink, 2.0)
	AT.arrow_right(g, center + Vector2(7, -5), ink)
	g.draw_line(center + Vector2(7, 0), center + Vector2(-6, 0), ink, 2.0)
	g.draw_colored_polygon(PackedVector2Array([center + Vector2(-7, 0), center + Vector2(0, -3.5), center + Vector2(0, 3.5)]), ink)
	AT.tc(g, center.x, center.y + 19.0, "换边", _font_size(12), ink)

func _draw_unit(g, side: int, header: Rect2, detail: Rect2):
	var kind = pair[side]
	var u = special_units.get(side, g.game.unit(kind))
	var site_key := str(u.get("site_key", ""))
	var special = u.get("special", "")
	var nation := int(u.get("nation", country(kind)))
	var color = inks[nation]
	var label = names[nation]
	var away = false
	if not match_sides.is_empty() and nation == g.game.factions[match_sides[side]]:
		var seat = match_sides[side]
		label = ("我方 " if side == 0 else "敌方 ") + label
		away = seat == 1 and g.game.factions[0] == g.game.factions[1]
		color = g.pixels.inks[seat]
	_tile(g, "book_side_%d" % side, header, color, active == side, true, Color.TRANSPARENT if active == side else COMPARE_EDGE)
	var offset = mini(94, floori(header.size.x * (0.40 if site_key == "" else 0.34)))
	var center = header.get_center().y
	var portrait_area := Rect2(header.position + Vector2(4, 5), Vector2(offset - 8, header.size.y - 10))
	if site_key != "":
		_site_portrait(g, site_key, portrait_area, side, away)
	else:
		_grounded_portrait(g, kind, portrait_area, away, special, comparison_extent(portrait_area.size))
	var x = header.position.x + offset
	var w = header.size.x - offset - 6
	var row = roundf(header.size.y * 0.29)
	var tier = "国策设施" if site_key != "" else ("奇观" if special else g.TIERS[int(u.tier)])
	g._text(x, center - row + 5, w, "%s · %s" % [label, tier], _font_size(12), color)
	g._text(x, center + 7, w, u.name, _font_size(19), g.WHITE)
	if site_key != "":
		g._text(x, center + row + 5, w, "国策部署   ·   %d %s" % [int(u.count), _site_unit_word(site_key)], _font_size(13), g.GOLD)
	else:
		var measure = "台" if u.get("type", u.id) in ["catapult", "cannon"] else "人"
		var origin = "%d 金" % u.cost
		if special in ["saint", "elephant"]:
			origin = "国策部署"
			if special == "elephant": measure = "头"
		elif special in ["shadow", "mirage"]:
			origin = g.game.unit(kind).name
			if special == "mirage": measure = "个"
		g._text(x, center + row + 5, w, "%s   ·   %d %s" % [origin, u.count, measure], _font_size(13), g.GOLD)

	if site_key != "":
		_draw_skill_lines(g, detail, skills(u), color)
	else:
		_draw_skill_lines(g, detail, skills(u), color, u)

func _draw_skill_lines(g, detail: Rect2, lines: Array, color: Color, unit_data: Dictionary = {}) -> void:
	AT.chamfer(g, detail, 5.0, Color(5/255.0, 15/255.0, 25/255.0, 0.84), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
	var top_offset := 0.0
	if not unit_data.is_empty():
		top_offset = 24.0
		var tags: Array = Counters.badges(unit_data)
		var slot_w := (detail.size.x - 12.0) / maxi(1, tags.size())
		for i in tags.size():
			var chip := Rect2(detail.position.x + 6.0 + i * slot_w, detail.position.y + 3.0, slot_w - 4.0, 19.0)
			g.draw_rect(chip, Color(color, 0.16))
			g.draw_rect(chip, Color(color, 0.7), false, 1.0)
			g.renderer.inscription(g, chip.position.x + 2, g.UI.text_baseline(chip, _font_size(11)), chip.size.x - 4, str(tags[i]), _font_size(11), color)
	if unit_data.is_empty():
		var stride = (detail.size.y - 12) / 5
		var mid = detail.get_center().x
		var title_y = detail.position.y + stride / 2 + 6
		for direction in [-1, 1]:
			g.draw_rect(Rect2(mid + direction * 54 - 2, title_y - 2, 4, 4), color)
		g._text(detail.position.x + 8, title_y + 5, detail.size.x - 16, lines[0], _font_size(14), color)
		for i in range(1, lines.size()):
			var size = 12 if detail.size.x < 260 else 13
			if lines[i].length() > 18:
				size -= 1
			g._text(detail.position.x + 4, title_y + stride * i + 5, detail.size.x - 8, lines[i], _font_size(size), g.DIM if i == 4 else g.WHITE)
		return
	var row_step = (detail.size.y - top_offset - 8.0) / 5.0
	var base_y = detail.position.y + top_offset + row_step * 0.5 + 4.0
	g.renderer.text(g, detail.position.x + 6, base_y, detail.size.x - 12, lines[0], _font_size(13), color, null, HORIZONTAL_ALIGNMENT_LEFT)
	for i in range(1, 4):
		var size = 11 if detail.size.x < 260 else 12
		g.renderer.text(g, detail.position.x + 6, base_y + row_step * i, detail.size.x - 12, lines[i], _font_size(size), g.WHITE, null, HORIZONTAL_ALIGNMENT_LEFT)
	var cw = (detail.size.x - 12.0) / 2.0
	var y_hint = base_y + row_step * 4.0
	g.renderer.text(g, detail.position.x + 6, y_hint, cw + 10, "克制:" + Counters.strong_text(unit_data), _font_size(11), g.GREEN, null, HORIZONTAL_ALIGNMENT_LEFT)
	g.renderer.text(g, detail.position.x + 6 + cw, y_hint, cw + 2, "弱点:" + Counters.weak_text(unit_data), _font_size(11), g.GOLD, null, HORIZONTAL_ALIGNMENT_LEFT)

func _site_faction(model, key: String) -> int:
	for i in model.cfg.factions.size():
		if model.cfg.factions[i].id == key: return i
	return 0

func _site_unit_word(key: String) -> String:
	if key == "north_sea": return "面"
	if key == "zhendan": return "段"
	if key == "jade": return "片"
	return "座"

func site_info(model, key: String) -> Dictionary:
	var spec: Array = Economy.SITES.get(key, [1, Vector2i.ONE])
	return {"key": key, "name": PolicyRules.STRUCTURE_NAMES[key], "faction": _site_faction(model, key),
		"hp": PolicyRules.STRUCTURE_HP[key], "count": int(spec[0]), "cells": spec[1], "skills": SITE_DETAILS[key]}

func _site_summary(model, key: String) -> String:
	var info := site_info(model, key)
	return "耐久 %d（每%s） · %d%s · 占地 %d×%d · 工程器械可拆" % [int(info.hp), _site_unit_word(key), int(info.count), _site_unit_word(key), int(info.cells.x), int(info.cells.y)]

func _policy_lines(model, id: String, slot: int, detailed: bool) -> Array:
	if slot < 0:
		return Array(PolicyBook.passive_desc(id).split("|"))
	var lines: Array = Array(PolicyBook.lines(id, slot, false))
	if slot == 0 and SITE_DETAILS.has(id):
		# 8 类可放置设施把旧详情页的机制与工程器械规则一并收进图鉴。
		var d: Array = SITE_DETAILS[id]
		return ["%s：%s；%s。" % [d[0], d[1], d[2]], "%s；%s。" % [d[3], d[4]], _site_summary(model, id)]
	if detailed:
		var normal := PolicyBook.lines(id, slot, false)
		var fast := PolicyBook.lines(id, slot, true)
		if fast != normal:
			lines.append("快速局：" + "".join(fast))
	return lines

func _policy_accent(g, row: int) -> Color:
	if row == 0:
		return inks[faction]
	return [g.UI.AQUA, g.UI.GOLD, Color("85caff")][row - 1]

# 全部国策的数据入口：被动 + 奇观 + 经济 + 战术。图鉴和测试共用它。
func policy_entries(model, index: int, detailed := true) -> Array:
	var id: String = model.cfg.factions[index].id
	var out := []
	for row in 4:
		if row == 0:
			out.append({"title": PolicyBook.passive(id), "lines": _policy_lines(model, id, -1, detailed), "slot": -1})
		else:
			var slot := row - 1
			out.append({"title": PolicyBook.title_for(id, slot), "lines": _policy_lines(model, id, slot, detailed), "slot": slot})
	return out

# 国策图鉴：当前阵营的 1 项被动 + 3 项可选国策，共 4 行，16 个阵营共 64 项。
func _draw_policy_codex(g, area: Rect2) -> void:
	var id: String = g.game.cfg.factions[faction].id
	var gap := 6.0
	var row_h := (area.size.y - gap * 3.0) / 4.0
	var dense := row_h < 84.0
	var entries := policy_entries(g.game, faction, not dense)
	for row in 4:
		var entry: Dictionary = entries[row]
		var box := Rect2(area.position.x, area.position.y + row * (row_h + gap), area.size.x, row_h)
		var accent: Color = _policy_accent(g, row)
		AT.chamfer(g, box, 5.0, Color(5/255.0, 15/255.0, 25/255.0, 0.82), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		g.draw_rect(Rect2(box.position.x + 1, box.position.y + 6, 3, box.size.y - 12), accent)
		var art_size := minf(row_h - 10.0, 88.0) * body_scale
		var art := Rect2(box.position.x + 12, box.position.y + (row_h - art_size) * 0.5, art_size, art_size)
		var tx := art.end.x + 14
		var has_compare: bool = row == 1 and not extras.get(faction, []).is_empty()
		var tw := box.end.x - tx - 10.0
		var kind: String = CODE_KINDS[row]
		var title_text := "%s · %s" % [kind, entry.title]
		var line_size := _font_size(11 if dense else 13)
		var btn_rect := Rect2()
		if has_compare:
			var longest: float = g.UI.measure_label(g.font, g.scale.x, title_text, _font_size(15 if dense else 17), tw)
			for line in entry.lines:
				longest = maxf(longest, g.UI.measure_label(g.font, g.scale.x, str(line), line_size, tw))
			var text_right: float = tx + tw * 0.5 + longest * 0.5
			var btn_x := minf(text_right + 18.0, box.end.x - 100.0)
			if btn_x < text_right + 8.0:
				tw = box.end.x - tx - 114.0
			else:
				btn_rect = Rect2(btn_x, box.get_center().y - 17, 86, 34)
			if btn_rect.size.x == 0.0:
				btn_rect = Rect2(box.end.x - 100.0, box.get_center().y - 17, 86, 34)
		if row == 0:
			_emblem(g, names[faction], art.get_center(), art_size)
		else:
			PolicyArt.draw(g, id, row - 1, art)
		if has_compare:
			_a_button(g, "book_wonder_stat", btn_rect, "数值对比", false, true, 13, false, true)
		var title_baseline := box.position.y + (20.0 if dense else 25.0)
		g._text(tx, title_baseline, tw, title_text, _font_size(15 if dense else 17), accent)
		var line_h := (13.0 if dense else 16.0) * body_scale
		var first_line := title_baseline + (14.0 if dense else 18.0) * body_scale
		var lines: Array = entry.lines
		for i in lines.size():
			g._text(tx, first_line + i * line_h, tw, str(lines[i]), line_size, g.WHITE)

func _draw_stats(g, area: Rect2):
	var vals = [stats(g.game, pair[0], 0), stats(g.game, pair[1], 1)]
	var row = area.size.y / LABELS.size()
	var center = area.get_center().x
	var span = area.size.x / 2 - 40
	var vsize := _font_size(10 if row < 12.0 else (11 if row < 15.5 else (12 if row < 17.5 else 13)))
	for i in LABELS.size():
		var top = area.position.y + i * row
		var middle = top + row / 2
		g.draw_rect(Rect2(area.position.x, top, area.size.x, row), Color(g.BG, 0.34) if i % 2 else Color(g.PANEL, 0.16))
		g.draw_rect(Rect2(center - 40, top, 80, row), Color(g.GOLD, 0.12))
		g._text(center - 40, middle + 4, 80, LABELS[i], vsize, g.WHITE)
		for side in 2:
			var value = vals[side][i]
			var other = vals[1 - side][i]
			var comparable = not (value is String or other is String)
			var diff = snappedf(value - other, 0.01) if comparable else 0.0
			var better = diff < 0 if i == 2 else diff > 0
			if i == 7 and (value is String or other is String):
				better = (value is String) and (value == "永不溃退")
			var text = value if value is String else number(value) + (" 秒" if i == 2 else ("%" if i == 7 else (" · " + number(value / 16.0) + "格/秒" if i == 4 else "")))
			if i == 2:
				var u_ammo: Dictionary = special_units.get(side, g.game.unit(pair[side]))
				if u_ammo.get("ammo", 0) > 0:
					text += " · 弹%d" % int(u_ammo.ammo)
			var x = area.position.x if side == 0 else center + 40
			if comparable:
				# Compare like units only. Shorter attack intervals are faster.
				var ratio = minf(value, other) / maxf(maxf(value, other), 0.01)
				var length = roundf(span * (1.0 if better or diff == 0 else ratio))
				var start = x + span - length if side == 0 else x
				var ink = g.GREEN if better else g.DIM
				g.draw_rect(Rect2(start, top + 1, length, row - 2), Color(ink, 0.13 if better else 0.06))
			g._text(x, middle + 5, span, text, vsize, g.GREEN if better else g.WHITE)
			if better and diff != 0.0:
				var edge = x if side == 0 else x + span - 52
				g._text(edge, middle + 4, 52, ("+" if diff > 0 else "") + number(diff) + ("%" if i == 7 else ""), _font_size(11), g.GREEN)

func _a_button(g, key: String, area: Rect2, title: String, primary := false, enabled := true, size := 15, _tab := false, _switching := false) -> void:
	AT.labeled_button(g, key, area, title, primary, enabled, size, key in ["book_close","book_rules","book_units","book_civics"])


func draw(g):
	var bounds: Rect2 = g.UI.content_bounds(g.w)
	var width := bounds.size.x
	var height = minf(g.h - 12, 446)
	var x := bounds.position.x
	var y = roundf((g.h - height) / 2)
	if not AT.mist(g):
		g.draw_rect(Rect2(0, 0, g.w, g.h), Color(3/255.0, 11/255.0, 18/255.0, 0.72))
	AT.vgrad(g, Rect2(0, 0, g.w, 60), Color(4/255.0, 12/255.0, 20/255.0, 0.62), Color(4/255.0, 12/255.0, 20/255.0, 0.0))
	var right = g.UI.header_end(g.w, x + width)
	var compact: bool = right - g.UI.CORNER_SIZE.x < 424
	body_scale = 0.9 if compact else 1.0
	var body_y = maxf(y + 48, g.UI.CORNER_SIZE.y + 2)
	var body = Rect2(x, body_y, width, y + height - body_y)
	var rail = roundf(width / 4)
	var side_name = "左侧" if active == 0 else "右侧"
	if AT.mist(g): AT.rail(g,body_y-3)
	_a_button(g, "book_close", Rect2(x, y, 66, 44), "返回", false, true, 14)
	if choosing:
		g._text(0, y + 28, g.w, "选择阵营", 19, g.GOLD)
		g.UI.header_ornament(g, body.end.x, y + 21, body.end.x - right - 8)
		var hint := "查看该阵营的国策" if sites_mode else "更换%s兵种" % side_name
		var hint_x := float(x) + 74.0
		var hint_w := maxf(0.0, g.w / 2.0 - hint_x - 70.0)
		g._text(hint_x, y + 26, hint_w, hint, 12 if compact else 14, g.DIM)
		_draw_factions(g, body)
		return
	var rules_x: float = right - (328 if compact else 424)
	_a_button(g, "book_rules", Rect2(rules_x, y, 72, 44), "兵种对比" if rules else "通用规则", rules, true, 14, true)
	# 两个图鉴标签的位置、宽度与顺序固定，切换时只改激活描线，不交换左右。
	var tab_w := 80.0
	var tab_x: float = rules_x + 78.0
	var unit_tab := Rect2(tab_x, y, tab_w, 44)
	var policy_tab := Rect2(tab_x + tab_w + 4, y, tab_w, 44)
	_a_button(g, "book_units", unit_tab, "兵种图鉴", not sites_mode and not rules, true, 14, true)
	_a_button(g, "book_civics", policy_tab, "国策图鉴", sites_mode, true, 14, true)
	if rules:
		_draw_rules(g, body)
		return
	var faction_x := policy_tab.end.x + 6
	var faction_tab := Rect2(faction_x, y, 56.0, 44)
	_tile(g, "book_factions", faction_tab, inks[faction], false)
	g.draw_rect(faction_tab, Color(g.UI.skin(g).edge, 0.8), false, 1)
	_emblem(g, names[faction], faction_tab.get_center(), 34)
	if sites_mode:
		var note_x: float = faction_tab.end.x + 8
		var note_w: float = right - note_x
		if note_w >= 70:
			g._text(note_x, y + 26, note_w, "全 %d 阵营 · %d 项国策" % [names.size(), names.size() * 4], 12, g.DIM)
		_draw_policy_codex(g, body)
		return
	var hint_x: float = faction_tab.end.x + 8
	var hint_w: float = right - hint_x
	if hint_w >= 70:
		var hint = "点选兵牌，更换%s兵种" if hint_w >= 170 else "更换%s兵种"
		g._text(hint_x, y + 26, hint_w, hint % side_name, 13, g.DIM)
	_draw_roster(g, Rect2(x, body.position.y, rail, body.size.y))

	var start = x + rail + 8
	var span = body.end.x - start
	var card_width = (span - 6) / 2
	var header_height = roundf(body.size.y * 0.20)
	var detail_height = roundf(body.size.y * 0.34)
	var detail_y = body.end.y - detail_height
	# The side hint does not fit in the 16:9 header, so give the switch its own
	# 44 px slot. It stays outside both side hit boxes and remains tappable.
	var swap_width := 44.0
	var header_width: float = (span - swap_width - 8.0) / 2
	var swap = Rect2(start + header_width + 4.0, body.position.y, swap_width, header_height)
	g.buttons["book_swap"] = swap
	for side in 2:
		var header_x: float = start if side == 0 else swap.end.x + 4.0
		var header = Rect2(header_x, body.position.y, header_width, header_height)
		var detail = Rect2(start + side * (card_width + 6), detail_y, card_width, detail_height)
		_draw_unit(g, side, header, detail)
	_draw_swap(g, swap)
	var top = body.position.y + header_height + 4
	_draw_stats(g, Rect2(start, top, span, detail_y - top - 4))

func rule_rows(model) -> Array:
	return [
		["如何读表", "绿色数字表示占优，差值以另一侧为基准。攻击间隔越短越快。", "移速每 16 为每秒 1 格；生命与攻击按单兵或单台计算。"],
		["密阵与疏阵", "布阵选中新军后，点右侧「阵型」切换。疏阵间距翻倍，单体生命降为 80%。", "横纵旋转改变参战与承伤顺序；疏阵占格更大，适合降低溅射收益。"],
		["伤害与装填", "基础伤害随机浮动 ±13%%。攻击间隔按每秒 %d 帧取整，再浮动最多 2 帧。" % model.HZ, "间隔栏的「弹」为每人满弹数；打空后进入减射（伤害减半、开火间隔翻倍），不再切近战。"],
		["护甲与盾牌", "护甲从命中伤害中减去固定数值（最低 1 点）；盾牌按方向减伤。", "格挡免伤；直射格挡率为普通箭的 %s，投石和火炮无视格挡。" % pct(Combat.DIRECT_BLOCK)],
		["友方伤害", "普通远程攻击（含投掷）误伤友军时，结算伤害减半（%s）。" % pct(Combat.FRIENDLY_DAMAGE_SCALE), "火炮穿过友军无伤，爆点半径 %s 内友伤全额。" % number(Combat.CANNON_IMPACT_RADIUS)],
		["远程撤离", "除骑射部队外，远程军团阵心 %d 内有敌人时停射撤离，最多 %d 秒。" % [Combat.DANGER, Combat.EVADE_SECONDS], "追上后转近战（攻击力 %d），可花 1 格体力拖到空地驻守，安全 %d 秒后恢复远程。" % [Combat.FALLBACK_POWER, Combat.RANGED_RECOVERY_SECONDS]],
		["溃退重整", "首降满编 %s 溃退：前 %d 秒受保护，不可被攻击。" % [pct(BattleRules.new(model, []).cfg.break_fraction), Combat.ROUT_PROTECT_SECONDS], "随后可被追击且不还手，按士气恢复速度回满归队，仅一次。"]
	]

func _draw_rules(g, area: Rect2):
	var rows = rule_rows(g.game)
	var step = (area.size.y + 4) / rows.size()
	var rail = roundf(area.size.x * 0.195)
	var size = _font_size(13 if area.size.x < 700 else 14)
	var line_step := minf(20.0 * body_scale, (step - 4.0) * 0.5)
	var pixel_size := maxi(1, roundi(size * g.scale.x))
	var baseline_offset: float = (g.font.get_ascent(pixel_size) - g.font.get_descent(pixel_size)) / (2.0 * g.scale.x)
	for i in rows.size():
		var box = Rect2(area.position + Vector2(0, i * step), Vector2(area.size.x, step - 4))
		AT.chamfer(g, box, 5.0, Color(5/255.0, 15/255.0, 25/255.0, 0.82), AT.BUTTON_BORDER, AT.BUTTON_HIGHLIGHT)
		var center = box.get_center().y
		g.draw_rect(Rect2(box.position + Vector2(5, 5), Vector2(rail - 7, box.size.y - 10)), Color(g.BG, 0.22))
		g._text(box.position.x, center + 5, rail, rows[i][0], _font_size(15), g.GOLD)
		for j in 2:
			g._text(box.position.x + rail + 4, center + baseline_offset + (j - 0.5) * line_step, box.size.x - rail - 12, rows[i][j + 1], size, g.WHITE)
