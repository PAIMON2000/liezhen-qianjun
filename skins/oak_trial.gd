extends "res://skins/fort_landscape.gd"

# Presentation only. Geometry and pathfinding belong to FieldFeatures.
const ENABLED := true
const Features = preload("res://src/field_features.gd")
# Atlas row, ground, visual family.
const STYLES := {
	"白桅亲兵": [1,"9fc8ae","A"],
	"橡泉铁骑": [0,"a9bc39","A"],
	"铜砧佣兵": [2,"bead70","A"],
	"凛河近卫": [4,"becfdb","B"],
	"鲸湾狂斧": [5,"96b6b3","B"],
	"照川禁军": [8,"9ec3a0","A"],
	"千羽刀众": [9,"a0b58a","C"],
	"苍原狼骑": [6,"829078","B"],
	"月泉行商": [3,"dcb97d","A"],
	"暮钟边军": [7,"969aa0","B"],
	"莲华冠军": [10,"76b99c","A"],
	"赤棘侍卫": [12,"195738","C"],
	"青蔓翠卫": [11,"498558","C"],
	"绛石方阵": [13,"a99980","C"],
	"曙港舰队": [14,"7daea0","C"],
	"白烛卫队": [15,"9aa5ad","B"]
}
const FIELDS := [
	"res://skins/oak_trial/field_0.png",
	"res://skins/oak_trial/field_1.png",
	"res://skins/oak_trial/field_2.png",
	"res://skins/oak_trial/field_3.png",
	"res://skins/oak_trial/field_4.png",
	"res://skins/oak_trial/field_5.png",
	"res://skins/oak_trial/field_6.png",
	"res://skins/oak_trial/field_7.png",
	"res://skins/oak_trial/field_8.png",
	"res://skins/oak_trial/field_9.png",
	"res://skins/oak_trial/field_10.png",
	"res://skins/oak_trial/field_11.png",
	"res://skins/oak_trial/field_12.png",
	"res://skins/oak_trial/field_13.png",
	"res://skins/oak_trial/field_14.png",
	"res://skins/oak_trial/field_15.png"
]
var faction := "橡泉铁骑"
var autumn := preload("res://skins/autumn/fort.gd").new()
var ground: Texture2D
const Harvest = preload("res://skins/harvest/field.gd")
var landscape_art := Harvest.new()
var _policy_backdrops := {}

func _init():
	autumn.scenery = landscape_art

func policy_backdrop(name: String) -> Texture2D:
	if not STYLES.has(name):
		return null
	var row: int = STYLES[name][0]
	if not _policy_backdrops.has(row):
		var source: Texture2D = load(FIELDS[row])
		var image := source.get_image()
		var span := (Vector2(image.get_size()) * 0.30).round()
		var position := ((Vector2(image.get_size()) - span) * 0.5).round()
		var crop := image.get_region(Rect2i(Vector2i(position), Vector2i(span)))
		crop.resize(192, 128, Image.INTERPOLATE_LANCZOS)
		# Bring each field into a narrow, muted value range behind the units.
		# Keep its own material and marks rather than tinting a generic sky.
		for y in crop.get_height():
			for x in crop.get_width():
				var color := crop.get_pixel(x, y)
				color.s *= 0.52
				color.v = lerpf(0.35, 0.59, color.v) * lerpf(0.88, 1.0, float(y) / 127.0)
				crop.set_pixel(x, y, color)
		# The same regional vegetation group used on the battlefield frames
		# the quiet upper corner. Keep it faint and leave the ground line free.
		var group_atlas: Texture2D = load("res://skins/oak_trial/groups.png")
		var group_origin := Vector2i((row % 2) * 512 + 256, (row >> 1) * 256)
		var foliage := group_atlas.get_image().get_region(Rect2i(group_origin, Vector2i(256, 256)))
		var bounds := foliage.get_used_rect()
		if bounds.has_area():
			foliage = foliage.get_region(bounds)
			var ratio := minf(78.0 / foliage.get_width(), 44.0 / foliage.get_height())
			foliage.resize(maxi(1, roundi(foliage.get_width() * ratio)), maxi(1, roundi(foliage.get_height() * ratio)), Image.INTERPOLATE_LANCZOS)
			for y in foliage.get_height():
				for x in foliage.get_width():
					var color := foliage.get_pixel(x, y)
					color.s *= 0.55
					color.v *= 0.61
					color.a *= 0.55
					foliage.set_pixel(x, y, color)
			crop.blend_rect(foliage, Rect2i(Vector2i.ZERO, foliage.get_size()), Vector2i(0, 1))
		_policy_backdrops[row] = ImageTexture.create_from_image(crop)
	return _policy_backdrops[row]

static func active(index: int) -> bool:
	return ENABLED and Features.is_fort(index)

func grass() -> Color:
	return Color(STYLES[faction][1])

func select(name: String) -> bool:
	if name == faction or not STYLES.has(name):
		return false
	faction = name
	ground = null
	return true

# Overview and live camera use the same layout, each drawn once at its own resolution.
func paint(canvas, _meadow: Texture2D, _offset := Vector2.ZERO) -> void:
	detail(canvas,canvas.terrain,Model.BATTLEFIELD,true)

func detail(canvas, terrain, arena: Rect2, overview := false) -> void:
	var row: int = STYLES[faction][0]
	if terrain.map_index == 10 and autumn.enabled:
		autumn.theme_row = row
		autumn.draw(canvas,terrain,arena,overview)
		return
	if not ground: ground = load(FIELDS[row])
	canvas.draw_texture_rect(ground,arena,false)
	Harvest.paint_light(canvas,arena,row,.83 if row==0 else (.72 if row in [8,9,10,11] else .56))
	landscape_art.draw(canvas,terrain,arena,overview,row)
