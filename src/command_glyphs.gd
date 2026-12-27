extends RefCounted

const NAMES = ["menu","coin","lock","check", "book","policies","toggle_flags","mini_map",
	"tools_unfold","tools_fold","play","pause", "stamina","undo","settings","hourglass",
	"ai","lan","pve","remote", "crown","history","star","heart",
	"sound","mute","wheat","snow", "cloud","pennant","guard","seal",
	"hidden_formation","muster","battle_stats","toggle_marks","toggle_marks_on"]
const LEVELS = [9,12,14,16,18,20,24,32]
const TILE = 32
const ROWS = 3
const ALIASES = {"gear":"settings","gold":"coin","upgrade":"muster","back":"tools_fold","next":"tools_unfold"}

static func cell(index: int, level: int) -> Rect2i:
	return Rect2i(index%16*TILE,(level*ROWS+floori(index/16.0))*TILE,TILE,TILE)

const ATLAS := "res://src/mist_symbols.png"
var sheet: Image
var cache := {}

func has_symbol(key: String) -> bool:
	return ALIASES.has(key) or key in NAMES

func sample(key: String, extent: int) -> Texture2D:
	key = ALIASES.get(key,key)
	var handle := key + str(extent)
	if cache.has(handle): return cache[handle]
	var level := 0
	while level+1 < LEVELS.size() and LEVELS[level] < extent: level += 1
	if sheet == null:
		# The exported PCK has an imported texture. A fresh native checkout has the PNG.
		sheet = load(ATLAS).get_image() if ResourceLoader.exists(ATLAS) else Image.load_from_file(ATLAS)
	var image := sheet.get_region(cell(NAMES.find(key), level))
	image = image.get_region(image.get_used_rect())
	var size := Vector2(image.get_size())
	var dims := (size*extent/maxf(size.x,size.y)).round().max(Vector2.ONE)
	if dims != size:
		image.resize(int(dims.x),int(dims.y),Image.INTERPOLATE_NEAREST)
	cache[handle] = ImageTexture.create_from_image(image)
	return cache[handle]

func draw(g,key: String,center: Vector2,amount: float,tint:=Color.WHITE, fill:=1.0):
	var s: float = g.scale.x
	var texture := sample(key,maxi(1,roundi(amount)))
	var src := texture.get_size()
	var size := (src*s).round()
	var at := (center*s-size/2).round()
	var slice := roundf(size.y*(1.0-fill))
	if slice >= size.y: return
	var start := Vector2(0,slice)
	g.draw_texture_rect_region(texture,Rect2((at+start)/s,(size-start)/s),Rect2(start*src/size,(size-start)*src/size),tint)
