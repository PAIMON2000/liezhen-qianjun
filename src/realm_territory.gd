extends RefCounted

# 辖区着色。索引由调用方提供，0 为水面，其余为从 1 开始的城市编号。
const WIDTH := 1240
const HEIGHT := 560
const TINT_ALPHA := 107
const NAT_ALPHA := 232
const PROV_ALPHA := 94
const INK := Color8(41, 28, 18)
# 按城市归属序号排列。
const WASH_BY_OWNER := [
	Color("d96f8f"), Color("3f86d8"), Color("d9a441"), Color("7fa3d6"),
	Color("2f9db5"), Color("d85745"), Color("936bc0"), Color("d68a2c"),
	Color("3d9a6b"), Color("b45c9e"), Color("23a79c"), Color("6f7de0"),
	Color("8bad3a"), Color("a63d4a"), Color("dd8556"), Color("9b98c4"),
]

var ids := PackedByteArray()
var texture: ImageTexture
var centers := PackedVector2Array()
var counts := PackedInt32Array()
var _sig := -1
var _chart_size := Vector2i.ZERO


func _init(regions: PackedByteArray) -> void:
	if regions.size() != WIDTH * HEIGHT:
		return
	for id in regions:
		if id > 96:
			return
	ids = regions.duplicate()


func sync(owner: Array, chart_px: Vector2i) -> ImageTexture:
	if ids.is_empty() or owner.size() != 96 or chart_px.x <= 0 or chart_px.y <= 0:
		return null
	var sig := 17
	for v in owner:
		if v < 0 or v >= WASH_BY_OWNER.size():
			return null
		sig = (sig * 31 + int(v) + 1) & 0x7fffffff
	if texture != null and sig == _sig and chart_px == _chart_size:
		return texture
	_chart_size = chart_px
	_sig = sig
	texture = _paint(owner, chart_px)
	return texture


func _paint(owner: Array, chart_px: Vector2i) -> ImageTexture:
	var wr := PackedByteArray()
	var wg := PackedByteArray()
	var wb := PackedByteArray()
	for c in WASH_BY_OWNER:
		wr.append(c.r8)
		wg.append(c.g8)
		wb.append(c.b8)
	var ink_r: int = INK.r8
	var ink_g: int = INK.g8
	var ink_b: int = INK.b8
	var n := WIDTH * HEIGHT
	var buf := PackedByteArray()
	buf.resize(n * 4)
	var w := WIDTH
	var h := HEIGHT
	var sx := PackedFloat64Array()
	var sy := PackedFloat64Array()
	var cnt := PackedInt32Array()
	sx.resize(16)
	sy.resize(16)
	cnt.resize(16)
	for y in h:
		var row := y * w
		for x in w:
			var i := row + x
			var id := ids[i]
			if id == 0:
				continue
			var j := i * 4
			var o: int = owner[id - 1]
			buf[j] = wr[o]
			buf[j + 1] = wg[o]
			buf[j + 2] = wb[o]
			buf[j + 3] = TINT_ALPHA
			sx[o] += x
			sy[o] += y
			cnt[o] += 1
			# 只查右、下邻居，边界就落在靠左/上的一格上（1 个逻辑像素）。
			var national := false
			var province := false
			if x + 1 < w:
				var rid := ids[i + 1]
				if rid != 0 and rid != id:
					if owner[rid - 1] != o:
						national = true
					else:
						province = true
			if not national and y + 1 < h:
				var did := ids[i + w]
				if did != 0 and did != id:
					if owner[did - 1] != o:
						national = true
					else:
						province = true
			if national:
				buf[j] = ink_r
				buf[j + 1] = ink_g
				buf[j + 2] = ink_b
				buf[j + 3] = NAT_ALPHA
			elif province:
				buf[j] = ink_r
				buf[j + 1] = ink_g
				buf[j + 2] = ink_b
				buf[j + 3] = PROV_ALPHA
	centers.resize(16)
	counts = cnt
	for o in 16:
		centers[o] = Vector2(sx[o] / cnt[o], sy[o] / cnt[o]) if cnt[o] > 0 else Vector2.ZERO
	var img := Image.create_from_data(w, h, false, Image.FORMAT_RGBA8, buf)
	if chart_px.x != w or chart_px.y != h:
		img.resize(chart_px.x, chart_px.y, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)
