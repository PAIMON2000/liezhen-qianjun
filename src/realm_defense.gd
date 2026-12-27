extends RefCounted

# Local defenders have no campaign company IDs. Slots persist through wounds,
# not through changes of ownership. The elite relief is per original homeland.
const FIELD_CAP := 24
const RELIEF := 4
var damaged := {}
var used := []
var relief_site := -1
var _templates := {}

func base(r,site:int) -> Array:
	if not r.ember or site<0 or r.local_actor(r.owner[site]): return []
	var home:int = r.homeland(r.owner[site])
	var kind:int = r.settlements[site]
	var key := Vector2i(home,kind)
	if not _templates.has(key):
		var city:bool = kind==r.Settlement.CITY
		var size := 4 if city or kind==r.Settlement.FERRY else 2
		_templates[key] = _pool(r,home,2 if city else 1,size)
	return _templates[key]

func _pool(r,home:int,tier:int,size:int) -> Array:
	var pool:Array = r.kinds(home).filter(func(k):return r.catalog.unit(k).tier==tier)
	if pool.is_empty(): pool=r.starter(home)
	var result := []
	for j in size: result.append(pool[j%pool.size()])
	return result

func last_stand(r,site:int) -> bool:
	if not r.ember or site<0 or r.local_actor(r.owner[site]) or r.settlements[site]!=r.Settlement.CITY: return false
	if site==relief_site: return true
	var home:int = r.homes[site]
	if home in used or r.homeland(r.owner[site])!=home: return false
	for i in r.owner.size():
		if i==site or r.homes[i]!=home or r.settlements[i]!=r.Settlement.CITY: continue
		if r.owner[i]==18 or (not r.local_actor(r.owner[i]) and r.homeland(r.owner[i])==home): return false
	return true

func begin(r,site:int):
	if last_stand(r,site):
		relief_site=site
		used.append(r.homes[site])

func present(r,site:int) -> bool:
	if base(r,site).is_empty(): return false
	return not damaged.has(site) or damaged[site].any(func(n):return n>0) or last_stand(r,site)

func roster(r,site:int) -> Array:
	var result := []
	var kinds := base(r,site)
	for slot in kinds.size():
		var k:int=kinds[slot]
		var alive:int=damaged[site][slot] if damaged.has(site) else r.catalog.unit(k).count
		if alive>0: result.append({"kind":k,"alive":alive,"slot":slot})
	if last_stand(r,site):
		for k in _pool(r,r.homes[site],3,RELIEF):
			result.append({"kind":k,"alive":int(r.catalog.unit(k).count),"slot":-1})
	return result

func power(r,site:int) -> int:
	var total:int=r.wage_at(site)
	for entry in roster(r,site):
		total+=r.company_pay(entry.kind,entry.alive)
	return total

func captured(r,site:int):
	if not r.ember: return
	damaged.erase(site)
	var empty := []
	empty.resize(base(r,site).size())
	empty.fill(0)
	if empty: damaged[site]=empty

func record(r,site:int,alive:Array):
	var size:=base(r,site).size()
	if size>0 and alive.size()==size: damaged[site]=alive.duplicate()

func recover(r):
	for site in damaged.keys():
		var kinds:=base(r,site)
		if not kinds:
			damaged.erase(site)
			continue
		var full:Array=r.full_strength(kinds)
		for j in kinds.size():
			if damaged[site][j]<full[j]:
				damaged[site][j]=full[j]
				break
		if damaged[site]==full: damaged.erase(site)

func encode() -> Dictionary:
	var rows := []
	for i in damaged: rows.append([i,damaged[i]])
	return {"damage":rows,"used":used,"relief":relief_site}

func decode(r,data:Dictionary,raw,legacy_muster := false) -> bool:
	if not raw is Dictionary: return false
	var rows=raw.get("damage",[])
	var nations=raw.get("used",[])
	var active=raw.get("relief",-1)
	if not rows is Array or rows.size()>data.owner.size() or not nations is Array or nations.size()>16: return false
	if not _integer(active,-1,data.owner.size()-1): return false
	r.owner=data.owner
	for n in nations:
		if not _integer(n,0,15) or int(n) in used: return false
		used.append(int(n))
	relief_site=int(active)
	if relief_site>=0 and (data.dest!=relief_site or r.homes[relief_site] not in used or r.settlements[relief_site]!=r.Settlement.CITY): return false
	for row in rows:
		if not row is Array or row.size()!=2 or not _integer(row[0],0,data.owner.size()-1) or not row[1] is Array: return false
		var site:=int(row[0])
		var kinds:=base(r,site)
		if site in damaged or kinds.size()!=row[1].size() or not kinds: return false
		var alive:=[]
		for j in kinds.size():
			var unit: Dictionary = r.catalog.unit(kinds[j])
			var saved_count := int(unit.get("previous_count", unit.count) if legacy_muster else unit.count)
			if not _integer(row[1][j],0,saved_count): return false
			var remaining := int(row[1][j])
			alive.append(0 if remaining == 0 else maxi(1, roundi(float(remaining) * unit.count / saved_count)))
		damaged[site]=alive
	return true

func _integer(n,low:int,high:int) -> bool:
	return (n is float or n is int) and n>=low and n<=high and n==int(n)
