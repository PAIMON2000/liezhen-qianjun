extends SceneTree

const Career = preload("res://src/career.gd")
const Honors = preload("res://src/honors.gd")
const UI = preload("res://src/pixel_ui.gd")
const ThemeArt = preload("res://src/ui_a_theme.gd")
const Pixels = preload("res://src/pixel_units.gd")
var failures := 0

func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		failures += 1

func _init() -> void:
	var names := ["橡泉铁骑", "凛河近卫", "青蔓翠卫"]
	var ids := ["mist", "frost", "jade"]
	_check(UI.SKINS.size() == names.size(), "exactly three faction themes")
	var textures := []
	for i in mini(UI.SKINS.size(), names.size()):
		var style: Dictionary = UI.SKINS[i]
		_check(style.id == ids[i] and style.name == names[i], "stable reward and faction pairing")
		_check(style.name in Pixels.NAMES, "gallery has an in-game standard")
		for cloth in [false, true]:
			var tex := ThemeArt.faction_texture(style, cloth)
			_check(tex != null and tex.get_size() == (Vector2(256,341) if cloth else Vector2(640,360)), "theme texture size " + style.name)
			_check(tex not in textures, "each theme has separate art")
			textures.append(tex)
	var career := Career.new("")
	var path := "user://skin_check_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var player := Honors.new(career, path)
	var old_save := player._empty()
	old_save.erase("skins")
	old_save.erase("skin")
	_check(player._validate(old_save).get("skin") == UI.SKINS[0].id, "legacy profiles use the standard skin")
	_check(not player.grant_skin("invalid"), "unknown rewards are ignored")
	_check(not player.equip("skin", 1), "preview does not bypass ownership")
	player.open()
	player.handle("honor_tab_3")
	player.handle("honor_skin")
	player.handle("honor_preview_1")
	_check(player.preview == 1 and player.active_skin() == 0, "preview before applying")
	player.handle("honor_equip")
	_check(player.active_skin() == 0, "cannot equip a trial through the command handler")
	player.handle("honor_try")
	_check(player.active_skin() == 1 and player.equipped("skin") == 0, "session trial")
	_check(not FileAccess.file_exists(path + "_offline.json"), "trial writes no save")
	career.select_profile("second")
	_check(player.active_skin() == 0, "trial is isolated by account")
	career.select_profile("")
	_check(player.active_skin() == 1, "trial resumes on the original account")
	player.handle("honor_try")
	_check(player.active_skin() == 0, "end trial")
	player.record_match(0, 0, 0, "ai", "demo")
	player.equip("flag", 1)
	var before := player.stats()
	var id: String = UI.SKINS[2].id
	_check(player.grant_skin(id) and player.grant_skin(id), "reward delivery is idempotent")
	_check(player.equip("skin", 2), "equip owned skin")
	player.handle("honor_try")
	_check(player.active_skin() == 1 and player.equipped("skin") == 2, "temporary override")
	player = Honors.new(career, path)
	_check(player.active_skin() == 2 and not player.owns_skin(1), "owned skin persists, trial does not")
	_check(player.equipped("flag") == 1 and player.stats() == before, "honor progress and other cosmetics preserved")
	_check(player.equip("skin", 0) and player.active_skin() == 0, "restore standard UI")
	DirAccess.remove_absolute(path + "_offline.json")
	print("Interface skin checks, failures ", failures)
	quit(int(failures > 0))
