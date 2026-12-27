extends RefCounted

signal conquered(faction: int)

const Opening = preload("res://src/ember_opening.gd")
const Coalition = preload("res://src/realm_coalition.gd")

# The first 32 sites are capital / second city pairs in emblem order.
# Each subsequent group of four belongs to the same starting realm.
const CITIES = [
	["鸦帆港",114,164],["白桅堡",145,105],["蔷庭",253,186],["橡泉",278,102],
	["铜砧堡",387,157],["金穗城",445,93],["霜炬城",609,62],["银松关",728,121],
	["鲸骨湾",461,274],["风角堡",537,180],["丹阙",959,173],["照川",1022,224],
	["绯岬",1144,209],["千羽津",1113,341],["逐日台",834,90],["苍狼渡",840,213],
	["琥珀门",715,296],["星砂城",787,391],["紫曜城",548,332],["暮钟港",626,229],
	["莲华宫",924,354],["月轮湾",897,473],["日冕城",581,468],["赤棘洲",684,448],
	["翠羽庭",1058,449],["碧螺港",1159,474],["双狮堡",136,351],["绛石城",213,260],
	["曙帆港",259,447],["鎏金湾",384,474],["焰烛城",348,310],["曦光庭",414,380],
	["雾铃",60,147],["冰湾",102,116],["海隼",145,61],["灰礁",89,211],
	["金梨",211,169],["银栎",232,106],["流霞",308,175],["松露",318,80],
	["炉心",359,113],["矿灯",400,69],["春槲",448,152],["石锤",493,115],
	["雪鸮",553,65],["冻湖",666,45],["凛河",674,99],["白鹿",607,116],
	["冷杉",456,214],["盐帆",494,176],["狼牙",503,307],["渔火",411,245],
	["云璧",917,126],["鸣鹤",980,110],["望澜",953,226],["晴浦",1017,276],
	["藤见",1138,150],["鹤羽",1180,193],["星津",1115,240],["秋岚",1161,303],
	["烈风",789,113],["乌麓",798,166],["鹰泉",855,156],["奔雷",895,202],
	["月泉",686,228],["赤风",731,354],["玉沙",784,436],["锦帐",831,379],
	["镜湾",552,287],["栖鸥",598,177],["黛柱",601,301],["金拱",665,182],
	["青莲",882,317],["香檀",965,390],["雨冠",882,407],["玉象",937,453],
	["砂金",501,434],["朱砂",537,465],["隼瞳",625,410],["晨碑",648,483],
	["青蔓",1017,470],["彩羽",1086,420],["灵泉",1110,473],["星贝",1181,428],
	["红帆",117,287],["雄狮",192,220],["银藤",219,330],["石榴",180,381],
	["橙花",206,462],["白鲸",251,409],["月桂",314,447],["暖流",349,503],
	["赦钟",278,301],["白烛",389,340],["星泉",310,333],["星殿",431,305]]
const LINKS = [
	[0,1],[0,2],[0,32],[0,33],[0,35],[1,33],[1,34],[1,37],[2,3],[2,36],
	[2,37],[2,38],[3,37],[3,38],[3,39],[4,40],[4,42],[5,41],[5,42],[5,43],
	[6,44],[6,45],[6,47],[7,45],[7,46],[7,60],[8,48],[8,50],[8,51],[8,95],
	[9,47],[9,48],[9,49],[10,52],[10,53],[10,54],[11,54],[11,55],[11,58],[12,56],
	[12,57],[12,58],[13,58],[13,59],[13,81],[14,60],[14,62],[15,61],[15,62],[15,63],
	[16,64],[16,65],[17,65],[17,66],[17,67],[18,50],[18,68],[18,70],[18,78],[19,69],
	[19,70],[19,71],[20,72],[20,73],[20,74],[21,74],[21,75],[22,76],[22,77],[22,78],
	[22,79],[23,66],[23,78],[23,79],[24,80],[24,81],[24,82],[25,82],[25,83],[26,84],
	[26,87],[27,84],[27,85],[27,86],[28,88],[28,89],[28,90],[29,76],[29,90],[29,91],
	[30,92],[30,93],[30,94],[31,93],[31,95],[32,33],[32,35],[33,34],[35,84],[36,37],
	[36,85],[37,39],[39,40],[40,41],[42,43],[42,49],[43,44],[44,47],[45,46],[46,47],
	[47,69],[48,49],[48,50],[48,51],[52,53],[54,55],[54,63],[54,72],[56,57],[58,59],
	[60,61],[61,62],[61,64],[62,63],[64,65],[64,71],[66,67],[67,74],[68,70],[69,71],
	[72,74],[73,75],[74,75],[75,80],[76,77],[78,79],[80,81],[81,82],[82,83],[84,85],
	[86,87],[86,92],[87,89],[88,89],[89,94],[90,91],[92,94],[93,95]]
const ROSTER = [4,0,1,6,5,2,3,7,8,9,10,11,12,13,14,15]
const SLOTS = preload("res://src/campaign_model.gd").MAX_COMPANIES
const LIMIT = 5
const TAX = 24
const MAJOR_TAX = 36
const MINOR_TAX = 21
enum Settlement { CITY, VILLAGE_A, VILLAGE_B, VILLAGE_C, FERRY }
const SETTLEMENT_NAMES = ["主城", "村庄 A", "村庄 B", "村庄 C", "渡口"]
const DIFFICULTIES = ["休闲", "标准", "困难"]
const START_GOLD = [400, 300, 200]
const AI_START_GOLD = 200
const MARCH_BUDGET = [2, 3, 5]
const PROTECTED_DAYS = [4, 2, 1]
const RALLY_CITIES = 18
const STRATEGY_CITIES = [12, 24, 48]
const STRATEGY_NAMES = ["指挥若定", "富国强兵", "收拢残部"]
const STRATEGY_DETAILS = ["体力上限 +1 格", "每级税收 +10%", "每级补员费用 −15%"]
# Realm mobilization costs far more than an arena tier-up. AI factions unlock
# the same tiers on a calendar schedule so both sides progress together.
const TECH_COST = [0, 1500, 3600, 0]
const AI_TECH_DAYS = [[0, 30, 65], [0, 25, 55], [0, 20, 45]]
# Understrength companies recover a tenth of their full muster each day.
const RECOVER_PERCENT = 10
# Instant post-battle reinforcement prices the missing muster at three days of
# the wage difference between full and current strength.
const REPLENISH_DAYS = 3
# Daily pay in gold. Six starting cities can support the initial army and one elite.
const BASE = [0.0, 10.0, 30.0, 60.0]
# 0..15 retain the original civilizations. 16..18 are reserved for opening roles.
const FIRST_BRANCH = 19
const HOUSE_SLOTS = FIRST_BRANCH + 2 * 16
var divided := false
var ember := false
var guard := -1
var rebel := -1
var relief_used := false
var sites: Array = CITIES
var homes: Array = []
var settlements: Array[int] = []
var catalog = preload("res://src/campaign_model.gd").new()
var difficulty := 1
var pay = []
var milestone = 0
var achieved = 0
var capitals = []
var reserves = []
var player = -1
var day = 1
var money = []
var owner = []
var army = []
var strength = []
var cells = []
var spent = []
const DAILY_AP := 3
var action_points: Array = []
const Defense = preload("res://src/realm_defense.gd")
var defense = Defense.new()

var paths = []
var tech = []
var selected = -1
var target = -1
var source = -1
var dest = -1
var news = ""
var end = ""
var journeys := []
var arms_race := false
var supply := []
var supply_days := []
var passive_recruit_day := []
var strategies := []
var strategy_due := 0
var coalition_stage := 0
var rng = RandomNumberGenerator.new()

static func origin(city: int) -> int:
	return city/2 if city<32 else (city-32)/4

# Compare like-tier units. Arena price carries special abilities, while
# formation durability, sustained damage and range adjust the estimate.
func _rate(u):
	return pow(u.cost,0.65)*pow(u.hp*u.count,0.12)*pow(u.power*u.count/u.period,0.15)*pow(1+u.reach/100.0,0.08)

func _init():
	var sums = [0.0,0.0,0.0,0.0]
	var counts = [0,0,0,0]
	for u in catalog.cfg.units:
		sums[int(u.tier)] += _rate(u)
		counts[int(u.tier)] += 1
	for u in catalog.cfg.units:
		var tier = int(u.tier)
		var ratio = _rate(u)*counts[tier]/sums[tier]
		# Two-gold steps preserve the opening roster's pay ties after doubling tier I and II.
		pay.append(int(snappedf(BASE[tier] * clampf(ratio, 0.8, 1.2), 2.0)))
	for i in 16:
		money.append(AI_START_GOLD)
		capitals.append(2*i)
		reserves.append([])
		supply.append(0)
		supply_days.append(0)
		passive_recruit_day.append(0)
		tech.append(1)
	for i in CITIES.size():
		owner.append(origin(i))
		journeys.append(-1)
		# Every realm opens with two legions: the capital and its second city.
		var garrison: Array = starter(owner[i]) if i < 32 else []
		army.append(garrison)
		strength.append(full_strength(garrison))
		cells.append([])
		spent.append(false)
		paths.append([])
	for pair in LINKS:
		paths[pair[0]].append(pair[1])
		paths[pair[1]].append(pair[0])

func configure_map(expanded: bool) -> void:
	if ember == expanded: return
	ember = expanded
	divided = false
	guard = -1
	rebel = -1
	relief_used = false
	sites = []
	paths = []
	homes = []
	settlements.clear()
	capitals = []
	var links: Array = LINKS
	if ember:
		var chart: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ember/chart.json"))
		var layout: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/ember/realms.json"))
		# Grades belong to the land, independent of ownership and relocated capitals.
		settlements.resize(chart.cities.size())
		for i in settlements.size():
			settlements[i] = Settlement.VILLAGE_A + i % 3
		for road in chart.roads:
			if road[2]:
				settlements[int(road[0])] = Settlement.FERRY
				settlements[int(road[1])] = Settlement.FERRY
		for faction in layout.realms:
			capitals.append(int(faction.capital))
			for id in [faction.capital] + faction.secondary:
				settlements[int(id)] = Settlement.CITY
		for i in chart.cities.size():
			var title: String = chart.names[i] if settlements[i] == Settlement.CITY else SETTLEMENT_NAMES[settlements[i]]
			sites.append([title, int(chart.cities[i][0]), int(chart.cities[i][1])])
			homes.append(int(layout.owner[i]))
		links = chart.roads
	else:
		sites = CITIES
		for i in 16: capitals.append(i * 2)
		for i in sites.size(): homes.append(origin(i))
	for i in sites.size(): paths.append([])
	for edge in links:
		var a := int(edge[0])
		var b := int(edge[1])
		paths[a].append(b)
		paths[b].append(a)

func start_ember(n: int, level: int, fixed_goals: bool = false) -> void:
	configure_map(true)
	defense = Defense.new()
	divided = true
	civil_attacks = 0
	civil_takes = 0
	owner = homes.duplicate()
	army = []
	action_points.resize(sites.size())
	action_points.fill(DAILY_AP)
	strength = []
	cells = []
	spent = []
	journeys = []
	for i in sites.size():
		army.append([])
		strength.append([])
		cells.append([])
		spent.append(false)
		journeys.append(-1)
	pick(n, level)
	selected = capitals[n]
	var groups = JSON.parse_string(FileAccess.get_file_as_string("res://data/ember/houses.json"))
	for list in [money,reserves,supply,supply_days,passive_recruit_day,tech]:
		list.resize(16)
	capitals.resize(16)
	for id in range(16,HOUSE_SLOTS):
		money.append(AI_START_GOLD)
		reserves.append([])
		supply.append(0)
		supply_days.append(0)
		passive_recruit_day.append(0)
		tech.append(1)
		capitals.append(-1)
	for faction in 16:
		for branch in (1 if faction==player else 3):
			var id: int = faction if branch==0 else FIRST_BRANCH+16*(branch-1)+faction
			for raw in groups[faction][branch]:
				var i := int(raw)
				owner[i]=id
				if settlements[i]==Settlement.CITY: capitals[id]=i
			var seat: int = capitals[id]
			army[seat]=starter(faction)
			strength[seat]=full_strength(army[seat])
	Opening.begin(self, fixed_goals)

const SUFFIXES = [
	["潮商","海盟"],["林卫","鹿团"],["矿盟","炉卫"],["雪庭","冰骑"],
	["海狼","寒帆"],["墨阁","义军"],["影众","鹤庭"],["鹰部","鹿部"],
	["沙盟","驼队"],["修会","夜卫"],["金庭","水师"],["炎骑","沙卫"],
	["藤盟","猎团"],["议会","城邦"],["商团","海卫"],["圣堂","巡卫"]]
var civil_attacks := 0
var civil_takes := 0

func homeland(n: int) -> int:
	return (n-FIRST_BRANCH)%16 if n>=FIRST_BRANCH else n

func branch_id(n: int) -> int:
	return 0 if n<FIRST_BRANCH else 1+(n-FIRST_BRANCH)/16

func local_actor(n: int) -> bool:
	return n in [16,17,18]

func powers() -> Array:
	return range(16)+range(FIRST_BRANCH,HOUSE_SLOTS) if divided else range(16)

func house_title(n: int) -> String:
	if local_actor(n): return ["欠饷守军","叛军","观望城"][n-16]
	var title: String = preload("res://src/war_room.gd").CIVILIZATIONS[homeland(n)]
	return title if n<FIRST_BRANCH else title.left(2)+SUFFIXES[homeland(n)][branch_id(n)-1]

func can_enter(a: int, b: int) -> bool:
	if not ember: return true
	if local_actor(owner[a]) or owner[b]==18: return false
	if local_actor(owner[b]): return day > 5 or owner[a] == player
	return day>5 or owner[a]==owner[b] or (divided and homes[a]==homes[b] and homeland(owner[a])==homeland(owner[b]))

func _local_war():
	civil_attacks=0
	civil_takes=0
	# Rotate initiative within each homeland before each round of orders.
	for turn in DAILY_AP:
		_civil_round(turn)
	news = "第%d日内战 · %d次进攻，%d处易主" % [day,civil_attacks,civil_takes]
	if day == 5:
		news = "第6日外战开放 · 昨日内战%d次进攻" % civil_attacks

func _civil_round(turn: int) -> void:
	for region in 16:
		if region==player: continue
		for slot in 3:
			var n: int = [region,region+19,region+35][(slot+day+region+turn)%3]
			if not owner.has(n): continue
			var best := -INF
			var order := []
			for i in owner.size():
				if owner[i]!=n or not army[i] or spent[i]: continue
				for j in paths[i]:
					if not valid(i,j): continue
					var score := rng.randf()
					if owner[j]!=n:
						if wage_at(i)*2<defense.power(self,j): continue
						score += 6 if army[j] else 4
						if settlements[j]==Settlement.CITY: score+=1.3
					elif paths[j].any(func(k): return homes[k]==region and owner[k]!=n):
						score+=2
					if score>best:
						best=score
						order=[i,j]
			if order:
				var before: int = owner.count(n)
				var enemy_site: bool = owner[order[1]]!=n
				march(order[0],order[1])
				if enemy_site:
					civil_attacks+=1
					civil_takes+=maxi(0,owner.count(n)-before)
			elif turn==0 and forces(n)==0:
				reinforce(n,_capital(n),48)

func enlist_guard() -> bool:
	if not ember or source >= 0 or guard < 0 or owner[guard] != 16: return false
	if target != guard or selected<0 or owner[selected] != player or guard not in paths[selected] or remaining(selected)<1: return false
	if money[player] < Opening.price(self): return false
	_spend(selected,1)
	target = -1
	journeys[selected] = -1
	Opening.claim(self,guard,true)
	_victory()
	return true

func pick(n: int, level: int = 1) -> void:
	player = n
	selected = 2*n
	difficulty = level
	money[player] = START_GOLD[difficulty]

func forces(n):
	var count = reserves[n].size()
	for i in owner.size():
		if owner[i] == n and army[i]: count += 1
	return count

func full_strength(roster: Array) -> Array:
	return roster.map(func(k): return int(catalog.unit(k).count))

# Wages scale with the actual muster. A company always costs at least one gold.
func company_pay(kind: int, alive: int) -> int:
	var full: int = int(catalog.unit(kind).count)
	return maxi(1, ceili(pay[kind] * clampi(alive, 1, full) / float(full)))

func wage_at(site: int) -> int:
	var total := 0
	for j in army[site].size():
		var alive: int = strength[site][j] if j < strength[site].size() else int(catalog.unit(army[site][j]).count)
		total += company_pay(army[site][j], alive)
	return total

func entry_wage(unit: Dictionary) -> int:
	var total := 0
	var alive: Array = unit.get("strength", full_strength(unit.troops))
	for j in unit.troops.size():
		total += company_pay(unit.troops[j], alive[j] if j < alive.size() else int(catalog.unit(unit.troops[j]).count))
	return total

# Reinforcement keeps the wounds of retained companies and musters new ones full.
func _match_strength(old_roster: Array, old_strength: Array, roster: Array) -> Array:
	var pool := []
	for j in old_roster.size():
		pool.append({"kind": old_roster[j], "alive": old_strength[j] if j < old_strength.size() else int(catalog.unit(old_roster[j]).count)})
	var result := []
	for k in roster:
		var alive := int(catalog.unit(k).count)
		for j in pool.size():
			if pool[j].kind == k:
				alive = pool[j].alive
				pool.remove_at(j)
				break
		result.append(alive)
	return result

func replenish_quote(troops: Array, alive: Array) -> int:
	var total := 0
	for j in troops.size():
		var k = troops[j]
		var full := int(catalog.unit(k).count)
		var current := clampi(int(alive[j]) if j < alive.size() else full, 1, full)
		total += (pay[k] - company_pay(k, current)) * REPLENISH_DAYS
	return maxi(0, total * (100 - 15 * strategy_count(2)) / 100)

func _recover_entry(troops: Array, alive: Array) -> Array:
	var result := []
	for j in troops.size():
		var full := int(catalog.unit(troops[j]).count)
		var current := int(alive[j]) if j < alive.size() else full
		result.append(mini(full, current + maxi(1, full * RECOVER_PERCENT / 100)))
	return result

func passive_faction(n: int) -> String:
	return "" if local_actor(n) else str(catalog.cfg.factions[ROSTER[homeland(n)]].id)

func upgrade_cost(n: int) -> int:
	if tech[n] >= 3: return 0
	return maxi(1, TECH_COST[tech[n]] - (30 if passive_faction(n) == "rhine" else 0))

func upgrade_tech(n: int) -> bool:
	var price := upgrade_cost(n)
	if price == 0 or money[n] < price: return false
	money[n] -= price
	tech[n] += 1
	return true

func kinds(n):
	return catalog.cfg.factions[ROSTER[homeland(n)]].recruits

func starter(n):
	var pool = kinds(n).filter(func(k): return catalog.unit(k).tier == 1)
	pool.sort_custom(func(a,b): return pay[a] < pay[b])
	return [pool[0],pool[1],pool[2],pool[0]]

# The map banner shows the army's signature soldier: the largest share of the
# army's purchase value, then the highest unit price. Remaining ties keep the
# first company so the choice stays deterministic.
func standard_bearer(site: int) -> int:
	var best := -1
	var best_share := -1
	var tally := {}
	for k in army[site]:
		tally[k] = tally.get(k, 0) + 1
	for k in tally:
		var share: int = tally[k] * int(catalog.unit(k).cost)
		if share > best_share \
				or (share == best_share and best >= 0 and int(catalog.unit(k).cost) > int(catalog.unit(best).cost)):
			best = k
			best_share = share
	return best

func wage(roster):
	var total = 0
	for k in roster: total += pay[k]
	return total

func upkeep(n):
	var total = 0
	for unit in reserves[n]: total += entry_wage(unit)
	for i in owner.size():
		if owner[i] == n: total += wage_at(i)
	return total

func cost(i,roster):
	var old = army[i].duplicate()
	var bill = 0
	var n: int = owner[i]
	var faction := passive_faction(n)
	var used_discount: bool = passive_recruit_day[n] == day
	for k in roster:
		if k in old: old.erase(k)
		else:
			var u: Dictionary = catalog.unit(k)
			var price := int(u.cost)
			if faction == "peacock" and u.tier == 3:
				price -= floori(price * 0.08)
			if faction == "crowns" and u.tier == 2 and not used_discount:
				price = maxi(0, price - 15)
				used_discount = true
			bill += price
	if faction == "coast":
		for k in old: bill -= floori(int(catalog.unit(k).cost) * 0.9)
	return bill

func site_tax(i: int) -> int:
	if not ember: return TAX
	return MAJOR_TAX if settlements[i] == Settlement.CITY else MINOR_TAX

func base_tax(n: int) -> int:
	if not ember: return owner.count(n) * TAX
	var total := 0
	for i in owner.size():
		if owner[i] == n: total += site_tax(i)
	return total

func income(n: int) -> int:
	var tax := base_tax(n)
	if n == player: tax = tax * (100 + 10 * strategy_count(1)) / 100
	if ember and n == player and day <= 3 and Opening.pending(self):
		tax = maxi(tax, upkeep(n))
	else:
		tax += supply[n]
	match passive_faction(n):
		"pharaoh": tax += 15
		"sultanate": tax += clampi(5 * floori(money[n] / 50.0), 0, 25)
	return tax

func can_recruit(n: int) -> bool:
	if owner.count(n) == 0: return false
	for k in kinds(n):
		if int(catalog.unit(k).cost) <= money[n]: return true
	return false

func strategy_count(kind: int) -> int:
	return strategies.count(kind)

func choose_strategy(kind: int) -> bool:
	if strategy_due == 0 or kind not in range(STRATEGY_NAMES.size()): return false
	strategies.append(kind)
	strategy_due = 0
	_victory()
	return true

func strongest_wage(n: int) -> int:
	var strongest := 0
	for i in owner.size():
		if owner[i] == n: strongest = maxi(strongest, wage_at(i))
	for unit in reserves[n]: strongest = maxi(strongest, entry_wage(unit))
	return strongest

func reason(i,roster):
	if i < 0 or roster.size() > SLOTS: return "编制无效"
	var n = owner[i]
	if roster.any(func(k): return k not in kinds(n)): return "非本国兵种"
	if army[i] == roster: return "未变更"
	if roster.is_empty(): return ""
	if spent[i]: return "今日已行动"
	if not army[i] and forces(n) >= LIMIT: return "已满五军"
	for k in roster:
		if int(catalog.unit(k).tier) > tech[n]:
			return "需升本 · " + catalog.TIER_NAMES[int(catalog.unit(k).tier)]
	if money[n] < cost(i,roster): return "国库不足"
	var excess = upkeep(n)-wage(army[i])+wage(roster)-income(n)
	if n != player and excess > 0 and wage(roster) >= wage(army[i]): return "日税还差 %d 金"%excess
	return ""

func recruit(i,roster):
	if reason(i,roster) != "": return
	var n: int = owner[i]
	money[n] -= cost(i,roster)
	if passive_faction(n) == "crowns":
		var old: Array = army[i].duplicate()
		for k in roster:
			if k in old: old.erase(k)
			elif int(catalog.unit(k).tier) == 2:
				passive_recruit_day[n] = day
				break
	strength[i] = _match_strength(army[i], strength[i], roster)
	army[i] = roster.duplicate()
	cells[i] = []
	spent[i] = true

func remaining(site: int) -> int:
	if site < 0 or not army[site] or spent[site]: return 0
	return action_points[site] if ember else 1

func guarded(site: int) -> bool:
	return not army[site].is_empty() or (ember and defense.present(self,site))

func move_cost(site: int, origin_site: int = -1) -> int:
	var side = owner[origin_site] if origin_site>=0 else player
	return 2 if ember and side!=owner[site] and guarded(site) else 1

func _spend(site: int, cost: int) -> void:
	if not ember:
		spent[site] = true
		return
	action_points[site] = maxi(0,remaining(site)-cost)
	spent[site] = action_points[site] == 0

func valid(a,b):
	return a >= 0 and b in paths[a] and can_enter(a,b) and remaining(a) >= move_cost(b,a) and (owner[a] != owner[b] or not army[b])

func route(a: int, b: int) -> Array:
	if a not in range(sites.size()) or b not in range(sites.size()) or a == b: return []
	var queue := [a]
	var previous := {a:-1}
	var cursor := 0
	while cursor < queue.size():
		var site: int = queue[cursor]
		cursor += 1
		for next in paths[site]:
			if previous.has(next) or not can_enter(site,next): continue
			if next != b and (owner[next] != owner[a] or army[next]): continue
			if next == b and owner[next] == owner[a] and army[next]: continue
			previous[next] = site
			if next == b:
				var result := [b]
				var at := b
				while previous[at] >= 0:
					at = previous[at]
					result.push_front(at)
				return result
			queue.append(next)
	return []

func march_toward(a: int, b: int) -> bool:
	if source >= 0 or end != "" or milestone or strategy_due: return false
	var path := route(a,b)
	if path.size() < 2 or not valid(a,path[1]): return false
	journeys[a] = b
	march(a,path[1])
	return true

func follow_journeys() -> void:
	if source >= 0 or end != "" or milestone or strategy_due: return
	var orders = journeys.duplicate()
	for i in sites.size():
		var final: int = orders[i]
		if final < 0 or journeys[i]!=final: continue
		if i == final or owner[i] != player or not army[i]:
			journeys[i] = -1
			continue
		if spent[i]: continue
		var path := route(i,final)
		if ember and path.size()>1 and owner[path[1]]!=player:
			selected=i
			target=path[1]
			journeys[i]=-1
			news="行军遇敌 · 请查看军情"
			return
		if not march_toward(i,final): journeys[i] = -1
		if source >= 0: return

func march(a,b):
	if source >= 0 or end != "" or milestone or strategy_due or not valid(a,b): return
	source = a
	dest = b
	_spend(a,move_cost(b,a))
	target = -1
	if owner[a]==owner[b] or not guarded(b):
		resolve(owner[a])
		return
	if ember: defense.begin(self,b)
	if player not in [owner[a],owner[b]]:
		var attack:int = wage_at(a) if ember else wage(army[a])
		var guard_power:int = defense.power(self,b) if ember else wage(army[b])
		var chance := 0.48+0.48*(attack-guard_power)/float(maxi(1,attack+guard_power))
		if ember and attack*2<guard_power: chance=0.0
		var won := rng.randf()<chance
		if ember and not won:
			var survivors:=defense.base(self,b)
			var remaining_guard:=full_strength(survivors)
			if defense.damaged.has(b): remaining_guard=defense.damaged[b].duplicate()
			var damage := floori(remaining_guard.size()*attack/float(maxi(1,attack+guard_power)))
			for slot in remaining_guard.size():
				if damage<=0: break
				if remaining_guard[slot]>0:
					remaining_guard[slot]=0
					damage-=1
			defense.record(self,b,remaining_guard)
		resolve(owner[a] if won else owner[b])

func enemy():
	return owner[dest] if owner[source] == player else owner[source]

func _victory():
	var cities = owner.count(player)
	if not cities:
		end = "最后一座城邦失守"
		return
	if ember and Opening.pending(self): Opening.rescue(self)
	if not ember and forces(player) == 0 and not can_recruit(player):
		end = "军团覆灭 · 国库枯竭"
		return
	if cities >= RALLY_CITIES: arms_race = true
	Coalition.update_stage(self)
	for threshold in STRATEGY_CITIES:
		if cities >= threshold and strategies.size() < STRATEGY_CITIES.find(threshold) + 1:
			strategy_due = threshold
			break
	var level = 100 if cities == sites.size() else (50 if cities*2 >= sites.size() else 0)
	if level > achieved:
		achieved = level
		milestone = level
		# Map emblems and campaign.json use different faction orders.
		if level == 50: conquered.emit(ROSTER[player])

func _capital(n):
	if capitals[n] >= 0 and owner[capitals[n]] == n and (not ember or settlements[capitals[n]]==Settlement.CITY): return capitals[n]
	if ember:
		for i in owner.size():
			if owner[i]==n and settlements[i]==Settlement.CITY:
				capitals[n]=i
				return i
	capitals[n] = owner.find(n)
	if capitals[n] < 0: reserves[n].clear()
	return capitals[n]

func rotate(n):
	var home = _capital(n)
	if home < 0 or not reserves[n]: return
	if army[home]:
		reserves[n].append({"troops":army[home],"cells":cells[home],"spent":spent[home],"strength":strength[home]})
		if ember: reserves[n].back().ap = remaining(home)
	var unit = reserves[n].pop_front()
	army[home] = unit.troops
	cells[home] = unit.cells
	strength[home] = unit.get("strength",full_strength(unit.troops))
	spent[home] = unit.spent
	if ember: action_points[home] = unit.get("ap",DAILY_AP)

func fill_capital(n):
	var home = _capital(n)
	if home >= 0 and not army[home]: rotate(n)

func _losses(before: Array, after: Array) -> int:
	var survivors = after.duplicate()
	var losses := 0
	for k in before:
		if k in survivors: survivors.erase(k)
		else: losses += int(catalog.unit(k).cost)
	return losses

func _retreat(n: int, troops: Array, formation: Array, alive: Array = []) -> void:
	var home = _capital(n)
	if home < 0: return
	if troops:
		reserves[n].append({"troops":troops.duplicate(),"cells":formation.duplicate(),"spent":true,"strength":alive.duplicate() if alive.size() == troops.size() else full_strength(troops)})
		fill_capital(n)
	if n == player:
		selected = home
		news = "战败 · %d 队撤回%s" % [troops.size(),sites[home][0]]

# Localize unnamed losses against permanent landmarks, even after a capital moves.
func report_site(i: int) -> String:
	if not ember or settlements[i] == Settlement.CITY: return sites[i][0]
	var here := Vector2(sites[i][1],sites[i][2])
	var nearest := -1
	var delta := Vector2.ZERO
	for j in sites.size():
		if homes[j] != homes[i] or settlements[j] != Settlement.CITY: continue
		var offset := here - Vector2(sites[j][1],sites[j][2])
		if nearest < 0 or offset.length_squared() < delta.length_squared():
			nearest = j
			delta = offset
	var direction: String = ["东","东南","南","西南","西","西北","北","东北"][posmod(roundi(delta.angle()/TAU*8),8)]
	return sites[nearest][0] + direction + sites[i][0]


func resolve(winner: int, forfeited: bool = false, survivors: Array = []) -> void:
	var a = source
	var b = dest
	var attacker = owner[a]
	var defender = owner[b]
	var involved = player in [attacker,defender]
	if ember:
		if survivors.size()==2 and survivors[1].has("guards"):
			defense.record(self,b,survivors[1].guards)
		defense.relief_site=-1
	var original_armies = [army[a].duplicate(),army[b].duplicate()]
	var fought: bool = survivors.size() == 2 or (not army[a].is_empty() and guarded(b))
	var onward: int = journeys[a] if attacker == player else -1
	if survivors.size() == 2:
		army[a] = survivors[0].troops.duplicate()
		cells[a] = survivors[0].cells.duplicate()
		strength[a] = survivors[0].get("alive",full_strength(army[a])).duplicate()
		army[b] = survivors[1].troops.duplicate()
		cells[b] = survivors[1].cells.duplicate()
		strength[b] = survivors[1].get("alive",full_strength(army[b])).duplicate()
	elif winner >= 0:
		var lost: int = b if winner == attacker else a
		army[lost] = []
		cells[lost] = []
		strength[lost] = []
	for side in (2 if fought else 0):
		var nation: int = attacker if side == 0 else defender
		var enemy_site: int = b if side == 0 else a
		match passive_faction(nation):
			"zhendan":
				if winner == nation: money[nation] += 30
			"tsardom":
				if winner >= 0 and winner != nation: money[nation] += 25
			"north_sea":
				money[nation] += mini(30, 5 * maxi(0, original_armies[1-side].size() - army[enemy_site].size()))
	var lost: int = b if winner == attacker else a
	var loser = owner[lost]
	var defeated = army[lost].duplicate() if winner >= 0 else []
	var layout = cells[lost].duplicate() if winner >= 0 else []
	var wounded = strength[lost].duplicate() if winner >= 0 else []
	var loss_index := 1 if lost == b else 0
	var losses := _losses(original_armies[loss_index],defeated) if winner >= 0 else 0
	if winner == attacker:
		army[b] = army[a]
		cells[b] = cells[a]
		strength[b] = strength[a]
		if ember: action_points[b] = action_points[a]
		spent[b] = spent[a]
		owner[b] = attacker
		if ember and attacker!=defender: defense.captured(self,b)
	if winner >= 0:
		army[a] = []
		if ember: action_points[a] = DAILY_AP
		cells[a] = []
		strength[a] = []
		fill_capital(attacker)
		if defender != attacker and not local_actor(defender): fill_capital(defender)
	if involved:
		selected = b if owner[b] == player else owner.find(player)
		news = sites[b][0] + (" · 我军控制" if owner[b] == player else " · 城邦失守")
		if winner < 0:
			selected = a if attacker == player else b
			news = "平局 · 双方原地休整"
	if winner >= 0 and not local_actor(loser) and attacker != defender and (defeated or losses > 0):
		_retreat(loser,defeated,layout,wounded)
	if ember and defender == player and winner == attacker:
		news = report_site(b) + "失守 · " + house_title(attacker) + "占领"
	if ember and local_actor(defender):
		if winner == player: Opening.claim(self,b,false)
		elif winner >= 0 and involved: news = "征讨失利 · 整备后再战"
	elif attacker == player and defender != player and not owner.has(defender): arms_race = true
	if winner >= 0 and loser == player: journeys[lost] = -1
	if attacker == player:
		journeys[a] = -1
		if winner == attacker and onward >= 0 and onward != b and army[b]: journeys[b] = onward
	source = -1
	dest = -1
	_victory()

func _pay_day(n):
	var revenue = income(n)
	for unit in reserves[n]:
		unit.spent = false
		if ember: unit.ap = DAILY_AP
	while money[n]+revenue < upkeep(n):
		var largest = -1
		for i in owner.size():
			if owner[i] == n and army[i] and (largest < 0 or wage_at(i) > wage_at(largest)): largest = i
		if largest < 0: break
		army[largest].pop_back()
		if strength[largest].size(): strength[largest].pop_back()
		if cells[largest].size(): cells[largest].pop_back()
		fill_capital(n)
		if n == player: news = sites[largest][0]+"欠饷 · 减员"
	money[n] += revenue - upkeep(n)
	if supply_days[n] > 0:
		supply_days[n] -= 1
		if supply_days[n] == 0: supply[n] = 0

# Spend only real treasury funds and do not promise more pay than taxes cover.
func reinforce(n,site,wage_cap: int = 0):
	if owner[site] != n or spent[site]: return
	if not army[site] and forces(n)>=LIMIT: return
	var headroom = income(n)-upkeep(n)
	var draft = army[site].duplicate()
	while draft.size() < SLOTS:
		var best = -1
		var score = -1.0
		for k in kinds(n):
			var u = catalog.unit(k)
			if int(u.tier) > tech[n]: continue
			if pay[k]>headroom or cost(site, draft + [k]) > money[n]: continue
			if wage_cap > 0 and wage(draft) + pay[k] > wage_cap: continue
			var value = _rate(u)*rng.randf_range(0.8,1.2)/(1.0+0.25*draft.count(k))
			if draft.size()<6 and u.tier>1: value *= 0.35
			if value > score:
				score = value
				best = k
		if best < 0: break
		draft.append(best)
		headroom -= pay[best]
	if draft.size()>army[site].size(): recruit(site,draft)

func next_day():
	if source >= 0 or end != "" or milestone or strategy_due: return
	target = -1
	news = ""
	spent.fill(false)
	if ember: action_points.fill(DAILY_AP)
	if divided and day <= 5:
		_local_war()
		# Build up an existing siege army out of the house's own income.
		for i in owner.size():
			var n:int=owner[i]
			if n==player or local_actor(n) or not army[i]: continue
			if paths[i].any(func(j):return homes[j]==homes[i] and owner[j]!=n):
				spent[i]=false
				reinforce(n,i)
		spent.fill(false)
		action_points.fill(DAILY_AP)
	for n in powers():
		if ember and not divided and day <= 5 and n != player: continue
		_pay_day(n)
	day += 1
	if ember:
		defense.recover(self)
		Opening.advance(self)
	# Wounded companies muster a little every day; AI factions unlock tiers on schedule.
	for i in sites.size():
		if army[i]: strength[i] = _recover_entry(army[i], strength[i])
	for n in powers():
		for unit in reserves[n]:
			unit.strength = _recover_entry(unit.troops, unit.get("strength", full_strength(unit.troops)))
		if n != player:
			while tech[n] < 3 and day >= AI_TECH_DAYS[difficulty][tech[n]]: tech[n] += 1
	_victory()
	if end != "" or strategy_due: return
	if ember and day <= 5:
		follow_journeys()
		return
	Coalition.rally(self)
	Coalition.harass(self)
	# Rotate movement, but let every economy muster as it accumulates funds.
	for n in powers():
		if n == player or not owner.has(n): continue
		var vacant = []
		var active = []
		for i in owner.size():
			if owner[i] != n: continue
			if not army[i]: vacant.append(i)
			elif army[i].size()<SLOTS: active.append(i)
		var desired = clampi(owner.count(n)/6,1,LIMIT)
		if vacant and forces(n)<desired:
			reinforce(n,vacant[rng.randi_range(0,vacant.size()-1)])
		elif active and (day+n)%3 != 0:
			reinforce(n,active[rng.randi_range(0,active.size()-1)])
	# Coalition fronts replace the normal rotation within the same daily march budget.
	if Coalition.active(self):
		for n in Coalition.mobilize(self):
			var order := Coalition.order(self, n)
			if order:
				march(order[0], order[1])
				if source >= 0 or end != "":
					break
		if source < 0: follow_journeys()
		return
	var actors = powers().filter(func(id): return id!=player and owner.has(id)) if divided else powers()
	if actors.is_empty(): return
	var budget: int = mini(actors.size(),MARCH_BUDGET[difficulty]*(3 if divided else 1))
	for turn in (DAILY_AP if ember else 1):
		_ai_round(actors,budget)
		if source >= 0 or end != "" or strategy_due or milestone: return
	follow_journeys()

func _ai_round(actors: Array, budget: int) -> void:
	for offset in budget:
		var n = actors[((day - 2) * budget + offset) % actors.size()]
		if n == player or not owner.has(n): continue
		var options = []
		var moves = []
		for i in owner.size():
			if owner[i] != n or not army[i] or spent[i]: continue
			for j in paths[i]:
				if not valid(i,j): continue
				if owner[j] == n: moves.append([i,j])
				elif divided or day > PROTECTED_DAYS[difficulty] or owner[j] != player: options.append([i,j])
		var order = []
		var best_score := -INF
		for candidate in options:
			var a: int = candidate[0]
			var b: int = candidate[1]
			var attack_wage: int = wage_at(a) if ember else wage(army[a])
			var guard: int = defense.power(self,b) if ember else wage(army[b])
			if guard > 0 and attack_wage * 2 < guard: continue
			var score: float = 1000.0 if guard == 0 else 500.0 + attack_wage - guard
			if capitals[n] == a and paths[a].any(func(k): return owner[k] != n and army[k]): score -= 2000
			score += rng.randf() * 20
			if score > best_score:
				best_score = score
				order = candidate
		if order.is_empty() and moves: order = moves[rng.randi_range(0,moves.size()-1)]
		if order:
			march(order[0],order[1])
			if source >= 0 or end != "": return
