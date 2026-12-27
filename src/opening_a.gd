extends RefCounted

# A-direction initial-army picker for the real game. The three entries and all
# costs still come from CampaignModel.openings(); only presentation lives here.

const Pixels = preload("res://src/pixel_units.gd")
const UI = preload("res://src/pixel_ui.gd")
const AT = preload("res://src/ui_a_theme.gd")


static func draw(g) -> void:
	var ox: float = (g.w - 640.0) * 0.5
	var me: int = g._my_side()
	_backdrop(g)
	AT.header(g, "选择初始军团", "back_room", "返回房间", ["book", "settings"])
	var id: String = str(g.game.faction_id(me))
	var trait_text := "%s　·　%s　%s　·　初始 %d 金　·　第 %d 回合选国策" % [
		g.Pixels.NAMES[g.pixels.factions[me]], g.policies.Book.passive(id), g.policies.Book.passive_desc(id),
		g.game.gold[me], g.game.policy_round()]
	var size := 10
	if trait_text.length() > 58:
		trait_text = "%s　·　%s　·　初始 %d 金　·　第 %d 回合选国策" % [
			g.Pixels.NAMES[g.pixels.factions[me]], g.policies.Book.passive(id), g.game.gold[me], g.game.policy_round()]
	while size > 8 and AT.measure(g, trait_text, size) > UI.CONTENT_WIDTH:
		size -= 1
	AT.tc(g, 320 + ox, 69 if AT.mist(g) else 62, trait_text, size, AT.IVORY, true)

	var entries: Array = g.game.openings(me)
	var width := UI.CONTENT_WIDTH
	var step := width / 3.0
	for i in entries.size():
		var entry = entries[i]
		var key := "opening_%d" % i
		var card := Rect2(60 + ox + i * step + 4.0, 78, step - 8.0, 216)
		g.buttons[key] = card
		var down: bool = g.pressed_key == key and not g.moved
		var cx := card.get_center().x
		if AT.mist(g):
			AT.Art.column(g,card,0.66)
			if down: AT.Art.ember(g,card.grow(-2))
		else:
			AT.Art.surface(g, UI.skin(g), card.grow_individual(-3, 0, -3, 0), "cloth", down)

		var title_size := 19
		while title_size > 15 and AT.measure(g, str(entry.name), title_size) > card.size.x - 22.0:
			title_size -= 1
		AT.tc(g, cx, card.position.y + 27, str(entry.name), title_size, Color("f2d8a0"), true)
		AT.tc(g, cx, card.position.y + 44, str(entry.note), 10, Color("cfc2a7"))

		var n: int = entry.units.size()
		var pitch := minf(46.0, (card.size.x - 22.0) * 0.24)
		var counts := {}
		for j in n:
			var kind: int = int(entry.units[j][0])
			var unit_name: String = g.game.unit(kind).name
			counts[unit_name] = counts.get(unit_name, 0) + 1
			var extent := pitch
			var foot := Vector2(cx + (j - (n - 1) * 0.5) * pitch, card.position.y + 122.0 + (2.0 if down else 0.0))
			for k in (0 if AT.mist(g) else 3):
				var half := extent * (0.36 - absf(k - 1) * 0.08)
				g.draw_rect(Rect2(foot.x - half, foot.y + k * 2 - 5, half * 2, 2), Color("120d0a88"))
			g.pixels.paint(g, foot - g.Pixels.foot_offset(kind, extent), kind, me, extent)
		var rows := PackedStringArray([""])
		for unit_name in counts:
			var label := str(unit_name) + ("×%d" % counts[unit_name] if counts[unit_name] > 1 else "")
			var line := label if rows[-1].is_empty() else rows[-1] + " · " + label
			if AT.measure(g, line, 11) > card.size.x - 14:
				rows.append(label)
			else:
				rows[-1] = line
		for row in rows.size():
			AT.tc(g, cx, card.position.y + (150 if rows.size() == 1 else 141 + row * 14), rows[row], 11, Color("d8cbb4"))
		g.draw_line(Vector2(card.position.x + 16, card.position.y + 163), Vector2(card.end.x - 16, card.position.y + 163), Color(177/255.0, 146/255.0, 92/255.0, 0.35), 1.0)
		var price: int = int(g.game.opening_cost(i, me))
		var ai: bool = g.options.standard_ai(g)
		if ai: price = g.game.ai_opening_cost(i, me)
		var price_text := "选后余 %d 金" % (int(g.game.gold[me]) - price) if ai else "选用 %d 金" % price
		var total := 18.0 + 5.0 + AT.measure(g, price_text, 16)
		var start_x := cx - total * 0.5
		g._coin(Vector2(start_x + 8, card.position.y + 180), 6)
		AT.tl(g, start_x + 22, card.position.y + 186, price_text, 16, Color("f0d39d") if not down else Color.WHITE, AT.measure(g, price_text, 16) + 2)
		var detail := "花 %d 金 · 点选后布阵" % price if ai else "余 %d 金" % (int(g.game.gold[me]) - price)
		AT.tc(g, cx, card.position.y + 202, detail, 11 if ai else 9, AT.MUTED)

	var map_name: String = preload("res://src/field_features.gd").map_title(g.room.map_index)
	var summary := "%s　·　%s 对 %s　·　双方 %d 生命　·　最多 %d 回合" % [
		map_name, g.Pixels.NAMES[g.pixels.factions[0]], g.Pixels.NAMES[g.pixels.factions[1]], g.game.cfg.life, g.game.cfg.rounds]
	var fsize := 10
	while fsize > 8 and AT.measure(g, summary, fsize) > UI.CONTENT_WIDTH:
		fsize -= 1
	AT.tc(g, 320 + ox, 341, summary, fsize, AT.IVORY, true)


static func _backdrop(g) -> void:
	AT.camp(g, 0.54)
