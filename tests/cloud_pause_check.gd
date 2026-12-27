extends SceneTree

class FakeCareer:
	var profile := "p"
	var revision := 1
	func export_data():
		return {"version": 1, "factions": {"0": {"wins": 2}}, "recent": []}
	func restore_data(_data):
		return true
	func row(_id = -1):
		return {"wins": 0, "losses": 0, "draws": 0, "rate": 0.0, "games": 0, "clears": 0}

class FakeCloud:
	var saves := 0
	var resumed := 0
	func save(_profile, _raw):
		saves += 1
	func resume(_profile):
		resumed += 1
	func paused(_profile):
		return true

func _initialize():
	var script = load("res://src/rank_sync.gd")
	if script == null:
		push_error("rank_sync failed to load")
		quit(1)
		return
	var sync = script.new()
	var career = FakeCareer.new()
	var cloud = FakeCloud.new()
	sync.career = career
	sync.cloud = cloud
	sync.state = "platform"
	sync.cloud_state = "off"
	sync._cloud_event({"type": "cloud_paused", "profile": "p"})
	if sync.cloud_state != "paused":
		push_error("cloud_paused event must pause even when rank state is not ready")
		quit(1)
		return
	sync.state = "ready"
	sync._save_cloud()
	if cloud.saves != 0:
		push_error("paused state must not call cloud.save")
		quit(1)
		return
	sync.resume_cloud()
	if cloud.resumed != 1:
		push_error("resume_cloud must call cloud.resume")
		quit(1)
		return
	print("Cloud pause rank_sync OK")
	quit(0)
