# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
extends SceneTree
## MAKER-11: Keen Maker's first-time tour. The first time the editor opens (a new player), build in one press or choose a tour of
## six steps, each framing what it is about (the level, the parts, the tools, the recent parts, Play); A
## (the pad) goes on through them all; then it is seen, and opening the editor again shows none. The menu's
## "Show me around" brings it back, and "Skip the tour" ends it at once.
##
## Options: --game_data=<folder>

var t: T = T.new()


func _init() -> void:
	_go.call_deferred()


func _go() -> void:
	var folder: String = str(T.options().get("game_data", ""))
	if folder.is_empty():
		t.blocked("need --game_data")
		t.finish(self)
		return
	root.size = Vector2i(960, 540)
	var scene: Launcher = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	scene.scan_on_ready = false
	scene.make_art = false
	root.add_child(scene)
	scene.show_results(GameFinder.new().scan_folder(folder))
	for i: int in range(3):
		await process_frame
	scene.call("open_maker")
	for i: int in range(20):
		await process_frame
	var m: MakerScreen = scene.get("maker")
	if not m.open_game("keen4"):
		t.ok("Keen 4 opens in the maker", false)
		t.finish(self)
		return
	for i: int in range(20):
		await process_frame
	m.new_level()
	for i: int in range(30):
		await process_frame
	t.ok("the first time the editor opens, the tour shows (step %d)" % (m.tour_step + 1), m.dialog != null and m.dialog.name == "Tour" and m.tour_step == 0)
	var scroll: Control = m.dialog.find_child("DialogScroll", true, false)
	var last_mark: Rect2 = m.view._cell_rect(m.view.lesson + Vector2i(MakerView.LEDGE_WIDTH - 1, 0))
	t.ok("the welcome card leaves the four marks visible", scroll.global_position.x >= m.view.global_position.x + last_mark.end.x)
	t.ok("beginners can also choose the tour", m.dialog.find_child("Ask_Show_me_around", true, false) != null)
	await _pad(JOY_BUTTON_A)
	t.ok("the first press goes straight to building, with the ledge guide (step %d, %s, %s)" % [m.tour_step, m.view.lesson, m.view.size], m.dialog == null and m.tour_step == -1 and m.view.show_lesson())
	t.ok("the first hint matches the device used to close the welcome", m.status.text.contains("Hold A"))
	var fresh := Settings.new(Settings.default_path())
	fresh.set_value("maker_tour_done", false)
	fresh.save()
	m.new_level()
	for i: int in range(15):
		await process_frame
	var tour_button: Button = m.dialog.find_child("Ask_Show_me_around", true, false)
	tour_button.pressed.emit()
	await process_frame
	var framed: int = 0
	var steps: int = 0
	while m.tour_step >= 0 and steps < 10:
		var frame: ReferenceRect = m.dialog.get_node_or_null("Frame") as ReferenceRect
		if frame != null and frame.size.x > 8 and frame.size.y > 8:
			framed += 1
		steps += 1
		await _pad(JOY_BUTTON_A)
	t.ok("A goes through all six steps, each framing what it is about (%d steps, %d framed)" % [steps, framed], steps == 6 and framed == 6 and m.dialog == null)
	t.ok("then it is seen", bool(Settings.new(Settings.default_path()).get_value("maker_tour_done")))
	m.new_level()
	for i: int in range(30):
		await process_frame
	t.ok("opening the editor again shows no tour", m.dialog == null and m.tour_step < 0)
	m.open_menu()
	await process_frame
	var again: Button = m.dialog.find_child("Ask_Show_me_around", true, false) as Button
	again.pressed.emit()
	await process_frame
	t.ok("the menu's Show me around brings it back", m.dialog != null and m.tour_step == 0)
	var skip: Button = m.dialog.find_child("Ask_Skip_the_tour", true, false) as Button
	skip.pressed.emit()
	await process_frame
	t.ok("Skip the tour ends it at once", m.dialog == null and m.tour_step < 0)
	var unseen: Settings = Settings.new(Settings.default_path())
	unseen.set_value("maker_tour_done", false)
	unseen.save()
	m.start_tour()
	await _pad(JOY_BUTTON_B)
	t.ok("B also marks the tour as seen", m.dialog == null and m.tour_step < 0 and bool(Settings.new(Settings.default_path()).get_value("maker_tour_done")))
	t.finish(self)


func _pad(button: JoyButton) -> void:
	for pressed: bool in [true, false]:
		var e: InputEventJoypadButton = InputEventJoypadButton.new()
		e.button_index = button
		e.pressed = pressed
		Input.parse_input_event(e)
		await process_frame
		await process_frame
