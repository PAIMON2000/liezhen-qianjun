extends "res://src/realm_battle.gd"

# Same deployment, clock, reserves and casualties as a played encounter.
# Give the player's side the same orders budget as the opponent.
func _bot_command():
	BotBrain.command(self,0)
	super._bot_command()

func begin(r,map_index:int) -> bool:
	prepare(r,-1,map_index)
	return start()

func advance() -> bool:
	var deadline:=Time.get_ticks_usec()+35000
	while phase=="battle":
		step()
		if Time.get_ticks_usec()>=deadline: break
	return phase=="result"

func report() -> String:
	var loss:=[0,0]
	for f in fighters:
		if not f.has("special") and not waiting.has(f.id):
			loss[f.side]+=f.company.total-f.company.alive
	var verdict:="战平" if outcome<0 else ("胜利" if outcome==0 else "战败")
	return "%s%s · 我损%d人 敌损%d人"%[realm.report_site(realm.dest),verdict,loss[0],loss[1]]
