# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
extends SceneTree
## Run with --game_data=<folder> and an isolated MR_USER_DIR. A windowed run also
## checks the rendered RGB tones of a dark custom outfit against the preview.

var t := T.new()
var settings: Settings
var page: ClosetPage


func _init() -> void:
	_run.call_deferred()


func _frames(n: int = 4) -> void:
	for i: int in range(n):
		await process_frame


func _press(event: InputEvent) -> void:
	for down: bool in [true, false]:
		event.set("pressed", down)
		Input.parse_input_event(event)
		await _frames(3)


func _pad(b: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = b
	await _press(event)


func _key(k: Key, ctrl: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = k
	event.ctrl_pressed = ctrl
	await _press(event)


func _click(button: Button) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = button.get_global_rect().get_center()
	await _press(event)


func _run() -> void:
	var data: String = T.options().get("game_data", "")
	if data == "" or OS.get_environment("MR_USER_DIR") == "":
		t.blocked("need --game_data and an isolated MR_USER_DIR")
		t.finish(self)
		return
	settings = Settings.new(Settings.user_dir().path_join("closet_page.cfg"))
	page = ClosetPage.new()
	root.add_child(page)
	page.open(settings, {}, {}, "", 1)
	t.ok("no games: only Back is needed", page.back_button.has_focus() and not page._body.visible)
	page._toggle_wear()
	t.eq("the empty page never changes the global switch", settings.get_value("closet_on"), false)
	page.free()

	root.size = Vector2i(1280, 720)
	var found: Dictionary = {}
	var names: Dictionary = {}
	for id: String in ["keen1", "keen4", "kdreams"]:
		found[id] = {"id": id, "folder": data.path_join(id)}
		names[id] = "Keen Dreams" if id == "kdreams" else "Commander Keen " + id.right(1)
	settings.set_value("closet", {"shoes": "#105e3a"})
	settings.set_value("closet", KeenCloset.OUTFITS[4][1].duplicate(), "keen4")
	settings.set_value("view", "classic", "keen1")
	settings.set_value("view", "custom", "kdreams")
	settings.set_value("native_resolution", false, "kdreams")
	settings.set_value("wide_view", false, "kdreams")
	page = ClosetPage.new()
	root.add_child(page)
	page.open(settings, found, names, "keen4", 2)
	await _frames()
	t.ok("several games: start on the game selector", page.first_button.has_focus())
	t.eq("the saved outfit is recognised on entry", page.outfit_label.text, "Ocean")
	page._step_outfit(1)
	t.eq("the next outfit follows the saved one", page.outfit_label.text, "Midnight")
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	t.ok("RB changes game and custom 320x200 uses EGA", page.game == "kdreams" and page._card_view())
	t.eq("Dreams previews the throw", page.previews[2][2].text, "Throwing")
	page._step_color("helmet", -1)
	t.eq("the last card colour is white", page._colors().helmet, "#ffffff")
	t.eq("editing inherited colours never alters the global setting", settings.get_value("closet"), {"shoes": "#105e3a"})
	await _pad(JOY_BUTTON_LEFT_SHOULDER)
	t.eq("LB restores the other game's preset", page.outfit_label.text, "Midnight")
	await _pad(JOY_BUTTON_Y)
	t.eq("undo is per game", page.outfit_label.text, "Ocean")
	await _pad(JOY_BUTTON_X)
	var shuffled := page._colors()
	t.ok("shuffle keeps a distinct helmet stripe", shuffled.size() == 5 and shuffled.helmet != shuffled.trim)
	await _click(page._reset)
	t.eq("reset restores the original sprite", page._colors(), {})
	await _key(KEY_Z, true)
	t.eq("Ctrl+Z restores the shuffled colours", page._colors(), shuffled)
	await _click(page._chips.helmet[1])
	t.eq("one tap picks the helmet and stripe", KeenCloset.simple_look("helmet", page._colors()), 0)
	await _click(page._chips.helmet[1])
	t.ok("a second tap keeps the active chip selected", page._chips.helmet[1].button_pressed)
	(page.find_child("Item_helmet", true, false).get_node("Next") as Button).grab_focus()
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	t.eq("right on an item cycles its looks", KeenCloset.simple_look("helmet", page._colors()), 1)
	t.eq("trying colours never switches the outfit on", settings.get_value("closet_on", "keen4"), false)
	await _click(page.wear)
	t.ok("wear applies to just this game", settings.get_value("closet_on", "keen4") and not settings.get_value("closet_on", "keen1"))
	await _layouts()
	await _preview()
	page.free()
	if DisplayServer.get_name() != "headless":
		await _shader()
	t.finish(self)


func _layouts() -> void:
	for dims: Vector2i in [Vector2i(1280, 720), Vector2i(1920, 1080), Vector2i(960, 540), Vector2i(390, 810), Vector2i(800, 390)]:
		root.size = dims
		for mode: String in ["simple", "advanced"]:
			page._change_mode(mode)
			await _frames(6)
			t.ok("%s %s fits the window with Back and the preview in view" % [dims, mode],
				page.size == Vector2(dims) and page._controls.size.x <= page._editor.size.x
				and page._controls.size.y <= page._editor.size.y and page.previews[0][0].size.y > 0)
		var pick: ColorPickerButton = page.pickers.shirt
		pick.grab_focus()
		await _key(KEY_ENTER)
		var popup := pick.get_popup()
		t.ok("%s colour picker fits the window (%s at %s)" % [dims, popup.size, popup.position],
			popup.visible and Rect2i(Vector2i.ZERO, dims).encloses(Rect2i(popup.position, popup.size)))
		var before := page._colors()
		pick.color_changed.emit(Color.html("#112233"))
		pick.color_changed.emit(Color.html("#234567"))
		t.eq("sliding updates the preview immediately", page._colors().shirt, "#234567")
		t.eq("a slider drag has no intermediate disk writes", Settings.new(settings.path).get_value("closet", page.game), before)
		popup.hide()
		await _frames()
		t.eq("the final colour is saved", Settings.new(settings.path).get_value("closet", page.game), page._colors())
		page._undo_edit()
		t.eq("one undo reverses the whole drag", page._colors(), before)


func _preview() -> void:
	var name := "SPR_KEENRUNR1"
	var f: Dictionary = page._frames[name]
	var texture: ImageTexture = f.texture
	page._set_color("shirt", "#1f2a32")
	t.ok("the preview reuses its textures across edits", texture == f.texture)
	var dir := AssetPacks.mods_dir("keen4").path_join("Test")
	DirAccess.make_dir_recursive_absolute(dir)
	var img := Image.create(f.w * 2, f.h * 2, false, Image.FORMAT_RGBA8)
	img.fill(Color.GREEN)
	img.save_png(dir.path_join(name + ".png"))
	page._show_game("keen4")
	t.eq("an enabled 2x pack supplies the native preview", page.previews[0][1][0].get_size(), Vector2(img.get_size()))
	page._show_game("keen1")
	t.ok("Classic shows all three animations", page._card_view() and page.previews.all(func(p: Array) -> bool: return not p[1].is_empty()))


## A synthetic four-pixel sprite exercises the same material used by all three
## native views. The base colour maps to EGA black but should remain RGB here.
func _shader() -> void:
	var cl := KeenCloset.new("keen4", {"trim": "#192431", "pants": "#192431"})
	var stage := AssetStage.new()
	stage.bind("keen4", {0: "SPR_KEENSTANDR"})
	stage.add_filter(cl.filter)
	var sprite := stage.run(0, {"pixels": PackedByteArray([10, 2, 9, 1]), "opaque": PackedByteArray([1, 1, 1, 1]), "w": 4, "h": 1})
	var view := VortNativeView.new()
	view._stage = stage
	var rect := TextureRect.new()
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	rect.texture = VortNativeView._staged_texture(sprite.pixels, sprite.opaque, 4, 1, stage.extras(0))
	rect.material = view.material
	rect.size = Vector2(40, 10)
	root.add_child(rect)
	var pal := cl.preview_palette(false)
	for fade: float in [1.0, 0.0]:
		var ega := KeenCloset.EGA.duplicate()
		if fade == 0.0:
			ega.fill(0)
		view.show_frame(null, {}, ega)
		await _frames()
		await RenderingServer.frame_post_draw
		var shot := root.get_texture().get_image()
		for i: int in range(4):
			var got := shot.get_pixel(i * 10 + 5, 5)
			var want: Color = pal[sprite.slots[i]] * fade
			t.ok("shade %d at fade %s is %s (got %s)" % [i, fade, want, got],
				absf(got.r - want.r) < 0.01 and absf(got.g - want.g) < 0.01 and absf(got.b - want.b) < 0.01)
	rect.free()
	view.free()
