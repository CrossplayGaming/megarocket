# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
extends SceneTree
## CHEAT-03: the one-shot cheats, each applying once per use and saying what it did, in Keen 1-6 and Dreams
## (straight into level 1: shell_play_level, /TEDLEVEL). Free items gives what the original's own code
## gives (Keen 1's C+T+Space: pogo, the four keys, 100 shots; Keen 4's B+A+T: the four gems, 99 shots, a
## life); Extra lives adds 9 a use up to 99 and says so when full; Skip this level ends the level as
## completed (the original's exit; F10+E in Keen 4-6) at once. Unlock the map waits on the user's call of
## what it opens in each game (MENUS.md).
##
## Options: --game_data=<folder>

var t: T = T.new()


func _init() -> void:
	var root: String = T.options().get("game_data", "")
	if root == "":
		t.blocked("need --game_data")
		t.finish(self)
		return
	for n: int in range(1, 4):
		_vorticons(root, "keen%d" % n)
	for n: int in range(4, 7):
		_galaxy(root, "keen%d" % n)
	for folder: String in ["kdreams", "kdreams193"]:
		_dreams(root, folder)
	t.finish(self)


func _lives(game: String, fire: Callable, lives: Callable, set_lives: Callable) -> void:
	var before: int = lives.call()
	var said: String = fire.call("extra_lives")
	t.ok("%s: Extra lives adds 9 (%d -> %d, '%s')" % [game, before, lives.call(), said], lives.call() == before + 9 and said.to_lower() == "%d lives" % (before + 9))
	set_lives.call(95)
	fire.call("extra_lives")
	var full: String = fire.call("extra_lives")
	t.ok("%s: up to 99, then says so (%d, '%s')" % [game, lives.call(), full], lives.call() == 99 and full.to_lower() == "lives are full")
	set_lives.call(101)
	fire.call("extra_lives")
	t.eq(game + ": Extra lives never lowers an already higher total", lives.call(), 101)
	set_lives.call(before)


func _vorticons(root: String, game: String) -> void:
	var d: VortData = VortData.new()
	if not d.load_game(root.path_join(game), "CK" + game.right(1)):
		t.blocked(game + ": " + d.error)
		return
	var vm: DosMachine = DosMachine.new()
	var g: VortActs = load("res://games/vorticons/vort_%s.gd" % game).new()
	g.vm = vm
	g.data = d
	g.save_dir = OS.get_temp_dir().path_join("mr_cheat03_%d" % Time.get_ticks_usec())
	var st: Dictionary = {}
	vm.on_display = func() -> void:
		if st.is_empty() and g.shell_in_level and g.level == 1:
			st.done = true
			# Exercise the real shooting code with no raygun charges. Simply checking that zero
			# stays zero would also pass if no shot was created.
			g.gamestate.ammo = 0
			var counts: Array = []
			for enabled: bool in [false, true]:
				g.shell_cheat_set("infinite_ammo", enabled)
				g.obon.copy_from(g.objlist[0])
				g._start_shoot()
				g.obon.temp1 = 2
				g.KeenShoot()
				counts.append(g.objlist.slice(1, g.numobj).filter(func(o: Object) -> bool: return o.obclass in [g.shotobj, g.splashobj]).size())
			t.ok(game + ": Infinite ammo fires on empty and never goes negative", counts[1] == counts[0] + 1 and g.gamestate.ammo == 0)
			g.shell_cheat_set("infinite_ammo", false)
			var said: String = g.shell_cheat_fire("free_items")
			t.ok(game + ": Free items: pogo, the four keys, 100 shots ('%s')" % said,
				g.gamestate.gotPogo and g.gamestate.keys.all(func(k: bool) -> bool: return k) and g.gamestate.ammo == 100 and said != "")
			_lives(game, g.shell_cheat_fire, func() -> int: return g.gamestate.lives, func(v: int) -> void: g.gamestate.lives = v)
			g.shell_cheat_set("god", true)
			g.HurtKeen()
			var safe: bool = g.objlist[0].think != &"KeenDead"
			g.shell_cheat_set("god", false)
			g.HurtKeen()
			t.ok(game + ": God mode blocks the lethal hit", safe and g.objlist[0].think == &"KeenDead")
			st.skip = g.shell_cheat_fire("skip_level")
			st.at = vm.seconds()
	g.after_startup = func() -> void: g.shell_play_level(1)
	vm.time_limit = DosMachine.seconds_to_units(30.0)
	vm.on_limit = func() -> void:
		g.exited = true
		g.exit_message = "time limit"
	g.main()
	t.ok(game + ": Skip this level ended level 1 as completed at once ('%s', %.1f s, level done %d)" % [st.get("skip", ""), vm.seconds() - float(st.get("at", 0.0)), g.LevelDone],
		st.get("skip", "") == "Level skipped" and g.LevelDone == g.ex_completed and g.exit_message != "time limit")
	vm.int8 = Callable()
	vm.int9 = Callable()
	vm.on_display = Callable()
	vm.on_limit = Callable()
	g.after_startup = Callable()
	g.vm = null


func _galaxy(root: String, game: String) -> void:
	var d: GalData = GalData.new()
	if not d.load_game(root.path_join(game), "res://data/omnispeak/" + ("keen6e14" if game == "keen6" else game)):
		t.blocked(game + ": " + d.error)
		return
	var vm: DosMachine = DosMachine.new()
	var g: GalMenu = load("res://games/galaxy/gal_%s.gd" % game).new()
	g.vm = vm
	g.data = d
	vm.set_cycles(20000)
	var st: Dictionary = {}
	vm.on_display = func() -> void:
		if st.has("done") or g.ck_gameState.currentLevel != 1 or g.ck_keenObj == null or g.ck_keenObj.type != g.CT_Player:
			return
		# a second into play (the level's first pictures come before its play loop starts, which sets
		# the level going; the cheat card can't be opened before then either)
		if not st.has("seen"):
			st.seen = vm.seconds()
		if vm.seconds() >= float(st.seen) + 1.0:
			st.done = true
			var lives0: int = g.ck_gameState.numLives
			var said: String = g.shell_cheat_fire("free_items")
			t.ok(game + ": Free items: the four gems, 99 shots, a life ('%s')" % said,
				Array(g.ck_gameState.keyGems).all(func(k: int) -> bool: return k == 1) and g.ck_gameState.numShots == 99
				and g.ck_gameState.numLives == lives0 + 1 and said != "")
			_lives(game, g.shell_cheat_fire, func() -> int: return g.ck_gameState.numLives, func(v: int) -> void: g.ck_gameState.numLives = v)
			g.ck_invincibilityTimer = 0
			var action: Object = g.ck_keenObj.currentAction
			g.shell_cheat_set("god", true)
			g.CK_KillKeen()
			var safe: bool = g.ck_keenObj.currentAction == action and g.ck_invincibilityTimer == 0
			g.shell_cheat_set("god", false)
			g.CK_KillKeen()
			t.ok(game + ": God mode blocks the lethal hit", safe and g.ck_invincibilityTimer == 30 and g.ck_keenObj.currentAction != action)
			st.skip = g.shell_cheat_fire("skip_level")
			st.at = vm.seconds()
	vm.time_limit = DosMachine.seconds_to_units(30.0)
	vm.on_limit = func() -> void:
		g.quitting = true
		g.quit_message = "time limit"
	g.CK_Main(PackedStringArray(["/TEDLEVEL", "1"]))
	t.ok(game + ": Skip this level ended level 1 as completed at once ('%s', %.1f s after, state %d)" % [st.get("skip", ""), vm.seconds() - float(st.get("at", 0.0)), g.ck_gameState.levelState],
		st.get("skip", "") == "Level skipped" and g.ck_gameState.levelState == g.LS_LevelComplete and g.quit_message != "time limit")
	g.CK_ReleaseLinks()
	g.RF_Shutdown()
	vm.int8 = Callable()
	vm.int9 = Callable()
	vm.on_display = Callable()
	vm.on_limit = Callable()


## Both releases. Exercise regular flowers and the boss fight's bombs in their own levels.
func _dreams(root: String, folder: String) -> void:
	var data: DreamsData = DreamsData.new()
	if not data.load_game(root.path_join(folder)):
		t.blocked(folder + ": " + data.error)
		return
	for level: int in [2, 15]:
		var g: DreamsGame = DreamsGame.new()
		var vm: DosMachine = DosMachine.new()
		g.vm = vm
		g.data = data
		g.kl_warp = level
		vm.set_cycles(20000)
		if data.version == "e193":
			g.us_files["KDREAMS.CMP"] = data._read("KDREAMS.CMP")
		vm.add_key(1.0, 0x1C, 0.1)
		vm.add_key(3.0, 0x1C, 0.1)
		var st: Dictionary = {}
		vm.on_display = func() -> void:
			if not st.is_empty() or not g.ingame or g.mapon != level or g.screenfaded:
				return
			st.done = true
			var gs: Object = g.gamestate
			if level == 2:
				_lives(folder, g.shell_cheat_fire, func() -> int: return gs.lives, func(v: int) -> void: gs.lives = v)
				g.shell_cheat_fire("free_items")
				t.ok(folder + ": Free items gives all three kinds", gs.flowerpowers == 99 and gs.boobusbombs == 99 and gs.keys == 99)
			gs.boobusbombs = 1
			gs.flowerpowers = 1
			gs.bombsthislevel = 1
			var before: int = g.objectcount
			g.ThrowPower(g.player.x, g.player.y, g.dir_East)
			var cost: bool = (gs.flowerpowers == 0 if level == 2 else (gs.boobusbombs == 0 and gs.bombsthislevel == 0))
			g.ThrowPower(g.player.x, g.player.y, g.dir_East)
			var stopped: bool = g.objectcount == before + 1
			g.shell_cheat_set("infinite_ammo", true)
			g.ThrowPower(g.player.x, g.player.y, g.dir_East)
			var held: bool = (gs.flowerpowers == 0 if level == 2 else (gs.boobusbombs == 0 and gs.bombsthislevel == 0))
			t.ok("%s: level %d only Infinite ammo throws on empty" % [folder, level],
				cost and stopped and held and g.objectcount == before + 2 and g.newobj.obclass == g.powerobj)
			g.shell_cheat_set("god", true)
			g.KillKeen()
			var safe: bool = g.player.state != g.S(&"s_keendie1")
			g.shell_cheat_set("god", false)
			g.KillKeen()
			t.ok("%s: level %d God mode blocks the lethal hit" % [folder, level], safe and g.player.state == g.S(&"s_keendie1"))
			g.quitting = true
		vm.time_limit = DosMachine.seconds_to_units(20.0)
		vm.on_limit = func() -> void: g.quitting = true
		g.kd_main_entry(PackedStringArray())
		t.ok("%s: reached level %d" % [folder, level], st.has("done"))
		g.RF_Shutdown()
		g.release_links()
		vm.int8 = Callable()
		vm.int9 = Callable()
		vm.on_display = Callable()
		vm.on_limit = Callable()
