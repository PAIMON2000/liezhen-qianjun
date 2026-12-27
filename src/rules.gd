extends RefCounted

const ZONE = Rect2(20,10,520,600)
const LABELS = ["疏","常","密"]
const FORMAT = 1
var cfg: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rules.json"))

func roster() -> Array:
	# BP 可按相同接口传入兵种 ID。外观不进入战斗数据。
	return cfg.roster

func strength() -> int:
	var total=0
	for k in 5: total+=int(stats(k).count)
	return total

func stats(k:int) -> Dictionary:
	return cfg.units[roster()[k % 5]]

func setup(enemy:int=0) -> Dictionary:
	return {"format":FORMAT,"rules":cfg.version,"seed":int(cfg.seed),"enemy":enemy,
		"slots":cfg.home.duplicate(true)+cfg.away[enemy].duplicate(true),"override":{}}

func trial(i:int,b:bool) -> Dictionary:
	var plan = setup()
	var t = cfg.trials[i]
	var value = t.b if b else t.a
	match t.field:
		"x": plan.slots[t.team][0] = value
		"density": plan.slots[t.team][2] = value
		"reach": plan.override[roster()[t.team]] = value
	return plan

func reach(plan:Dictionary,k:int) -> float:
	return plan.override.get(roster()[k%5],stats(k).reach)

func center(plan:Dictionary,k:int) -> Vector2:
	var s = plan.slots[k]
	return Vector2(s[0],s[1])

func spacing(plan:Dictionary,k:int) -> float:
	return cfg.spacing[plan.slots[k][2]]

func offsets(plan:Dictionary,k:int) -> PackedVector2Array:
	var u = stats(k)
	var n = int(u.files)
	var rows = ceili(u.count/u.files)
	var pts = PackedVector2Array()
	for i in int(u.count):
		pts.append(Vector2((rows-1)*0.5-floori(float(i)/n),i%n-(n-1)*0.5)*spacing(plan,k))
	return pts

func footprint(plan:Dictionary,k:int) -> Rect2:
	var u = stats(k)
	var size = Vector2(ceil(u.count/u.files)-1,u.files-1)*spacing(plan,k)+Vector2.ONE*cfg.radius*2
	return Rect2(center(plan,k)-size/2,size)

func conflict(plan:Dictionary,k:int) -> String:
	var box = footprint(plan,k)
	var side = 0 if k<5 else 5
	if not Rect2(ZONE.position+Vector2(640 if side else 0,0),ZONE.size).encloses(box):
		return "队形超出部署区"
	for j in range(side,side+5):
		if j!=k and footprint(plan,j).intersects(box):
			return "与%s队重叠" % stats(j).name
	return ""

func valid(p:Variant) -> bool:
	if not p is Dictionary or p.get("format")!=FORMAT or p.get("rules")!=cfg.version or p.get("seed")!=cfg.seed:
		return false
	if not p.get("slots") is Array or p.slots.size()!=10 or p.get("enemy") not in [0,1,0.0,1.0]:
		return false
	if p.get("override")!={} and p.get("override")!=trial(2,true).override and p.get("override")!=trial(2,false).override:
		return false
	for s in p.slots:
		if not s is Array or s.size()!=3: return false
		for v in s:
			if typeof(v) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(v) or v!=floor(v): return false
		if s[2]<0 or s[2]>2: return false
	for k in 10:
		if conflict(p,k)!="": return false
	return true

func soldiers(plan:Dictionary,k:int) -> PackedVector2Array:
	var pts = offsets(plan,k)
	for i in pts.size():
		pts[i] = center(plan,k)+pts[i]*(1 if k<5 else -1)
	return pts

func prediction(plan:Dictionary,k:int) -> Dictionary:
	var best = INF
	var enemy = -1
	var a:Vector2
	var b:Vector2
	var ours = soldiers(plan,k)
	for j in range(5,10):
		for q in soldiers(plan,j):
			for p in ours:
				var d = p.distance_squared_to(q)
				if d<best:
					best = d
					enemy = j
					a=p
					b=q
	return {"k":enemy,"from":a,"to":b,"gap":sqrt(best)-reach(plan,k)}
