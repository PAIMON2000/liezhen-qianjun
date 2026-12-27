extends RefCounted

# Hand-authored 16 px UI sprites. Facing right. Team dye uses Pixels.HOME/AWAY.
# h/s/m/d = steel and linen, y/o/b = gold, a/r = vermilion, 1..4 = uniform.
const PALETTE := {
	"k": "1b1422", "d": "454054", "m": "857a79", "s": "d9ccaf", "h": "fff5d5",
	"y": "ffdf78", "o": "db8c32", "b": "804025", "r": "ae2533", "a": "ff6b3f"
}

const PHARAOH := [
	".........kk.....",
	"........kark....",
	"....kkkkkybk....",
	"...kyyyhoook....",
	"..ko4333oy2yk...",
	".ko32oyyoymok...",
	".k2yo4332oyyk...",
	".ko32oyyyhhhok..",
	".k2yobkkkkoyk...",
	".ko31okkykok....",
	".k2yobkkkkyok...",
	".ko31okbooyk....",
	"kbyyobkkyyok....",
	"k2321okkbok.....",
	"koyyobk.kk......",
	".kkkkk.........."
]
const VICTORIA := [
	".........kk.....",
	"........khsk....",
	"......kkshsk....",
	"....kkshhsmk....",
	"...kshhhhsmk....",
	"..kshhhsssmok...",
	".kshhssmmoyyk...",
	".kssmmoyyhhhok..",
	"kmmboobkkkkbk...",
	"kkb32dkkskkok...",
	".k4321dkkkmok...",
	".k321ksmkkmk....",
	".k21kmhssdk.....",
	"..kkkdmssk......",
	".....kkmk.......",
	".......k........"
]

# Each entry is an individual crown with a matching cheek guard. The dye,
# ridge highlight and eye slit keep the 16 factions readable as one icon set.
const CRESTS := {
	"gaul": ["..kkkkkk......", ".k344323k.....", "k3211kk23kk...", ".k11kshhhsmk..", "..kkshssmsmdk.", "...kssmmdmsdk.", "...kmddsshssmk", "..kddmkkkddkk."],
	"rhine": ["..............", ".....kkkkk....", "....kooyybk...", "...kmmssmmmk..", "..kdmmdmmmdk..", "..k211y1121k..", ".kshssmmsssmkk", "kmmddkkkkkkkkk"],
	"zhendan": [".......kk.....", "......k43k....", "......k32k....", "....kkkyokkk..", "...kmmssmmmdk.", "...kd21y121dk.", "..kmmssymmssmk", "..kbbokkkbokk."],
	"fusang": ["..k.........k.", ".kyk.......kyk", "..kok.kkkkkok.", "...kyk433kyk..", "...k2oymyo2k..", "..k122oyo321k.", ".k3oyyyhyyo3k.", ".k21bkkkkk12k."],
	"north_sea": ["..............",".....kkkk.....","....ksyhskk...","...kshoyssmk..","..kssmoymmdk..","..k322oy212k..",".kmmymoymymsk.",".kddmkkkmmdkk."],
	"tsardom": [".......k......","......khk.....",".....kshsk....","....kshmsmk...","...kshsmsmmk..","..ksm34432mdk.","..kshhssshhsk.","..ksmskkkmsmk."],
	"khanate": [".kkkkk........","k43223kk......",".kk11343kk....","...kkk2oyk....","....kmyhosk...","...kmsoyosmk..","..kdmsoysmdmk.",".kbobkkkkbok.."],
	"sultanate": ["........kk....",".....kkkyok...","...kk4h32okk..","..k3432244h3k.",".k4322443oy32k",".k22343oyy232k",".k3432oy3343k.","k2211kkkkkkk.."],
	"byzantium": ["......kkkk....",".....k3443k...","....k32112k...","...k233oyyok..","..k232oyhhyo..","..k21oyommobk.",".koyyyhhyyyook",".kbbokkkkbok.."],
	"peacock": ["......kk......","...kkkyykkk...","..ky3o4h3oyk..",".ky432oyo34ok.","..ko23oyo32k..","..kooyooyook..","..k33oyhy33k..","...kkbkkkbkk.."],
	"jade": ["..kk..........","..k4kk...kk...",".kk344kkk43k..","..k23332432k..","..k12343m21k..",".kd123mmdd21k.",".kmmmd4433mdk.",".k11dkkkdk1k.."],
	"crowns": [".........k....","...k....kyk.k.","..kyk.kkoykyk.","..koykyoyoyok.","..koboyyyobok.","..k332oy3221k.",".koyyyhahaoyok",".k21bkkkkk21k."],
	"coast": ["..............","..............","....kkkkkk....","..kk344433k...",".k432223332k..",".k2111oyo11k..","..kmmssssssmmk","..kdbkkkkkkdk."],
	"holy_see": [".....kk.kk....","....khskhsk...","....khs4hsk...","....kss3hsk...","...ksm32hsmk..","...km232ssmk..","..kshhsshhssk.","..kdmkkkkmsdk."]
}
const GUARDS := [
	["..k21dkkskdk..","..k32hskkkmk..","..k21msmdsmk..","...k1dmssmk...","....kkdmmk....","......kkk....."],
	["..kd1okkkykk..","..k21ykkkkok..","..k32okmmmk...","..k21okdmdk...","..k1bkkkbk....","...kk...k....."],
	[".k2321kkhkk...","k321k3dkkdk...",".kkk122323k...","...k123432k...","....kk221k....","......kkk....."],
	["..k2mkkkykok..","..k31bkkykok..","..k21oyyooak..","..k11booyok...","..k1k.koobk...","...k...kkk...."]
]
const MASK := {"gaul":0,"rhine":0,"zhendan":1,"fusang":3,"north_sea":0,"tsardom":1,"khanate":1,"sultanate":2,"byzantium":1,"peacock":3,"jade":2,"crowns":3,"coast":2,"holy_see":0}

var cache := {}

func icon(g, nation: int, away: bool) -> Texture2D:
	var index := nation * 2 + int(away)
	if cache.has(index): return cache[index]
	var id: String = g.game.cfg.factions[nation].id
	var rows: Array = []
	if id == "pharaoh": rows = PHARAOH
	elif id == "victoria": rows = VICTORIA
	else:
		rows.append("................")
		for line in CRESTS[id] + GUARDS[MASK[id]]: rows.append("." + line + ".")
		rows.append("................")
	var paint := PALETTE.duplicate()
	var team: Array = g.Pixels.AWAY[nation] if away else g.Pixels.HOME[nation]
	for i in 4: paint[str(i+1)] = team[i]
	var image := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in rows.size():
		assert(rows[y].length() == 16)
		for x in 16:
			var tone: String = rows[y][x]
			if tone != ".": image.set_pixel(x, y, Color(paint[tone]))
	cache[index] = ImageTexture.create_from_image(image)
	return cache[index]
