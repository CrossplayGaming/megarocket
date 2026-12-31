# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
extends SceneTree
## SAVE-07. Damage a real in-memory save at each section boundary. Both
## the menu and quickload must reject it without abandoning the live game.

var t: T = T.new()


func _init() -> void:
	var folder: String = T.options().get("game_data", "")
	if folder == "":
		t.blocked("need --game_data")
	else:
		for game: String in ["keen4", "keen5", "keen6"]:
			_galaxy(folder, game)
		for game: String in ["kdreams", "kdreams193"]:
			_dreams(folder, game)
	t.finish(self)


func _word(save: PackedByteArray, at: int, value: int) -> PackedByteArray:
	var copy: PackedByteArray = save.duplicate()
	copy.encode_u16(at, value)
	return copy


func _planes_end(save: PackedByteArray, pos: int) -> int:
	for p: int in range(3):
		pos += 2 + save.decode_u16(pos)
	return pos


func _damage(save: PackedByteArray, planes: int, dreams: bool) -> Dictionary:
	var bad: Dictionary = {}
	bad["short header"] = save.slice(0, 10)
	bad["wrong signature"] = _word(save, 0, 0)
	if not dreams:
		bad["wrong executable"] = _word(save, 4, 0)
	bad["partial state"] = save.slice(0, planes - 1)
	bad["invalid map"] = _word(save, planes - (6 if dreams else 8), 0xFFFF)
	bad["invalid difficulty"] = _word(save, planes - (2 if dreams else 4), 4)
	var pos: int = planes
	for p: int in range(3):
		var size: int = save.decode_u16(pos)
		bad["plane %d missing size" % p] = save.slice(0, pos + 1)
		bad["plane %d odd size" % p] = _word(save, pos, size - 1)
		bad["plane %d missing bytes" % p] = save.slice(0, pos + size + 1)
		bad["plane %d incomplete run" % p] = _word(_word(save, pos, 2), pos + 2, 0xABCD)
		var run: int = pos + 2
		while run < pos + size and save.decode_u16(run) != 0xABCD:
			run += 2
		if run + 4 <= pos + size:
			var count: int = save.decode_u16(run + 2)
			bad["plane %d empty run" % p] = _word(save, run + 2, 0)
			bad["plane %d short expansion" % p] = _word(save, run + 2, count - 1)
			bad["plane %d long expansion" % p] = _word(save, run + 2, count + 1)
		pos += 2 + size
	bad["no objects"] = save.slice(0, pos)
	bad["missing player"] = _word(save, pos, 0xFFFF)
	bad["missing player action"] = _word(save, pos + (30 if dreams else 28), 0xFFFF)
	bad["no score box"] = _word(save.slice(0, pos + 76), pos + 72, 0)
	bad["broken chain"] = _word(save, pos + 72, 0)
	bad["partial final object"] = save.slice(0, save.size() - 1)
	bad["missing final object"] = _word(save, save.size() - 4, 1)
	var many: PackedByteArray = save.slice(0, pos)
	for i: int in range(101):
		many.append_array(save.slice(pos, pos + 76))
	bad["object pool exhausted"] = _word(many, many.size() - 4, 0)
	return bad


func _galaxy(folder: String, game: String) -> void:
	var data: GalData = GalData.new()
	if not data.load_game(folder.path_join(game), "res://data/omnispeak/" + ("keen6e14" if game == "keen6" else game)):
		t.blocked(game + " " + data.error)
		return
	var vm: DosMachine = DosMachine.new()
	var g: GalMenu = load("res://games/galaxy/gal_%s.gd" % game).new()
	g.vm = vm
	g.data = data
	vm.set_cycles(20000)
	var st: Dictionary = {}
	vm.on_display = func() -> void:
		if not st.is_empty() or g.ck_gameState.currentLevel != 1 or g.ck_keenObj == null or g.ck_keenObj.type != g.CT_Player:
			return
		st.done = true
		var slot: GalUS.US_Savefile = g.us_savefiles[5]
		slot.name = "Test"
		slot.printXOffset = g.CK_INT("ck_exe_printXOffset", 0xF00D)
		if not g.US_SaveMain(5):
			t.ok(game + " save", false)
			return
		var save: PackedByteArray = g.us_saveFiles[5]
		var planes: int = 42 + int({"keen4": 86, "keen5": 88, "keen6": 90}[game])
		var loads: int = g.shell_level_loads
		var score: int = g.ck_gameState.keenScore
		g.ck_gameState.keenScore = 123456
		g.ck_keenState.platform = g.ck_scoreBoxObj
		var bad: Dictionary = _damage(save, planes, false)
		for label: String in bad:
			g.us_saveFiles[5] = bad[label]
			g.errno = 0
			t.ok(game + " " + label, not g.US_LoadMain(5, true) and not g.US_LoadMain(5, false)
				and g.us_savefiles[5] == slot and g.ck_gameState.keenScore == 123456
				and g.ck_keenState.platform == g.ck_scoreBoxObj and g.shell_level_loads == loads
				and g.ck_startingSavedGame == 0 and g.load_game_error == 0 and not g.in_Paused and not g.quitting)
		g.us_saveFiles[5] = _word(save, _planes_end(save, planes) + 72, 0xFA10)
		t.ok(game + " DOS pointer and unused flag", g.US_LoadMain(5, false)
			and g.ck_gameState.keenScore == score and g.ck_startingSavedGame == 1 and g.in_Paused)
		g.quitting = true
	vm.time_limit = DosMachine.seconds_to_units(12.0)
	vm.on_limit = func() -> void: g.quitting = true
	g.CK_Main(PackedStringArray(["/TEDLEVEL", "1"]))
	t.ok(game + " reached level", st.has("done"))
	g.CK_ReleaseLinks()
	g.RF_Shutdown()
	_clear(vm)


func _dreams(folder: String, game: String) -> void:
	var data: DreamsData = DreamsData.new()
	if not data.load_game(folder.path_join(game)):
		t.blocked(game + " " + data.error)
		return
	var vm: DosMachine = DosMachine.new()
	var g: DreamsGame = DreamsGame.new()
	g.vm = vm
	g.data = data
	g.kl_warp = 2
	vm.set_cycles(20000)
	if data.version == "e193":
		g.us_files["KDREAMS.CMP"] = data._read("KDREAMS.CMP")
	vm.add_key(1.0, 0x1C, 0.1)
	vm.add_key(3.0, 0x1C, 0.1)
	var st: Dictionary = {}
	vm.on_display = func() -> void:
		if not st.is_empty() or not g.ingame or g.mapon != 2 or g.screenfaded:
			return
		st.done = true
		if not g._quick_write():
			t.ok(game + " save", false)
			return
		var save: PackedByteArray = g.us_files[g.QUICK_FILE]
		var slot: DrmUS.US_SaveGame = g.Games[0]
		var file: String = g.USL_GiveSaveName(0)
		var planes: int = 40 + 60
		var loads: int = g.shell_level_loads
		var score: int = g.gamestate.score
		g.gamestate.score = 123456
		var bad: Dictionary = _damage(save, planes, true)
		for label: String in bad:
			g.us_files[g.QUICK_FILE] = bad[label]
			g.us_files[file] = bad[label]
			g.errno = 0
			t.ok(game + " " + label, not g._us_load_slot(0) and not g._quick_read()
				and g.Games[0] == slot and g.gamestate.score == 123456 and g.shell_level_loads == loads
				and not g.loadedgame and not g.abortgame and not g.Paused and not g.quitting)
		# An original first save still has the old slot's empty flag.
		g.us_files[file] = _word(_word(save, 4, 0), _planes_end(save, planes) + 72, 0xFA10)
		g.CA_UpLevel()
		t.ok(game + " DOS pointer and empty flag", g._us_load_slot(0)
			and g.gamestate.score == score and g.loadedgame and g.Paused)
		g.CA_DownLevel()
		g.us_files[g.QUICK_FILE] = save
		g.gamestate.mapon = 0
		g.SetupGameLevel(false)
		var bit: int = g.ca_levelbit
		t.ok(game + " quickload across levels retains the active graphics cache", g._quick_read()
			and g.mapon == 2 and g.ca_levelbit == bit and bit != 0 and g.ca_levelnum == 0
			and g.titleptr[0] == g.levelnames[2])
		g.quitting = true
	vm.time_limit = DosMachine.seconds_to_units(20.0)
	vm.on_limit = func() -> void: g.quitting = true
	g.kd_main_entry(PackedStringArray())
	t.ok(game + " reached level", st.has("done"))
	g.RF_Shutdown()
	g.release_links()
	_clear(vm)


func _clear(vm: DosMachine) -> void:
	vm.int8 = Callable()
	vm.int9 = Callable()
	vm.on_display = Callable()
	vm.on_limit = Callable()
