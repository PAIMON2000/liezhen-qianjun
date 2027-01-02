extends RefCounted

static var loaded = {}
static var pending = {}

static func is_ready(faction: int) -> bool:
	return faction == 0 or not OS.has_feature("web") or loaded.has(faction)

static func ensure(faction: int, callback: Callable) -> void:
	if is_ready(faction):
		callback.call(true)
		return
	if pending.has(faction):
		pending[faction].append(callback)
		return
	pending[faction] = [callback]
	var request = HTTPRequest.new()
	var scene = Engine.get_main_loop().current_scene
	scene.add_child(request)
	request.download_file = "user://faction-%02d.pck" % faction
	request.request_completed.connect(_completed.bind(faction, request))
	var url = "res://faction-%02d.pck" % faction
	if OS.has_feature("web"):
		# The browser already decodes Content-Encoding, including Pages gzip responses.
		request.accept_gzip = false
		url = JavaScriptBridge.eval("new URL('faction-%02d.pck', document.baseURI).href" % faction)
	var error = request.request(url)
	if error != OK:
		request.queue_free()
		_finish(faction, false)

static func _completed(result: int, response_code: int, _headers: PackedStringArray, _body: PackedByteArray, faction: int, request: HTTPRequest) -> void:
	var ok = result == HTTPRequest.RESULT_SUCCESS and response_code == 200
	if ok:
		ok = ProjectSettings.load_resource_pack(request.download_file)
	request.queue_free()
	_finish(faction, ok)
	# Idle menus keep their last draw commands until the next input.
	if ok:
		var scene = Engine.get_main_loop().current_scene
		if scene is CanvasItem:
			scene.queue_redraw()

static func _finish(faction: int, ok: bool) -> void:
	if ok:
		loaded[faction] = true
	for callback in pending.get(faction, []):
		callback.call(ok)
	pending.erase(faction)
