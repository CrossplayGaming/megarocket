# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
class_name ClosetPage
extends PanelContainer
## V15-06 Keen's Closet, a page of the launcher (the user, 2026-10-11: the suite's pages open from the
## main screen, in the same window, and Back returns there). Per game the player owns: a colour for
## Keen's helmet, its stripe, shirt, pants and shoes (Keen's own, one of the 16 EGA colours, more shades,
## or any colour with the picker), outfits (the id-family homages among them) and a random one, and
## whether he wears it in the game. Keen is previewed running, jumping and pogoing (Dreams: throwing),
## drawn from the player's own files with KeenCloset's rules. The page's own look is the launcher's
## (original art in EGA colours); every control is a button, so the keys, a pad and the mouse all work.
## Classic shows each colour as the nearest EGA colour (J-25 (b)); the preview shows the game's view.

signal closed

## The preview's frames per family: [caption, [names]]
const PREVIEW: Dictionary = {
	"vorticons": [["Running", ["KEENWALKR1SPR", "KEENWALKR2SPR", "KEENWALKR3SPR", "KEENWALKR4SPR"]],
		["Jumping", ["KEENJUMPR1SPR", "KEENJUMPR2SPR", "KEENJUMPR3SPR", "KEENJUMPR4SPR", "KEENJUMPR5SPR", "KEENJUMPR6SPR"]],
		["Pogoing", ["KEENPOGOR1SPR", "KEENPOGOR2SPR"]]],
	"galaxy": [["Running", ["SPR_KEENRUNR1", "SPR_KEENRUNR2", "SPR_KEENRUNR3", "SPR_KEENRUNR4"]],
		["Jumping", ["SPR_KEENJUMPR1", "SPR_KEENJUMPR2", "SPR_KEENJUMPR3"]],
		["Pogoing", ["SPR_KEENPOGOR1", "SPR_KEENPOGOR2"]]],
	"dreams": [["Running", ["KEENRUNR1SPR", "KEENRUNR2SPR", "KEENRUNR3SPR", "KEENRUNR4SPR"]],
		["Jumping", ["KEENJUMPR1SPR", "KEENJUMPR2SPR", "KEENJUMPR3SPR"]],
		["Throwing", ["KEENTHROWR1SPR", "KEENTHROWR2SPR", "KEENTHROWR3SPR"]]],
}

var settings: Settings = null
var found: Dictionary = {}        # game id -> the finder's result, for the games the player owns
var titles: Dictionary = {}       # game id -> its title
var game: String = ""
var pixel: int = 1
var choices: Array[Color] = []    # what ◄ ► step through (after Keen's own)

var title_label: Label
var wear: Button
var outfit_label: Label
var outfit_index: int = 0
var mode_button: Button
var simple_box: VBoxContainer
var advanced_box: VBoxContainer
var simple_swatches: Dictionary = {}    # item -> [main swatch, stripe swatch, look name]
var swatch_names: Dictionary = {}
var pickers: Dictionary = {}
var previews: Array = []               # [TextureRect, [textures], caption]
var report_text: Label
var view_note: Label
var back_button: Button
var first_button: Button

var _header: Label
var _next_game: Button
var _body: BoxContainer
var _stage: PanelContainer
var _sky: Starfield
var _error: Label
var _editor: ScrollContainer
var _controls: VBoxContainer
var _simple_tab: Button
var _details: Button
var _undo: Button
var _reset: Button
var _hint: Label
var _chips: Dictionary = {}
var _history: Dictionary = {}          # game -> last 32 edits this visit
var _frames: Dictionary = {}           # only the preview frames, with their part codes and textures
var _tick: int = 0
var _timer: Timer
var _saved: bool = true
var _mixing: String = ""
var _before_mix: Dictionary = {}


func _init() -> void:
	name = "ClosetPage"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i: int in range(16):
		choices.append(KeenCloset.ega_color(i))
	for h: int in range(12):
		for sv: Array in [[0.45, 1.0], [0.85, 1.0], [0.9, 0.7], [0.9, 0.42]]:
			choices.append(Color.from_hsv(float(h) / 12.0, sv[0], sv[1]))


func open(s: Settings, found_games: Dictionary, game_titles: Dictionary, first: String, px: int) -> void:
	settings = s
	found = found_games
	titles = game_titles
	pixel = maxi(px, 1)
	_build()
	get_viewport().size_changed.connect(_layout)
	_layout()
	_show_game(first if found.has(first) else (found.keys()[0] if not found.is_empty() else ""))
	if game == "" or not _body.visible:
		back_button.grab_focus()
	elif found.size() == 1:
		(_stage.find_child("PrevOutfit", true, false) as Button).grab_focus()
	else:
		first_button.grab_focus()


func _build() -> void:
	var col := VBoxContainer.new()
	add_child(col)
	var top := HBoxContainer.new()
	col.add_child(top)
	_header = _label(top, "Keen's Closet", 14)
	_header.size_flags_horizontal = SIZE_EXPAND_FILL
	first_button = _button(top, "PrevGame", "<", _step_game.bind(-1))
	title_label = _label(top, "", 15)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_next_game = _button(top, "NextGame", ">", _step_game.bind(1))
	first_button.visible = found.size() > 1
	_next_game.visible = found.size() > 1
	back_button = _button(top, "Back", "Back", func() -> void: closed.emit())

	_error = _label(col, "", 14)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error.size_flags_vertical = SIZE_EXPAND_FILL
	_body = BoxContainer.new()
	_body.size_flags_vertical = SIZE_EXPAND_FILL
	col.add_child(_body)
	_build_stage()
	_build_editor()
	var foot := HBoxContainer.new()
	col.add_child(foot)
	_hint = _label(foot, "", 7)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.size_flags_horizontal = SIZE_EXPAND_FILL
	_details = _button(foot, "ListFrames", "Frames", _toggle_report)
	_timer = Timer.new()
	_timer.wait_time = 0.15
	_timer.timeout.connect(_animate)
	add_child(_timer)


## Keep the preview and outfit controls in view while the colour list scrolls.
func _build_stage() -> void:
	_stage = PanelContainer.new()
	_stage.size_flags_horizontal = SIZE_EXPAND_FILL
	_body.add_child(_stage)
	_sky = Starfield.new()
	_stage.add_child(_sky)
	var col := VBoxContainer.new()
	_stage.add_child(col)
	var outfits := HBoxContainer.new()
	col.add_child(outfits)
	_button(outfits, "PrevOutfit", "<", _step_outfit.bind(-1))
	outfit_label = _label(outfits, "", 14)
	outfit_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	outfit_label.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(outfits, "NextOutfit", ">", _step_outfit.bind(1))
	var row := HBoxContainer.new()
	row.name = "Preview"
	row.size_flags_vertical = SIZE_EXPAND_FILL
	col.add_child(row)
	for i: int in range(3):
		var box := VBoxContainer.new()
		box.size_flags_horizontal = SIZE_EXPAND_FILL
		row.add_child(box)
		var tr := TextureRect.new()
		tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.size_flags_vertical = SIZE_EXPAND_FILL
		box.add_child(tr)
		var cap := _label(box, "", 11)
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		previews.append([tr, [], cap])
	var actions := HBoxContainer.new()
	col.add_child(actions)
	var shuffle := _button(actions, "Random", "Shuffle", _random)
	_undo = _button(actions, "Undo", "Undo", _undo_edit)
	_reset = _button(actions, "Reset", "Reset", _set_colors.bind({}))
	for b: Button in [shuffle, _undo, _reset]:
		b.size_flags_horizontal = SIZE_EXPAND_FILL
	wear = _button(col, "Wear", "", _toggle_wear)
	view_note = _label(col, "", 7)
	view_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_editor() -> void:
	_editor = ScrollContainer.new()
	_editor.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_editor.follow_focus = true
	_editor.size_flags_horizontal = SIZE_EXPAND_FILL
	_editor.size_flags_vertical = SIZE_EXPAND_FILL
	_editor.size_flags_stretch_ratio = 1.35
	_body.add_child(_editor)
	var page := VBoxContainer.new()
	page.size_flags_horizontal = SIZE_EXPAND_FILL
	page.size_flags_vertical = SIZE_EXPAND_FILL
	_editor.add_child(page)
	report_text = _label(page, "", 7)
	report_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	report_text.visible = false
	_controls = VBoxContainer.new()
	_controls.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(_controls)
	var tabs := HBoxContainer.new()
	_controls.add_child(tabs)
	_simple_tab = _button(tabs, "SimpleMode", "Simple", _change_mode.bind("simple"))
	mode_button = _button(tabs, "ModeButton", "Advanced", _change_mode.bind("advanced"))
	for b: Button in [_simple_tab, mode_button]:
		b.size_flags_horizontal = SIZE_EXPAND_FILL
	simple_box = VBoxContainer.new()
	simple_box.name = "Simple"
	simple_box.add_theme_constant_override("separation", 2)
	simple_box.size_flags_vertical = SIZE_EXPAND_FILL
	_controls.add_child(simple_box)
	for item: String in KeenCloset.SIMPLE_ITEMS:
		_build_item(item)
	advanced_box = VBoxContainer.new()
	advanced_box.name = "Advanced"
	advanced_box.size_flags_vertical = SIZE_EXPAND_FILL
	_controls.add_child(advanced_box)
	for part: String in KeenCloset.REGIONS:
		_build_part(part)
	var tip := _label(advanced_box, "Pick a swatch to mix a colour. Own restores one part.", 11)
	tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


## Each palette is a direct shortcut for touch and mouse. On the pad, the two arrows
## offer all the same choices without eight extra stops on the way to the next item.
func _build_item(item: String) -> void:
	var box := VBoxContainer.new()
	box.size_flags_vertical = SIZE_EXPAND_FILL
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 2)
	simple_box.add_child(box)
	var row := HBoxContainer.new()
	row.name = "Item_" + item
	box.add_child(row)
	var title := _label(row, item.capitalize(), 15)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	var prev := _button(row, "Prev", "<", _step_look.bind(item, -1))
	var main := ColorRect.new()
	row.add_child(main)
	var stripe := ColorRect.new()
	row.add_child(stripe)
	var look_name := _label(row, "", 11)
	look_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	look_name.size_flags_horizontal = SIZE_EXPAND_FILL
	simple_swatches[item] = [main, stripe, look_name]
	var next := _button(row, "Next", ">", _step_look.bind(item, 1))
	for b: Button in [prev, next]:
		b.gui_input.connect(_item_input.bind(item))
	var palette := HBoxContainer.new()
	box.add_child(palette)
	_chips[item] = []
	var looks: Array = KeenCloset.SIMPLE_LOOKS[item]
	var group := ButtonGroup.new()
	for i: int in range(-1, looks.size()):
		var b := _button(palette, "Look%d" % (i + 1), "Own" if i < 0 else "", _choose_look.bind(item, i))
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = FOCUS_NONE
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.tooltip_text = "Keen's own" if i < 0 else String(looks[i][0])
		var html: String = "#14142c" if i < 0 else looks[i][1][item]
		b.add_theme_stylebox_override("normal", _chip_style(html))
		b.add_theme_stylebox_override("hover", _chip_style(html, 15))
		b.add_theme_stylebox_override("pressed", _chip_style(html, 14))
		b.add_theme_stylebox_override("hover_pressed", _chip_style(html, 14))
		_chips[item].append(b)


func _build_part(part: String) -> void:
	var row := HBoxContainer.new()
	row.name = "Part_" + part
	row.size_flags_vertical = SIZE_EXPAND_FILL
	advanced_box.add_child(row)
	var title := _label(row, "Stripe" if part == "trim" else part.capitalize(), 15)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	_button(row, "Prev", "<", _step_color.bind(part, -1))
	var nm := _label(row, "", 11)
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.size_flags_horizontal = SIZE_EXPAND_FILL
	swatch_names[part] = nm
	_button(row, "Next", ">", _step_color.bind(part, 1))
	var pick := ColorPickerButton.new()
	pick.name = "Any"
	pick.tooltip_text = "Mix a colour for " + title.text.to_lower()
	pick.edit_alpha = false
	pick.pressed.connect(_start_mix.bind(part))
	pick.color_changed.connect(_mix_color.bind(part))
	pick.popup_closed.connect(_finish_mix)
	row.add_child(pick)
	pickers[part] = pick
	_button(row, "Own", "Own", _set_color.bind(part, ""))


func _button(parent: Control, n: String, text: String, f: Callable) -> Button:
	var b := Button.new()
	b.name = n
	b.text = text
	b.pressed.connect(f)
	parent.add_child(b)
	return b


func _label(parent: Control, text: String, index: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", MegaTheme.ega(index))
	parent.add_child(l)
	return l


static func _chip_style(html: String, border: int = 8) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = Color.html(html)
	st.border_color = MegaTheme.ega(border)
	st.set_border_width_all(2)
	return st

func _layout() -> void:
	var area: Vector2 = get_viewport_rect().size
	pixel = MegaTheme.pixel_scale(area)
	theme = MegaTheme.build(pixel)
	_sky.pixel = pixel
	_header.visible = area.x >= 440 * pixel and not found.is_empty()
	_body.vertical = area.x < 470 * pixel
	_body.add_theme_constant_override("separation", 6 * pixel)
	_style_stage()
	var hit: int = maxi(34 if area.y < 400 else 36, 24 * pixel)
	for b: Node in find_children("*", "Button", true, false):
		var button := b as Button
		if button.get_window() != get_window():
			continue
		button.custom_minimum_size = Vector2(hit, hit)
		if button.focus_mode == FOCUS_NONE:
			button.custom_minimum_size = Vector2(0, maxi(26, 15 * pixel))
		if button is ColorPickerButton:
			button.custom_minimum_size.x = maxi(hit, 34 * pixel)
	for item: String in simple_swatches:
		var sw: Array = simple_swatches[item]
		sw[0].custom_minimum_size = Vector2(14, 10) * pixel
		sw[1].custom_minimum_size = Vector2(5, 10) * pixel
		sw[2].custom_minimum_size.x = 62 * pixel
	for part: String in swatch_names:
		swatch_names[part].custom_minimum_size.x = 46 * pixel
	for p: Array in previews:
		p[0].custom_minimum_size.y = (80 if _body.vertical else 42) * pixel
	if _mixing != "":
		_fit_mixer()
	_hint_text()


func _style_stage() -> void:
	_stage.add_theme_stylebox_override("panel", MegaTheme.bevel(MegaTheme.accent(game), pixel, MegaTheme.SPACE))


func _step_game(d: int) -> void:
	var ids: Array = found.keys()
	if ids.size() > 1:
		_show_game(ids[posmod(ids.find(game) + d, ids.size())])


## Read the player's files and locate each part once. Keep only the frames we animate.
func _show_game(id: String) -> void:
	_finish_mix()
	game = id
	_frames.clear()
	_timer.stop()
	_style_stage()
	if report_text.visible:
		_toggle_report()
	var d: Object = null
	if id != "":
		title_label.text = String(titles.get(id, id))
		var packs := AssetStage.new()
		AssetPacks.apply(packs, settings, id)
		d = AssetPacks.load_data(found[id], packs.filters)
	else:
		title_label.text = "Keen's Closet"
	_error.visible = d == null
	_body.visible = d != null
	_details.visible = d != null
	_hint.visible = d != null
	if d == null:
		_error.text = ("Add a game on the main screen to dress Keen." if id == "" else
				"Can't read this game's pictures. Check its files on the main screen.")
		return
	var fam: String = KeenCloset.family_of(id)
	var wanted: Dictionary = {}
	for i: int in range(3):
		previews[i][2].text = PREVIEW[fam][i][0]
		for nm: String in PREVIEW[fam][i][1]:
			wanted[nm] = true
	var lines: PackedStringArray = []
	var count: int = 0
	var st: AssetStage = d.stage
	for e: Array in AssetPacks.sprites_of(d):
		var nm: String = st.name_of(int(e[0]))
		var f: Dictionary = e[1]
		if not KeenCloset.is_keen(fam, nm) or f.is_empty():
			continue
		count += 1
		var r := KeenCloset.regions(fam, f.pixels, f.opaque, int(f.w), int(f.h))
		if String(r.note) != "":
			lines.append("%s - %s" % [nm, r.note])
		if wanted.has(nm):
			f.codes = r.codes
			var extra := st.extras(int(e[0]))
			if not _card_view() and extra.has("image"):
				f.replacement = ImageTexture.create_from_image(extra.image)
			_frames[nm] = f
	report_text.text = "%d frames checked. %d with uncertain colours.\n\n%s" % [count, lines.size(), "\n".join(lines)]
	_update_wear()
	view_note.text = "16 colours  ·  EGA" if _card_view() else "Full colour  ·  RGB"
	_show_mode()
	_refresh()
	_timer.start()


func _card_view() -> bool:
	return String(settings.get_value("view", game)) == "classic" or (not bool(settings.get_value("native_resolution", game))
			and not bool(settings.get_value("wide_view", game)))


func _toggle_report() -> void:
	report_text.visible = not report_text.visible
	_controls.visible = not report_text.visible
	_details.text = "Colours" if report_text.visible else "Frames"
	_editor.scroll_vertical = 0
	_hint_text()


func _update_wear() -> void:
	var on: bool = settings.get_value("closet_on", game)
	wear.text = "Wear in game   ON" if on else "Wear in game   OFF"
	wear.add_theme_color_override("font_color", MegaTheme.ega(10 if on else 15))
	_hint_text()


func _toggle_wear() -> void:
	if game != "":
		settings.set_value("closet_on", not settings.get_value("closet_on", game), game)
		_save()
		_update_wear()


func _save() -> void:
	_saved = settings.save()
	_hint_text()


func _hint_text() -> void:
	if not _saved:
		_hint.text = "Can't save. Check the settings folder."
		_hint.add_theme_color_override("font_color", MegaTheme.ega(12))
		return
	_hint.add_theme_color_override("font_color", MegaTheme.ega(7))
	if report_text.visible:
		_hint.text = "Up / Down scroll   ·   Colours to return"
		return
	var on: bool = settings.get_value("closet_on", game)
	_hint.text = "Saved for this game." if on else "Preview only. Turn on Wear in game to use this outfit."
	if get_viewport_rect().size.x >= 600 * pixel:
		if Input.get_connected_joypads().is_empty():
			_hint.text += "   ·   Ctrl+Z Undo   R Shuffle"
		else:
			_hint.text += "   ·   " + ("LB/RB Game   " if found.size() > 1 else "") + "X Shuffle   Y Undo"


func _input(event: InputEvent) -> void:
	if game == "" or not is_visible_in_tree() or not _body.visible or _mixing != "":
		return
	if report_text.visible and (event.is_action_pressed("ui_up", true) or event.is_action_pressed("ui_down", true)):
		_editor.scroll_vertical += 24 * pixel * (1 if event.is_action("ui_down") else -1)
	elif event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_LEFT_SHOULDER: _step_game(-1)
			JOY_BUTTON_RIGHT_SHOULDER: _step_game(1)
			JOY_BUTTON_X: _random()
			JOY_BUTTON_Y: _undo_edit()
			_: return
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.is_command_or_control_pressed() and event.keycode == KEY_Z:
			_undo_edit()
		elif event.keycode == KEY_R and not event.is_command_or_control_pressed() and not event.alt_pressed:
			_random()
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()


func _item_input(event: InputEvent, item: String) -> void:
	if event is InputEventJoypadMotion:
		return
	if event.is_action_pressed("ui_left", true) or event.is_action_pressed("ui_right", true):
		_step_look(item, 1 if event.is_action("ui_right") else -1)
		accept_event()


## Settings can return a shared (even global) dictionary. Never edit one in place.
func _colors() -> Dictionary:
	return settings.get_value("closet", game).duplicate() if game != "" else {}


func _remember(c: Dictionary) -> void:
	if not _history.has(game):
		_history[game] = []
	var stack: Array = _history[game]
	stack.append(c)
	if stack.size() > 32:
		stack.pop_front()


func _undo_edit() -> void:
	if not _history.get(game, []).is_empty():
		_set_colors(_history[game].pop_back(), false)


func _set_colors(c: Dictionary, remember: bool = true) -> void:
	if game == "" or c == _colors():
		return
	if remember and _mixing == "":
		_remember(_colors())
	settings.set_value("closet", c, game)
	if _mixing == "":
		_save()
	_refresh()


func _set_color(part: String, html: String) -> void:
	var c := _colors()
	if html == "":
		c.erase(part)
	else:
		c[part] = html
	_set_colors(c)


## A drag in the mixer is one edit, with live previews and one disk write.
func _start_mix(part: String) -> void:
	_before_mix = _colors()
	_mixing = part
	_fit_mixer()


## A full-size desktop picker can be taller than a phone in landscape.
func _fit_mixer() -> void:
	var button: ColorPickerButton = pickers[_mixing]
	var picker := button.get_picker()
	var popup := button.get_popup()
	var area := Vector2i(get_viewport_rect().size)
	var h := area.y
	var s := 1 if h < 540 or area.x < 360 else 2
	popup.theme = MegaTheme.build(s)
	popup.theme.set_stylebox("panel", "PopupPanel", MegaTheme.bevel(MegaTheme.ega(11), s, MegaTheme.SPACE))
	picker.presets_visible = h >= 900
	picker.sampler_visible = h >= 540
	picker.color_modes_visible = h >= 460
	picker.add_theme_constant_override("sv_height", clampi(h - (340 if s == 2 else 255), 90, 256))
	popup.reset_size()
	if popup.is_embedded():
		if not popup.size_changed.is_connected(_place_mixer):
			popup.size_changed.connect(_place_mixer.bind(popup))
		_place_mixer(popup)


func _place_mixer(popup: PopupPanel) -> void:
	var area := Vector2i(get_viewport_rect().size)
	popup.position = (area - popup.size - Vector2i(6, 6)).max(Vector2i.ZERO)


func _mix_color(c: Color, part: String) -> void:
	_set_color(part, "#" + c.to_html(false))


func _finish_mix() -> void:
	if _mixing == "":
		return
	_mixing = ""
	if _before_mix != _colors():
		_remember(_before_mix)
		_save()
		_refresh()


func _exit_tree() -> void:
	if _mixing != "" and _before_mix != _colors():
		settings.save()


func _step_color(part: String, d: int) -> void:
	var c := _colors()
	var n: int = 16 if _card_view() else choices.size()
	var at: int = -1
	if c.has(part):
		var now: Color = Color.html(c[part])
		for i: int in range(n):
			if choices[i].to_html(false) == now.to_html(false):
				at = i
				break
	at = posmod(at + 1 + d, n + 1) - 1
	_set_color(part, "" if at < 0 else "#" + choices[at].to_html(false))


func _change_mode(mode: String) -> void:
	if settings.get_value("closet_mode") != mode:
		settings.set_value("closet_mode", mode)
		_save()
		_show_mode()


func _show_mode() -> void:
	var simple: bool = settings.get_value("closet_mode") != "advanced"
	simple_box.visible = simple
	advanced_box.visible = not simple
	for b: Button in [_simple_tab, mode_button]:
		var active: bool = (b == _simple_tab) == simple
		b.add_theme_color_override("font_color", MegaTheme.ega(11 if active else 7))
		b.text = ("* " if active else "") + ("Simple" if b == _simple_tab else "Advanced")


func _choose_look(item: String, i: int) -> void:
	_set_colors(KeenCloset.with_look(item, _colors(), i))


func _step_look(item: String, d: int) -> void:
	var n: int = (KeenCloset.SIMPLE_LOOKS[item] as Array).size()
	var at: int = maxi(KeenCloset.simple_look(item, _colors()), -1)
	_choose_look(item, posmod(at + 1 + d, n + 1) - 1)


func _step_outfit(d: int) -> void:
	var at := posmod(maxi(0, outfit_index) + d, KeenCloset.OUTFITS.size())
	_set_colors(KeenCloset.OUTFITS[at][1].duplicate())


func _random() -> void:
	_set_colors(KeenCloset.random_outfit(RandomNumberGenerator.new()))


func _refresh() -> void:
	var c := _colors()
	_undo.disabled = _history.get(game, []).is_empty()
	_reset.disabled = c.is_empty()
	outfit_index = -1
	outfit_label.text = "Custom outfit"
	for i: int in range(KeenCloset.OUTFITS.size()):
		if c == KeenCloset.OUTFITS[i][1]:
			outfit_index = i
			outfit_label.text = KeenCloset.OUTFITS[i][0]
			break
	for item: String in KeenCloset.SIMPLE_ITEMS:
		var look: int = KeenCloset.simple_look(item, c)
		var sw: Array = simple_swatches[item]
		sw[0].color = Color.html(c[item]) if c.has(item) else Color.TRANSPARENT
		sw[1].color = Color.html(c["trim"]) if item == "helmet" and c.has("trim") else Color.TRANSPARENT
		sw[2].text = "Keen's own" if look == -1 else ("Custom" if look == -2 else String(KeenCloset.SIMPLE_LOOKS[item][look][0]))
		for i: int in range(_chips[item].size()):
			var chip: Button = _chips[item][i]
			chip.set_pressed_no_signal(look == i - 1)
	for part: String in KeenCloset.REGIONS:
		swatch_names[part].text = String(c[part]) if c.has(part) else "Default"
		if _mixing != part:
			pickers[part].color = Color.html(c[part]) if c.has(part) else Color.WHITE
	if game == "":
		return
	var fam: String = KeenCloset.family_of(game)
	var palette := KeenCloset.new(game, c).preview_palette(_card_view())
	for i: int in range(3):
		var frames: Array = []
		for nm: String in PREVIEW[fam][i][1]:
			if _frames.has(nm):
				frames.append(_picture(_frames[nm], palette))
		previews[i][1] = frames
	_draw_preview()


static func _picture(f: Dictionary, palette: Dictionary) -> ImageTexture:
	if f.has("replacement"):
		return f.replacement
	var w: int = f.w
	var h: int = f.h
	var img: Image = Image.create(w, h, false, Image.FORMAT_RGBA8)
	for k: int in range(w * h):
		if f.opaque[k] != 0:
			var code: int = f.codes[k]
			var c: Color = palette[code] if palette.has(code) else MegaTheme.ega(f.pixels[k])
			img.set_pixel(k % w, k / w, c)
	if f.has("texture"):
		f.texture.update(img)
	else:
		f.texture = ImageTexture.create_from_image(img)
	return f.texture


func _animate() -> void:
	_tick += 1
	_draw_preview()


func _draw_preview() -> void:
	for p: Array in previews:
		var frames: Array = p[1]
		p[0].texture = frames[_tick % frames.size()] if not frames.is_empty() else null
