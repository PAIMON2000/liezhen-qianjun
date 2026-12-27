extends SceneTree

const Sound = preload("res://src/game_sound.gd")
const EFFECTS = [
	"alert", "back", "capture", "clash", "click", "coin", "confirm", "defeat", "draw",
	"drum", "error", "fall", "gallop", "hit", "march", "move", "open", "order", "page",
	"pause", "place", "rally", "recruit", "resume", "ring", "save", "select", "shot",
	"siege", "speed", "start", "target", "upgrade", "vanish", "victory", "volley",
	"banner", "phoenix", "wind",
]
var failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1

func _run() -> void:
	assert(Sound._track("missing_track") == null, "optional music can be absent")
	Sound.music_fallback = preload("res://tests/silent_stream.gd").create()
	var preview := Sound.new()
	preview.play_music("menu")
	preview.play_effect("open")
	_check(preview.music_key == "" and preview.effect_serial == 0, "off-tree previews have no audio")
	var path := "user://test_sound_%d.cfg" % OS.get_process_id()
	var config := ConfigFile.new()
	config.set_value("video", "cinematic", true)
	config.set_value("audio", "muted", true)
	_check(config.save(path) == OK, "test preferences")
	var g = load("res://campaign.tscn").instantiate()
	g.sound.path = path
	root.add_child(g)
	g.set_process(false)
	var sound: Sound = g.sound
	_check(sound.cinematic and sound.muted and sound.music_enabled and sound.effects_enabled, "old settings")
	_check(sound.music_key == "" and AudioServer.is_bus_mute(0), "silent startup")
	g._command("settings")
	g._command("sound")
	_check(sound.music_key == "menu" and not AudioServer.is_bus_mute(0), "resume current scene")
	g._command("effects")
	var count := sound.effect_serial
	sound.play_effect("select")
	_check(sound.effect_serial == count and sound._voices.all(func(v): return not v.playing), "stop effects only")
	g._command("music")
	_check(sound.music_key == "", "music off")
	_check(config.load(path) == OK and not config.get_value("audio", "effects") and not config.get_value("audio", "music"), "independent preferences")
	g._command("effects")
	_check(sound.effect_serial == count + 1 and sound.music_key == "", "effects only")
	g._command("music")
	g._command("settings_close")
	for key in EFFECTS:
		var sample = Sound._sample(key)
		_check(sample and sample.mix_rate == 24000 and not sample.stereo and sample.format == AudioStreamWAV.FORMAT_16_BITS, "web PCM " + key)
		_check(sample and sample.get_length() > 0.05 and sample.data.count(0) < sample.data.size() * 0.95, "nonempty " + key)
	for key in ["menu", "deploy", "realm", "battle"]:
		var track = Sound._track(key)
		_check(track and track.loop and track.get_length() > 60, "loop " + key)
	g._command("mode_pve")
	g._process(0)
	_check(sound.music_key == "realm", "map music")
	g._command("realm_exit")
	g._command("mode_ai")
	g._command("faction_0")
	g._command("country_1")
	g._command("room_continue")
	g._process(0)
	_check(sound.music_key == "deploy", "opening music")
	count = sound.effect_serial
	g._command("opening_0")
	_check(sound.effect_serial == count + 1 and sound._voices.back().stream == sound._effects.recruit, "one recruit cue")
	# Keep the audio fixture funded after the approved mobilization price change.
	g.game.gold[0] = maxi(g.game.gold[0], g.game.upgrade_cost(0) + g.game.price(0, 12))
	var budget = g.game.gold[0] - g.game.upgrade_cost(0)
	g._command("upgrade")
	g._command("confirm_upgrade")
	_check(sound._voices.back().stream == sound._effects.upgrade and g.game.gold[0] == budget, "upgrade cue")
	g._command("kind_12")
	g.deploy_zoom = 1.0
	g._layout()
	g._plan(g.project(g.game.center(0, 12, Vector2i(12, 6))))
	var placement = g.preview
	g._command("book")
	g._command("book_close")
	_check(placement != g.NO_CELL and g.preview == placement and g.game.gold[0] == budget, "book preserves preview")
	var price = g.game.price(0, 12)
	count = sound.effect_serial
	g._command("buy")
	_check(g.game.gold[0] == budget - price and sound.effect_serial == count + 1 and sound._voices.back().stream == sound._effects.recruit, "purchase cue")
	g.preview = placement
	g._command("buy")
	_check(g.game.gold[0] == budget - price and sound._voices.back().stream == sound._effects.error, "invalid placement cue")
	g._command("start")
	if g.dialog == "reserve":
		g._command("commit_draft")
	g._process(0)
	_check(sound.music_key == "deploy" and sound._quiet, "deployment theme during initial pause")
	g.flow.replaying = true
	g._sync_music()
	_check(sound.music_key == "battle" and sound._quiet, "paused replay is not live preparation")
	g.flow.replaying = false
	g._sync_music()
	g._command("pause")
	g._process(0.1)
	_check(g.game.tick > 0 and sound.music_key == "battle" and not sound._quiet, "battle theme starts with movement")
	var active = sound._music[0]
	g._command("pause")
	g._process(0)
	_check(sound.music_key == "battle" and sound._quiet and sound._music[0] == active, "pause keeps battle theme")
	g._command("pause")
	g._process(0)
	_check(not sound._quiet and sound._music[0] == active, "resume without restarting")
	await create_timer(0.95).timeout
	_check(active.playing and not sound._music[1].playing and is_equal_approx(active.volume_linear, sound._level), "crossfade has ended")
	var playback = active.get_stream_playback()
	for speed in [2, 4, 1]:
		g._command("speed")
		g._process(0.1)
		_check(g.speed == speed and sound.music_key == "battle", "simulation speed %dx" % speed)
		_check(active == sound._music[0] and active.get_stream_playback() == playback, "speed keeps the same music playback")
		_check(is_equal_approx(active.pitch_scale * AudioServer.playback_speed_scale, 1.0), "music stays at normal speed")
	active.seek(active.stream.get_length() - 0.12)
	await create_timer(0.45).timeout
	_check(active.playing and active.get_playback_position() < 2, "music loop wraps")
	g.duel = g.Versus.new(0, [0, 1], 42, 0)
	g.duel.clock = g.Versus.Clock.new(g.game, 0)
	g._sync_music()
	_check(sound.music_key == "deploy" and sound._quiet, "online preparation")
	g.duel.clock.prep_left = 0
	g._sync_music()
	_check(sound.music_key == "battle" and not sound._quiet, "online start")
	g.duel = null
	for result in [-1, 0, 1]:
		sound.result(result, 1)
		var key = ["draw", "defeat", "victory"][result + 1]
		_check(sound._voices.back().stream == sound._effects[key], "guest " + key)
	g._command("settings")
	g._command("sound")
	await create_timer(0.25).timeout
	_check(sound._music.all(func(v): return not v.playing), "mute retires both tracks")
	g.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	await process_frame
	print("Audio playback and settings failures ", failures)
	quit(int(failures > 0))
