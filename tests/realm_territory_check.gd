extends SceneTree

const Realm = preload("res://src/realm.gd")
const Territory = preload("res://src/realm_territory.gd")
const Chart = preload("res://skins/realm_chart.gd")
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	var ok := _run()
	print("Realm territory failures ", failures)
	quit(failures if ok else 1)


func _component(t, start: int) -> Array:
	var w: int = Territory.WIDTH
	var h: int = Territory.HEIGHT
	var seen := PackedByteArray()
	seen.resize(w * h)
	var stack: Array[int] = [start]
	seen[start] = 1
	var cells: Array = []
	while not stack.is_empty():
		var i: int = stack.pop_back()
		cells.append(i)
		var x := i % w
		var y := i / w
		if x > 0 and seen[i - 1] == 0 and t.ids[i - 1] > 0:
			seen[i - 1] = 1
			stack.append(i - 1)
		if x + 1 < w and seen[i + 1] == 0 and t.ids[i + 1] > 0:
			seen[i + 1] = 1
			stack.append(i + 1)
		if y > 0 and seen[i - w] == 0 and t.ids[i - w] > 0:
			seen[i - w] = 1
			stack.append(i - w)
		if y + 1 < h and seen[i + w] == 0 and t.ids[i + w] > 0:
			seen[i + w] = 1
			stack.append(i + w)
	return cells


func _owners_in_land(t, r, cells: Array) -> Dictionary:
	var owners := {}
	for i in cells:
		var o: int = r.owner[t.ids[i] - 1]
		owners[o] = owners.get(o, 0) + 1
	return owners


# 每座城用独立小方块表示。顶端留三个相邻的辖区，覆盖两种边界。
func _sample() -> PackedByteArray:
	var ids := PackedByteArray()
	ids.resize(Territory.WIDTH * Territory.HEIGHT)
	for i in Realm.CITIES.size():
		var center := Vector2i(Chart.site(i))
		for y in range(center.y - 5, center.y + 6):
			for x in range(center.x - 5, center.x + 6):
				ids[y * Territory.WIDTH + x] = i + 1
	for y in range(1, 10):
		for x in range(1, 28):
			ids[y * Territory.WIDTH + x] = 1 + (x - 1) / 9
	return ids


func _interior(t, city_id: int) -> int:
	var w: int = Territory.WIDTH
	for i in range(w + 1, t.ids.size() - w - 1):
		if t.ids[i] == city_id and t.ids[i - 1] == city_id and t.ids[i + 1] == city_id \
				and t.ids[i - w] == city_id and t.ids[i + w] == city_id:
			return i
	return -1


func _run() -> bool:
	var r := Realm.new()
	var chart := Vector2i(Territory.WIDTH, Territory.HEIGHT)
	var sample := _sample()
	var t := Territory.new(sample)
	var malformed := sample.duplicate()
	malformed[0] = 97
	_check(Territory.new(malformed).sync(r.owner, chart) == null, "reject unknown cities")
	_check(Territory.new(PackedByteArray()).sync(r.owner, chart) == null, "reject empty index")
	_check(t.sync([], chart) == null, "reject missing owners")
	var tex: ImageTexture = t.sync(r.owner, chart)
	_check(tex != null, "overlay texture is built")
	if tex == null:
		return false
	_check(t.ids.size() == Territory.WIDTH * Territory.HEIGHT, "region index loaded")
	_check(tex.get_size() == Vector2(chart), "overlay matches chart size")

	var land := 0
	var known := PackedByteArray()
	known.resize(97)
	for i in t.ids.size():
		var id: int = t.ids[i]
		if id > 0:
			land += 1
			if id > 96:
				_check(false, "city index out of range")
				break
			known[id] = 1
	var total := 0
	for c in t.counts:
		total += c
	_check(land == total and land == 96 * 121 + 27 * 9, "every land pixel has an owner and a centroid count")
	var used := 0
	for k in range(1, 97):
		used += known[k]
	_check(used == 96, "all 96 cities have a territory")

	# 水面与边界需要保持不同的透明度，连通区域只合并陆地。
	var water := tex.get_image().get_pixel(0, 0)
	_check(water.a8 == 0, "water remains transparent")
	var strip := _component(t, Territory.WIDTH + 1)
	_check(strip.size() == 27 * 9 and _owners_in_land(t, r, strip).size() == 2,
		"adjoining provinces keep their owners")
	_check(tex.get_image().get_pixel(9, 5).a8 == Territory.PROV_ALPHA, "provincial border")
	_check(tex.get_image().get_pixel(18, 5).a8 == Territory.NAT_ALPHA, "national border")
	var island_site := Vector2i(Chart.site(13))
	var island := _component(t, island_site.y * Territory.WIDTH + island_site.x)
	var island_owners := _owners_in_land(t, r, island)
	_check(island.size() == 121 and island_owners.size() == 1 and island_owners.has(r.owner[13]),
		"water isolates an island from every other province")

	# 每座城的坐标点都是自己的辖区；城徽（点击框）大小的核心圈里不能出现别城的地。
	var wrong_center := 0
	var bad_core := 0
	for i in r.CITIES.size():
		var cx: float = float(r.CITIES[i][1])
		var cy: float = float(r.CITIES[i][2])
		if t.ids[int(cy) * Territory.WIDTH + int(cx)] != i + 1:
			wrong_center += 1
		var rad: float = Chart.town_width(i) * 0.5 + 4.0
		for y in range(maxi(0, int(floor(cy - rad))), mini(Territory.HEIGHT, int(ceil(cy + rad)) + 1)):
			for x in range(maxi(0, int(floor(cx - rad))), mini(Territory.WIDTH, int(ceil(cx + rad)) + 1)):
				if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= rad * rad:
					var own: int = t.ids[y * Territory.WIDTH + x]
					if own != 0 and own != i + 1:
						bad_core += 1
	_check(wrong_center == 0, "every settlement coordinate is in its own city's territory")
	_check(bad_core == 0, "no city border cuts through a settlement's core circle")

	# 跨阵营的道路不穿第三国国境（同国顺路经过本国别的城不算越境）。
	var hostile_road := 0
	for link in Realm.LINKS:
		var a: int = link[0]
		var b: int = link[1]
		if r.owner[a] == r.owner[b]:
			continue
		for point in Chart.route(a, b):
			var xi: int = roundi(point.x)
			var yi: int = roundi(point.y)
			if xi < 0 or xi >= Territory.WIDTH or yi < 0 or yi >= Territory.HEIGHT:
				continue
			var identity: int = t.ids[yi * Territory.WIDTH + xi]
			if identity == 0:
				continue
			var city: int = identity - 1
			if city != a and city != b and r.owner[city] != r.owner[a] and r.owner[city] != r.owner[b]:
				hostile_road += 1
	_check(hostile_road == 0, "no road between two countries crosses a third country's territory")

	# 贴图内容：内陆地像素是阵营色 + 0.42 透明度；改归属后重画、换色、缓存失效。
	var probe := _interior(t, t.ids[island[0]])
	_check(probe >= 0, "found an interior pixel")
	if probe >= 0:
		var o: int = r.owner[t.ids[probe] - 1]
		var img := tex.get_image()
		var c := img.get_pixel(probe % Territory.WIDTH, probe / Territory.WIDTH)
		var wash: Color = Territory.WASH_BY_OWNER[o]
		_check(c.r8 == wash.r8 and c.g8 == wash.g8 and c.b8 == wash.b8,
			"interior pixel uses the owner's wash colour")
		_check(c.a8 == Territory.TINT_ALPHA, "interior pixel uses the tint alpha")

	var captured := _interior(t, 37)  # 金梨：开局属橡泉（owner 1）
	_check(captured >= 0, "found Jinli interior")
	if captured >= 0:
		var old_o: int = r.owner[36]
		_check(old_o == 1, "Jinli starts under Xiangquan")
		var before := tex.get_image().get_pixel(captured % Territory.WIDTH, captured / Territory.WIDTH)
		var old_centres := t.centers.duplicate()
		var old_counts := t.counts.duplicate()
		r.owner[36] = 0
		var tex2: ImageTexture = t.sync(r.owner, chart)
		_check(tex2 != tex, "a changed owner rebuilds the overlay")
		var moved := 0
		for i in t.ids.size():
			if t.ids[i] == 37:
				moved += 1
		_check(moved > 100 and t.counts[0] == old_counts[0] + moved \
				and t.counts[old_o] == old_counts[old_o] - moved,
			"territory pixel counts follow the captured city")
		_check(t.centers[0] != old_centres[0], "faction centroid follows the new territory")
		var after := tex2.get_image().get_pixel(captured % Territory.WIDTH, captured / Territory.WIDTH)
		var wash2: Color = Territory.WASH_BY_OWNER[0]
		_check(after.r8 == wash2.r8 and after.g8 == wash2.g8 and after.b8 == wash2.b8,
			"captured city's interior pixel changes to the new owner's wash colour")
		_check(after.a8 == Territory.TINT_ALPHA, "captured interior keeps the tint alpha")
		_check(before.a8 == Territory.TINT_ALPHA or before.a8 == Territory.PROV_ALPHA, "before pixel was painted")
		_check(t.sync(r.owner, chart) == tex2, "unchanged owners reuse the cached texture")
		var wide: ImageTexture = t.sync(r.owner, Vector2i(1860, 840))
		_check(wide != null and wide.get_size() == Vector2(1860, 840), "overlay resizes to the runtime chart texture")
	return failures == 0
