extends SceneTree

const Sound = preload("res://src/game_sound.gd")

class FakeBridge:
	extends RefCounted
	var calls: Array = []

	func music(key: String, pcm: String, volume: float) -> void:
		calls.append([key, pcm, volume])

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	assert(Sound._track("missing_track") == null, "optional music can be absent")
	Sound.music_fallback = preload("res://tests/silent_stream.gd").create()
	var bridge := FakeBridge.new()
	var sound = Sound.new()
	sound.browser_sound = bridge
	sound.play_music("menu", false)
	var first_pcm: String = bridge.calls.back()[1]
	assert(bridge.calls.size() == 1 and not first_pcm.is_empty(), "first track sends PCM")
	sound.play_music("menu", true)
	assert(bridge.calls.size() == 2 and bridge.calls.back()[0] == "menu" and bridge.calls.back()[1] == "", "volume-only change skips PCM")
	sound.play_music("battle", false)
	assert(bridge.calls.size() == 3 and not bridge.calls.back()[1].is_empty(), "track switch sends PCM")
	sound.play_music("", false)
	assert(bridge.calls.back()[0] == "" and bridge.calls.back()[1] == "", "stop music sends empty key")
	sound.play_music("battle", false)
	assert(bridge.calls.back()[0] == "battle" and not bridge.calls.back()[1].is_empty(), "restart after stop resends PCM")
	print("Music bridge PCM checks passed")
	quit(0)
