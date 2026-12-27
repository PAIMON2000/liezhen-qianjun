extends RefCounted

const PATH = "user://lzqj_sound.cfg"
const VOICES = 8
const FIELD_SOUNDS = ["march", "gallop", "clash", "volley", "shot", "siege", "hit", "vanish", "ring", "drum"]
const ACCENTS = {"重整归队": "rally", "溃退": "fall", "架枪反击": "ring",
	"渡鸦战旗": "banner", "浴火金凤": "phoenix"}
var path := PATH
var muted := false
var cinematic := false
var music_enabled := true
var effects_enabled := true
var effect_serial := 0
var music_key := ""
var browser_sound
var _dialog_button
var _web_effects := false
var _effects := {}
var _voices: Array[AudioStreamPlayer] = []
var _music: Array[AudioStreamPlayer] = []
var _fade: Tween
var _requested := ""
var _sent_music_key := ""
var _quiet := false
var _level := 0.0
var _pitch := RandomNumberGenerator.new()

func setup(host: Node) -> void:
	var config = ConfigFile.new()
	if OS.has_feature("web"):
		browser_sound = JavaScriptBridge.get_interface("LzqjSound")
		if browser_sound:
			_web_effects = browser_sound.fallback
			muted = browser_sound.muted()
			cinematic = browser_sound.cinematic()
			music_enabled = browser_sound.musicEnabled()
			effects_enabled = browser_sound.effectsEnabled()
			_dialog_button = JavaScriptBridge.create_callback(_on_dialog_button)
			browser_sound.onButton = _dialog_button
	else:
		if config.load(path) == OK:
			muted = config.get_value("audio", "muted", false) == true
		music_enabled = config.get_value("audio", "music", true) == true
		effects_enabled = config.get_value("audio", "effects", true) == true
		cinematic = config.get_value("video", "cinematic", false) == true
	AudioServer.set_bus_mute(0, muted)
	if _web_effects:
		return
	# On the web, music runs on the browser audio clock even with Godot effects.
	var players := VOICES if browser_sound else VOICES + 2
	for i in players:
		var player := AudioStreamPlayer.new()
		host.add_child(player)
		if i < VOICES:
			_voices.append(player)
		else:
			player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
			_music.append(player)

# The lobby and replay-code dialogs are HTML overlays outside Godot's input tree.
func _on_dialog_button(args: Array) -> void:
	play_effect("back" if args[0] else "click")

func toggle_camera() -> void:
	cinematic = not cinematic
	save_preferences()

func toggle(channel: String = "sound") -> void:
	match channel:
		"music": music_enabled = not music_enabled
		"effects": effects_enabled = not effects_enabled
		"sound":
			muted = not muted
			AudioServer.set_bus_mute(0, muted)
	if muted or not effects_enabled:
		for voice in _voices:
			voice.stop()
	save_preferences()
	play_music(_requested, _quiet)

func save_preferences() -> void:
	if OS.has_feature("web"):
		if browser_sound:
			browser_sound.save(muted, cinematic, music_enabled, effects_enabled)
	else:
		var config = ConfigFile.new()
		config.set_value("audio", "muted", muted)
		config.set_value("audio", "music", music_enabled)
		config.set_value("audio", "effects", effects_enabled)
		config.set_value("video", "cinematic", cinematic)
		if config.save(path) != OK:
			push_warning("Could not persist audio setting")

# Direct launches from a fresh checkout have no imported assets yet.
# Optional local audio. The two playback tests inject a silent fixture.
static var music_fallback: AudioStreamMP3

static func _track(key: String) -> AudioStreamMP3:
	var file := "res://audio/music/%s.mp3" % key
	if not ResourceLoader.exists(file) and not FileAccess.file_exists(file):
		return music_fallback
	var song: AudioStreamMP3 = load(file) if ResourceLoader.exists(file) else AudioStreamMP3.load_from_file(file)
	if song:
		song.loop = true
	return song

static func _sample(key: String) -> AudioStreamWAV:
	var file := "res://audio/effects/%s.wav" % key
	return load(file) if ResourceLoader.exists(file) else AudioStreamWAV.load_from_file(file)

func play_music(key: String, quiet: bool = false) -> void:
	if not browser_sound and _music.is_empty():
		return
	_requested = key
	_quiet = quiet
	if muted or not music_enabled:
		key = ""
	var volume := 0.0 if key.is_empty() else (0.14 if quiet else 0.32)
	var change := key != music_key
	if not change and volume == _level:
		return
	var song: AudioStreamMP3
	if change and key != "":
		song = _track(key)
		if not song:
			if music_key.is_empty():
				return
			key = ""
			volume = 0.0
	music_key = key
	_level = volume
	if browser_sound:
		var pcm := ""
		if song and key != _sent_music_key:
			pcm = Marshalls.raw_to_base64(song.data)
		_sent_music_key = key
		browser_sound.music(key, pcm, volume)
		return
	if _fade:
		_fade.kill()
	if change:
		_music.reverse()
		_music[0].stop()
		_music[0].stream = song
		if song:
			_music[0].volume_linear = 0.0
			_music[0].play()
	# At most two decks, even when backing out of a screen mid-transition.
	var incoming := _music[0]
	var outgoing := _music[1]
	if not incoming.playing and not outgoing.playing:
		return
	_fade = incoming.create_tween().set_parallel()
	if incoming.playing:
		_fade.tween_property(incoming, "volume_linear", volume, 0.75 if change else 0.24)
	if outgoing.playing:
		_fade.tween_property(outgoing, "volume_linear", 0.0, 0.55 if song else 0.12)
		_fade.chain().tween_callback(outgoing.stop)

func play_effect(key: String) -> void:
	# Headless previews can exercise commands without entering the scene tree.
	if muted or not effects_enabled or (not _web_effects and _voices.is_empty()):
		return
	var fresh := not _effects.has(key)
	if fresh:
		_effects[key] = _sample(key)
	var sample: AudioStreamWAV = _effects[key]
	if not sample:
		return
	effect_serial += 1
	# This generator is private to presentation, independent of every battle seed.
	var pitch := _pitch.randf_range(0.93, 1.07) if key in FIELD_SOUNDS else 1.0
	if _web_effects:
		browser_sound.effect(key, Marshalls.raw_to_base64(sample.data) if fresh else "", pitch)
		return
	var voice := _voices[0]
	for candidate in _voices:
		if not candidate.playing:
			voice = candidate
			break
	_voices.erase(voice)
	_voices.append(voice)
	voice.stream = sample
	voice.pitch_scale = pitch
	voice.play()

func battle_cue(event: String) -> void:
	play_effect(ACCENTS.get(event, "drum"))

func result(winner: int, side: int) -> void:
	play_effect("draw" if winner < 0 else ("victory" if winner == side else "defeat"))

# Shared keyboard, pointer and touch feedback. Specific actions take precedence.
func feedback(key: String, paused: bool) -> void:
	if key == "pause":
		play_effect("pause" if paused else "resume")
	elif key == "speed":
		play_effect("speed")
	elif key.ends_with("_back") or key.ends_with("_close") or key.ends_with("_exit") or key in [
		"home", "close", "cancel", "undo", "back_room", "edit_cancel", "leave", "edit", "site_clear", "realm_cancel"]:
		play_effect("back")
	elif key in ["book", "ranks", "daily", "history", "honors", "settings", "menu", "map",
		"room_continue", "trials", "slots", "support", "policies", "edit_sites", "realm_build"] or key.begins_with("mode_") or key.begins_with("history_group_"):
		play_effect("open")
	elif key.begins_with("kind_") or key.begins_with("country_") or key.begins_with("map_pick_") or key.begins_with("unit"):
		play_effect("select")
	elif key.begins_with("book_") or key.begins_with("rank_") or key.begins_with("honor_tab_") or key in [
		"history_prev", "history_next", "honor_prev", "honor_next", "deploy_side", "deploy_view"]:
		play_effect("page")
	elif key in ["notice_confirm", "ready", "honor_equip", "daily_play", "daily_retry", "replay_again", "review_round", "site_done"]:
		play_effect("confirm")
	else:
		play_effect("click")
