extends RefCounted

func room_tag(g, args: Array):
	# Use the same lookup key even in a LAN browser without Web Crypto.
	var request = args[0]
	request.tag = String(request.value).sha256_text().left(14)

func exit_online(g):
	g.link.close()
	g.online_panel = g.OnlinePanel.new()
	g.settings_open = false
	g.connecting = false
	if not g.duel:
		g._cancel_gesture()
		return
	g.duel = null
	g.room.map_index = g.saved_map
	g.waiting_next = false
	g.settings_open = false
	g.dialog = ""
	g._cancel_gesture()
	g.pixels.matchup(g.saved_factions[0],g.saved_factions[1])
	g._command("restart_final")
	g.home.mode = ""

func set_online_board(g, model):
	var was_deploy: bool = g.game.phase == "deploy"
	g.game = model
	g.policies.reset()
	if g.game.phase == "deploy": g.options.begin_draft(g.game, g._my_side())
	g.effects.reset()
	g.net_smooth.reset(g.game.sim if g.game.phase == "battle" else null)
	g.pixels.matchup(g.game.factions[0],g.game.factions[1])
	g.selected_kind = g.game.recruits(g._my_side())[0]
	g._cancel_gesture()
	g._clear_selection()
	if was_deploy and g.game.phase == "battle":
		g.camera.begin_battle(g)
	else:
		g._fit(g._initial_zoom() if g.game.phase == "battle" else 1.0, g.game.phase == "battle")
	g.dialog = ""
	g.debt = 0
	g.paused = false
	g._layout()

func online_event(g):
	var raw = g.link.poll()
	if raw == "": return false
	if raw != "":
		var event = JSON.parse_string(raw)
		if g.duel and g.duel.failed != "" and event.type != "reported": return true
		if event.type in ["close", "error", "reconnecting", "resumed", "start"]:
			g.metrics.record("online_" + event.type, g.home.mode)
		match event.type:
			"close":
				exit_online(g)
				return false
			"error":
				if g.duel and not (g.duel.verified and g.game.match_over):
					g.duel.failed = event.reason
					g.settings_open = false
					g._cancel_gesture()
					g.queue_redraw()
			"reconnecting", "resumed":
				if g.duel and not (g.duel.verified and g.game.match_over):
					g.duel.connection_status(event.reason if event.type == "reconnecting" else "")
					g._cancel_gesture()
			"verification":
				if g.duel: g.duel.confirm_relay(int(event.round), event.digest, event.error)
			"reported":
				if g.duel: g.online_panel.result(event)
			"start":
				if not g.connecting: return false
				g.connecting = false
				g.sound.play_effect("confirm")
				g.room.active = false
				g.saved_map = g.room.map_index
				g.room.map_index = int(event.get("map",1))
				var map_spec = event.get("mapSpec", null)
				g.duel = g.Versus.new(int(event.seat), [int(event.host), int(event.guest)], int(event.seed), g.room.map_index, event.get("quick", false) == true, map_spec)
				g.duel.relay_required = event.get("relay", false) == true
				if g.home.mode == "remote":
					g.duel.match_verified.connect(g.career.record_match.bind(int(event.seed), g.career.profile), CONNECT_ONE_SHOT)
				g.speed = 1
				g._set_online_board(g.duel.draft())
			"message":
				if g.duel and event.data is Dictionary: g.duel.receive(event.data)
			"started","frame","stopped":
				if not g.duel or not g.duel.clock: return false
				var clock = g.duel.clock
				var countdown = ceili(clock.prep_left / 30.0)
				match event.type:
					"started": clock.start(g.link)
					"frame": clock.frame(event,g.link)
					"stopped": clock.stop()
				if clock.failed != "": g.duel.failed = clock.failed
				if countdown > 0 and clock.prep_left == 0:
					g.sound.play_effect("start")
				elif countdown in [4, 3, 2] and ceili(clock.prep_left / 30.0) < countdown:
					g.sound.play_effect("click")
				if clock.hint != "":
					g.sound.play_effect("order" if clock.hint == "指令已执行" else "error")
					g._notify(clock.hint)
					clock.hint = ""
		g.queue_redraw()
	return true

func poll_online(g):
	var started_at = Time.get_ticks_usec()
	while online_event(g):
		if Time.get_ticks_usec()-started_at > 14000: break
	if not g.duel or g.duel.failed != "": return
	g.duel.update(g.link)
	if g.duel.failed != "":
		g.queue_redraw()
		return
	if g.duel.battle.phase == "battle" and g.game != g.duel.battle:
		g._set_online_board(g.duel.battle)

# Keep the wire-level report and peer barrier. Neither player has to tap.
func advance_round(g) -> void:
	if not g.duel.verified or g.duel.reconnecting != "" or g.duel.failed != "": return
	if not g.waiting_next:
		g.waiting_next = true
		g.link.send(g.duel.packet("next"))
	var previous_gold: int = g.game.gold[g.duel.seat]
	if not g.duel.advance(): return
	g.waiting_next = false
	g._set_online_board(g.duel.draft())
	g._new_round_cue()
	g.show_income(previous_gold)
	g.sound.play_effect("coin")
