# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
class_name Launcher
extends Control
## The launcher screen (SHELL-01): one tile per game, in the series' order,
## each saying whether the game was found (and which release), found but not
## supported (and what to do), or missing (and where to put it). A line
## above the tiles counts them. The look (J-12): Megarocket's own, rebuilt
## fresh (MegaTheme): deep space with stars, the rocket and wordmark, each
## game's tile framed in its accent colour, Megarocket's pixel font, at a
## whole-number pixel scale; the selected game's details on a line below.
##
## show_results() takes GameFinder's results; on its own the screen scans
## (Steam, GOG and the folders in `extra_folders`) once it is in the tree.

const GAMES: Array = [
	["keen1", "Commander Keen 1", "Marooned on Mars"],
	["keen2", "Commander Keen 2", "The Earth Explodes"],
	["keen3", "Commander Keen 3", "Keen Must Die!"],
	["keen4", "Commander Keen 4", "Secret of the Oracle"],
	["keen5", "Commander Keen 5", "The Armageddon Machine"],
	["keen6", "Commander Keen 6", "Aliens Ate My Baby Sitter!"],
	["kdreams", "Keen Dreams", ""],
]
## A swipe through the carousel must never open the game underneath it.
var _pressed_tile: String = ""
var _press_pos: Vector2

## Folders the player chose (settings' game_folders); scanned with Steam and GOG.
var extra_folders: PackedStringArray = PackedStringArray()
## The shell's settings (SHELL-05); a test gives its own file.
var settings: Settings = null
var settings_path: String = Settings.default_path()
## SHELL-07: one copy at a time. The lock holds the running copy's process id.
var lock_path: String = Settings.user_dir().path_join("megarocket.lock")
## Another copy holds the lock: the screen says so and waits for Enter.
var waiting_for_other: bool = false
var _wait_panel: PanelContainer = null
## Set false by a test that supplies results itself.
var scan_on_ready: bool = true
## Make each found game's title art (J-12) on a background thread.
var make_art: bool = true
var _art_thread: Thread = null
var _art_queue: Array = []
var _art_mutex: Mutex = Mutex.new()
## id -> true once the tile shows its title art
var art_shown: Dictionary = {}

var summary: Label
var _tools: HFlowContainer
var _add: Button
var _top_actions: HBoxContainer
var _frames: Dictionary = {}
var _initial_scan: bool = true
var _launch_errors: Dictionary = {}
var _art_sources: Dictionary = {}
var _art_failed: Dictionary = {}
var grid: GridContainer
var scroll: ScrollContainer
var howto_button: Button
var quit_button: Button
## The quit box over the launcher while it asks (the Quit button, Escape).
var quit_box: Control = null
## J-12's look: the backdrop, the mark, the pixel scale it is all drawn at, and the selected game's
## details and the controls on the lines under the tiles.
var starfield: Starfield = null
var brand: BrandHeader = null
var pixel: int = 0
var details: Label = null
var hints: Label = null
var selected: String = ""
## AND-02: where imported games live (the importer's games_root), and the import under way.
var imported_games_root: String = OS.get_user_data_dir().path_join("games")
var import_page: PanelContainer = null
var import_results: Array = []
var _import_thread: Thread = null
var _import_label: Label = null
## SHELL-10: the export button and page, and the export under way.
var export_button: Button = null
var export_page: PanelContainer = null
var export_results: Array = []
var export_progress: Dictionary = {}    # game id -> files written so far (the most seen)
var _export_thread: Thread = null
var _export_label: Label = null
## The how-to page (J-12), over the tiles while open.
var howto: PanelContainer = null
## V15-06 / V15-01: Keen's Closet and the asset packs, pages of this screen (the user, 2026-10-11: opened
## from the main screen in the same window, Back returning here with the focus where it was)
var closet_button: Button = null
var packs_button: Button = null
var closet_page: ClosetPage = null
var packs_page: PacksPage = null
## V15-05: the Asset Studio, a page of this screen as the closet is (the asset packs page stays beside it)
var studio_button: Button = null
var studio_page: StudioPage = null
## SHELL-16: the folder chooser while it is up, and the control the keys go back to when it closes.
var folder_chooser: FolderChooser = null
var _chooser_return: Control = null
## The finder the scans use (a new one if null); a test gives one whose Steam and GOG readers find nothing.
var finder: GameFinder = null
## One sideways row on displays too short for the grid.
var carousel: bool = false
## id -> the tile's PanelContainer
var tiles: Dictionary = {}
## id -> "found" | "unsupported" | "missing"
var states: Dictionary = {}
## id -> the GameFinder result shown on its tile
var found_results: Dictionary = {}
## The game being played, if any (SHELL-02: launched from a tile, back here when it ends).
var host: GameHost = null
var _page: Control
## V15-03: Keen Maker, opened from its button in this window (the launcher steps aside as for a game), and
## the button the focus goes back to when it closes.
var maker: MakerScreen = null
var maker_button: Button = null


## The UI's scale for a screen: phones and tablets by density (Android's
## 160 dpi is 1), never below 1; desktops 1.
static func scale_for(dpi: int, mobile: bool) -> float:
	if not mobile or dpi <= 0:
		return 1.0
	return maxf(1.0, dpi / 160.0)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if is_inside_tree() and get_window() != null:
		get_window().content_scale_factor = scale_for(DisplayServer.screen_get_dpi(), OS.has_feature("mobile"))
	# the log's first line: what is running where (SHELL-09; AND-01 reads it)
	ShellMessages.note("Megarocket %s on %s (%s), sound chip %s" % [ProjectSettings.get_setting("application/config/version", ""),
		OS.get_name(), RenderingServer.get_current_rendering_method(), "ready" if ClassDB.class_exists("D2Opl") else "missing"])
	settings = Settings.new(settings_path)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST    # the pixel font and the frames stay hard
	starfield = Starfield.new()
	add_child(starfield)
	if other_copy_running():
		_show_wait()
	extra_folders = PackedStringArray(settings.get_value("game_folders"))
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page = margin
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	margin.add_child(column)
	brand = BrandHeader.new()
	brand.name = "Brand"
	var top: HFlowContainer = HFlowContainer.new()
	top.alignment = FlowContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("h_separation", 8)
	top.add_child(brand)
	_tools = HFlowContainer.new()
	_tools.alignment = FlowContainer.ALIGNMENT_CENTER
	_tools.add_theme_constant_override("h_separation", 8)
	_top_actions = HBoxContainer.new()
	_top_actions.add_theme_constant_override("separation", 8)
	top.add_child(_top_actions)
	howto_button = Button.new()
	howto_button.name = "HowTo"
	howto_button.text = "How to add games"
	howto_button.pressed.connect(show_howto)
	var add: Button = Button.new()
	add.name = "AddFolder"
	add.text = "Import games" if OS.has_feature("android") else "Add a folder"
	add.pressed.connect(_pick_folder)
	_add = add
	maker_button = Button.new()
	maker_button.name = "KeenMaker"
	maker_button.text = "Keen Maker"
	maker_button.pressed.connect(open_maker)
	_top_actions.add_child(maker_button)
	# SHELL-10: the games found here, ready for the Android app (not on Android itself)
	export_button = Button.new()
	export_button.name = "ExportAndroid"
	export_button.text = "Export for Android"
	export_button.disabled = true
	export_button.visible = not OS.has_feature("android")
	export_button.pressed.connect(show_export)
	_tools.add_child(add)
	_tools.add_child(export_button)
	closet_button = Button.new()
	closet_button.name = "Closet"
	closet_button.text = "Keen's Closet"
	closet_button.pressed.connect(show_closet)
	_top_actions.add_child(closet_button)
	packs_button = Button.new()
	packs_button.name = "Packs"
	packs_button.text = "Asset packs"
	packs_button.pressed.connect(show_packs)
	_tools.add_child(packs_button)
	studio_button = Button.new()
	studio_button.name = "Studio"
	studio_button.text = "Asset Studio"
	studio_button.pressed.connect(show_studio)
	_tools.add_child(studio_button)
	_tools.add_child(howto_button)
	# a way out in fullscreen too (Escape on this screen asks the same); Android leaves by Back
	quit_button = Button.new()
	quit_button.name = "Quit"
	quit_button.text = "Quit"
	quit_button.visible = not OS.has_feature("android")
	quit_button.pressed.connect(confirm_quit)
	_top_actions.add_child(quit_button)
	column.add_child(top)
	summary = Label.new()
	summary.name = "Summary"
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.add_theme_color_override("font_color", MegaTheme.ega(11))
	column.add_child(summary)
	grid = GridContainer.new()
	grid.name = "Tiles"
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll = ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)
	column.add_child(scroll)
	scroll.resized.connect(_layout)
	grid.resized.connect(_reveal_focus.call_deferred)
	details = Label.new()
	details.name = "Details"
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.custom_minimum_size = Vector2(0, 1)
	details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(details)
	column.add_child(_tools)
	hints = Label.new()
	hints.name = "Hints"
	hints.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hints.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hints.add_theme_color_override("font_color", MegaTheme.ega(7))
	column.add_child(hints)
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for pair: Array in [[maker_button, "Build a level, then jump in and play it."],
			[closet_button, "Try on outfits and mix your own colours."],
			[add, "Choose a folder with your original game files."],
			[export_button, "Copy your games to a folder or ZIP for your phone."],
			[packs_button, "Choose which picture packs appear in your games."],
			[studio_button, "Swap a picture and make your own pack."],
			[howto_button, "See which files each game needs and where to find them."],
			[quit_button, "Close Megarocket."]]:
		var b: Button = pair[0]
		b.tooltip_text = pair[1]
		b.focus_entered.connect(_describe_tool.bind(pair[1]))
	for g: Array in GAMES:
		var tile: PanelContainer = _make_tile(g[0], g[1])
		tiles[g[0]] = tile
		grid.add_child(tile)
	resized.connect(_layout)
	_apply_pixel_scale()
	_layout()
	show_results([])
	(tiles[GAMES[0][0]] as Control).grab_focus.call_deferred()    # keyboard and pad work at once (ui_* moves between tiles)
	if not waiting_for_other:
		take_lock()
		if scan_on_ready:
			call_deferred("_scan")


func _scan() -> void:
	var f: GameFinder = finder if finder != null else GameFinder.new()
	show_results(f.scan_all(scan_roots()))
	if _initial_scan and _page.visible and not waiting_for_other:
		_initial_scan = false
		for g: Array in GAMES:
			if states[g[0]] == "found":
				(tiles[g[0]] as Control).grab_focus()
				return
		_add.grab_focus()


## The folders scanned besides Steam and GOG: the player's own, the games
## imported into the app's storage (AND-02) once there are any, and a portable
## copy's "Megarocket Games" folder beside the program (a SHELL-10 export).
func scan_roots() -> PackedStringArray:
	var roots: PackedStringArray = PackedStringArray(extra_folders)
	if DirAccess.dir_exists_absolute(imported_games_root):
		roots.append(imported_games_root)
	if Settings.portable_dir() != "":
		var beside: String = Settings.portable_dir().get_base_dir().path_join(GameExporter.FOLDER)
		if DirAccess.dir_exists_absolute(beside) and not roots.has(beside):
			roots.append(beside)
	return roots


## J-12's look at the pixel scale this window size takes: the theme, the backdrop, the mark and the
## tiles' frames are made again whenever it changes.
func _apply_pixel_scale() -> void:
	var s: int = MegaTheme.pixel_scale(size if size.x > 0 else Vector2(1280, 720))
	if s == pixel:
		return
	pixel = s
	_frames.clear()
	theme = MegaTheme.build(s)
	if starfield != null:
		starfield.pixel = s
	if brand != null:
		brand.pixel = s
	for id: String in tiles:
		_style_tile(id)


## A tile's frame and name. The selected tile is the one in yellow (the focus colour of every button
## and box in Megarocket), lit; the others keep their game's colour, dimmed (the user, 2026-10-10: with
## every frame its own colour and the selected one only a little brighter, which game was selected was
## not clear). A missing game's tile is grey.
func _style_tile(id: String) -> void:
	var tile: PanelContainer = tiles[id]
	var s: int = maxi(pixel, 1)
	var c: Color = MegaTheme.accent(id)
	var present: bool = states.get(id, "missing") != "missing"
	var on: bool = tile.has_focus()
	var frame: Color = MegaTheme.ega(14) if on else (MegaTheme.dark_of(c).lerp(c, 0.5) if present else MegaTheme.ega(8))
	var key: String = frame.to_html() + ("+" if present else "-")
	if not _frames.has(key):
		_frames[key] = MegaTheme.bevel(frame, s, Color8(0, 0, 12) if present else MegaTheme.SPACE)
	tile.add_theme_stylebox_override("panel", _frames[key])
	tile.get_child(0).modulate = Color.WHITE if on else Color(0.84, 0.84, 0.84)
	var n: Label = tile.get_child(0).get_node("Name")
	n.add_theme_color_override("font_color", (MegaTheme.ega(15) if on else c) if present else MegaTheme.ega(7))
	var st: Label = tile.get_child(0).get_node("Status")
	var brief: Label = tile.get_child(0).get_node("Brief")
	var found: bool = states.get(id, "") == "found"
	# a found game's status is one short line; a game stopped by an error shows it whole
	var short: bool = found and st.text.begins_with("Ready")
	st.visible = short
	st.autowrap_mode = TextServer.AUTOWRAP_OFF if short else TextServer.AUTOWRAP_WORD_SMART
	st.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	st.clip_text = short
	st.add_theme_color_override("font_color", MegaTheme.ega(10) if short else MegaTheme.ega(12))
	brief.visible = not short
	brief.text = "Add game" if states.get(id, "missing") == "missing" else ("Try again" if found else "Check files")
	var empty: Label = tile.get_child(0).get_node("EmptyArt")
	empty.visible = not art_shown.has(id)
	empty.text = ("Play" if _art_failed.has(id) else "...") if found else ("+" if states.get(id, "missing") == "missing" else "?")
	empty.add_theme_font_size_override("font_size", MegaTheme.line_size() * 3 * s)
	empty.add_theme_color_override("font_color", c if on else MegaTheme.ega(8))
	brief.add_theme_color_override("font_color", MegaTheme.ega(7) if states.get(id, "missing") == "missing" else MegaTheme.ega(14))


## A single predictable line for a focused tool. Keep the selected episode for
## the creative pages even when the player navigates from its tile to a button.
func _describe_tool(description: String) -> void:
	details.text = description
	hints.text = _hint("Open")


func _hint(action: String) -> String:
	if OS.has_feature("mobile") and Input.get_connected_joypads().is_empty():
		return "Swipe to browse   Tap to " + action.to_lower() if carousel else "Tap to " + action.to_lower()
	if size.x < 560:
		return "Enter / A  " + action + "    Esc / B  Back"
	return "Arrows / Stick  Move     Enter / A  " + action + "     Esc / B  Back"


func _select(id: String) -> void:
	selected = id
	_style_tile(id)
	var game: Array = GAMES[tiles[id].get_index()]
	var title: String = game[1] if game[2] == "" else game[2]
	var found: bool = states[id] == "found"
	hints.text = _hint("Play" if found else _add.text)
	if _launch_errors.has(id):
		details.text = _launch_errors[id]
	elif found:
		details.text = title + "  /  " + str(found_results[id].version)
	elif states[id] == "unsupported":
		details.text = _status_label(tiles[id]).text
	else:
		details.text = str(game[1]) + "  -  " + _looks_for(id)


## Use the actual space left by the wrapping controls. Nominal window dimensions
## cannot tell us how many rows the header or a long message has taken.
func _layout() -> void:
	if grid == null:
		return
	_apply_pixel_scale()
	var s: int = maxi(pixel, 1)
	var compact: bool = size.x / s < 560 or size.y / s < 320
	var gap: int = 6 * s
	_top_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_actions.alignment = BoxContainer.ALIGNMENT_CENTER if size.x < 470 * s else BoxContainer.ALIGNMENT_END
	# A 440 dpi landscape phone is only ~390 logical pixels high.
	# Enlarge type and targets independently from the border thickness.
	var large: bool = s == 1 and size.x >= 710 and size.y >= 350
	var type_scale: int = 2 if large else s
	var line: int = MegaTheme.line_size() * type_scale
	var usable: float = maxf(1, size.x - 32)
	var room: float = scroll.size.y if scroll.size.y > 1 else size.y - 32 - 7 * line
	howto_button.text = "Help" if compact or large else "How to add games"
	export_button.text = "Export" if compact or large else "Export for Android"
	summary.add_theme_font_size_override("font_size", line)
	details.add_theme_font_size_override("font_size", line)
	for b: Button in [maker_button, closet_button, _add, packs_button, studio_button, export_button, howto_button, quit_button]:
		b.custom_minimum_size.y = (42 if large else 34) if s == 1 else 0
		b.add_theme_font_size_override("font_size", line if not (large and export_button.visible and size.x < 810) else MegaTheme.line_size())
	grid.add_theme_constant_override("h_separation", gap)
	grid.add_theme_constant_override("v_separation", gap)
	var label_h: float = 2 * line + 14 * s + 6
	var cols: int = 2 if size.y > size.x else 4
	var rows: int = 8 / cols
	var w: float = floorf((usable - (cols - 1) * gap) / cols)
	var h: float = floorf((room - (rows - 1) * gap) / rows)
	carousel = size.y < 440 or w < 100 * s or h < label_h + 26 * s
	grid.columns = GAMES.size() if carousel else cols
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO if carousel else ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	grid.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN if carousel else Control.SIZE_SHRINK_CENTER
	grid.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if carousel:
		h = maxf(label_h + 8, room - 18)
		w = floorf(minf(usable * (0.86 if size.y > size.x else 0.32), maxf(112 * s, (h - label_h) * 1.6 + 14 * s)))
	var art_h: float = maxf(1, floorf(minf(h - label_h, (w - 14 * s) / 1.6)))
	var tile_h: float = art_h + label_h
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and focused is Button and _page.is_ancestor_of(focused):
		hints.text = _hint("Open")
	elif selected != "" and tiles[selected].has_focus():
		hints.text = _hint("Play" if states[selected] == "found" else _add.text)
	for id: String in tiles:
		var box: VBoxContainer = tiles[id].get_child(0)
		box.add_theme_constant_override("separation", 2)
		(tiles[id] as Control).custom_minimum_size = Vector2(w, tile_h)
		box.get_node("Art").custom_minimum_size = Vector2(0, art_h)
		box.get_node("EmptyArt").custom_minimum_size = Vector2(0, art_h)
		for part: String in ["Name", "Brief", "Status"]:
			box.get_node(part).add_theme_font_size_override("font_size", line)
		var full: String = _title_of(id)
		box.get_node("Name").text = full.trim_prefix("Commander ") if w - 14 * s < full.length() * (PixelFontData.W + 1) * type_scale else full


func _reveal_focus() -> void:
	if is_inside_tree() and _page.visible:
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and grid.is_ancestor_of(focused):
			scroll.ensure_control_visible(focused)


func _make_tile(id: String, name_text: String) -> PanelContainer:
	var tile: PanelContainer = PanelContainer.new()
	tile.name = id
	tile.mouse_filter = Control.MOUSE_FILTER_PASS
	tile.focus_mode = Control.FOCUS_ALL
	tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tile.gui_input.connect(_tile_input.bind(id))
	tile.focus_entered.connect(_select.bind(id))
	tile.focus_exited.connect(_style_tile.bind(id))
	var box: VBoxContainer = VBoxContainer.new()
	tile.add_child(box)
	var art: TextureRect = TextureRect.new()
	art.name = "Art"
	art.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	art.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR    # a title screen shrunk to a tile reads better smoothed
	art.visible = false
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(art)
	var empty := Label.new()
	empty.name = "EmptyArt"
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	empty.clip_text = true
	empty.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(empty)
	var n: Label = Label.new()
	n.name = "Name"
	n.text = name_text
	n.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	n.clip_text = true
	box.add_child(n)
	var st: Label = Label.new()
	st.name = "Status"
	st.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(st)
	# a missing or unrunnable game's tile says so in two words; its full message (Status, kept for
	# the details line and the message rule) shows on the details line when the tile is selected
	var brief: Label = Label.new()
	brief.name = "Brief"
	brief.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	brief.clip_text = true
	brief.visible = false
	box.add_child(brief)
	for label: Label in [n, st, brief]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return tile


## GameFinder's results -> each tile's state and text. A supported release
## wins over an unsupported one of the same game.
func show_results(results: Array) -> void:
	var best: Dictionary = {}
	for r: Dictionary in results:
		var cur: Variant = best.get(r.id)
		if cur == null or (r.status == GameFinder.STATUS_OK and (cur as Dictionary).status != GameFinder.STATUS_OK):
			best[r.id] = r
	var found: int = 0
	for g: Array in GAMES:
		var id: String = g[0]
		var st: Label = _status_label(tiles[id])
		var r: Variant = best.get(id)
		var source: String = TitleArt.cache_path(r) if r != null and r.status == GameFinder.STATUS_OK else ""
		if _art_sources.get(id, "") != source:
			art_shown.erase(id)
			_art_failed.erase(id)
			var art: TextureRect = tiles[id].get_child(0).get_node("Art")
			art.visible = false
			art.texture = null
		_art_sources[id] = source
		_launch_errors.erase(id)
		found_results.erase(id)
		if r != null:
			found_results[id] = r
		if r == null:
			states[id] = "missing"
			st.text = ShellMessages.missing(_looks_for(id))
		elif (r as Dictionary).status == GameFinder.STATUS_OK:
			states[id] = "found"
			found += 1
			st.text = "Ready  " + String(r.version).get_slice(" ", 0)
		else:
			states[id] = "unsupported"
			st.text = ShellMessages.not_run(r.version if r.version != "" else r.title, r.message)
	if make_art:
		_queue_art()
	summary.text = "%d of %d games found." % [found, GAMES.size()] if found > 0 else \
		"No games yet. " + _add.text + " to start."
	if settings != null and settings.error != "":
		summary.text += "\n" + settings.error
	ShellMessages.note(summary.text)
	if export_button != null:
		export_button.disabled = not GameExporter.can_export(found_results.values())
	for g: Array in GAMES:
		_style_tile(g[0])
	if selected != "" and tiles[selected].has_focus():
		_select(selected)


## What the finder looks for, short: the releases' executables and versions.
## (KnownFiles.REMEDY has the full advice, for a detail view.)
static func _looks_for(id: String) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for s: Dictionary in KnownFiles.SETS:
		if s.id == id:
			parts.append("%s %s" % [s.exe, s.version])
	return "Looks for " + " or ".join(parts) + "."


# ---- one copy at a time (SHELL-07)

## True when the lock names a process that is still running (not this one).
## Android runs one copy of an app by itself (and cannot ask about another
## app's process), so there is nothing to check there.
func other_copy_running() -> bool:
	if OS.has_feature("android") or not FileAccess.file_exists(lock_path):
		return false
	var pid: int = FileAccess.get_file_as_string(lock_path).strip_edges().to_int()
	return pid > 0 and pid != OS.get_process_id() and OS.is_process_running(pid)


func take_lock() -> void:
	var f: FileAccess = FileAccess.open(lock_path, FileAccess.WRITE)
	if f != null:
		f.store_string(str(OS.get_process_id()))
		f.close()


func _show_wait() -> void:
	waiting_for_other = true
	_wait_panel = PanelContainer.new()
	_wait_panel.name = "AlreadyRunning"
	_wait_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var l: Label = Label.new()
	l.text = ShellMessages.already_running()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_wait_panel.add_child(l)
	add_child.call_deferred(_wait_panel)


## Enter: start anyway (this copy takes the lock).
func start_anyway() -> void:
	if not waiting_for_other:
		return
	waiting_for_other = false
	_wait_panel.queue_free()
	_wait_panel = null
	take_lock()
	if scan_on_ready:
		_scan.call_deferred()


# ---- a folder the player chooses (SHELL-05's game_folders)

## Add a folder: Megarocket's own folder chooser (SHELL-16), starting at the folder added last (or the
## home folder); Android keeps the system's picker (AND-02).
func _pick_folder() -> void:
	if OS.has_feature("android"):
		var fd: FileDialog = FileDialog.new()
		fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
		fd.access = FileDialog.ACCESS_FILESYSTEM
		fd.title = "Choose a folder with Keen games in it"
		fd.use_native_dialog = true    # the system's picker (AND-02)
		fd.dir_selected.connect(func(dir: String) -> void:
			ShellMessages.note("Folder chosen: %s" % dir)
			if dir.begins_with("content://") and AndroidSaf.available():
				import_games(GameImporter.SafSource.new(dir))    # Android: read through the picker's grant, copied in
			else:
				add_folder(dir)
			fd.queue_free())
		fd.canceled.connect(fd.queue_free)
		add_child(fd)
		fd.popup_centered_ratio(0.7)
		return
	var fc: FolderChooser = FolderChooser.new()    # (its title and button say Add this folder)
	fc.start_dir = extra_folders[extra_folders.size() - 1] if not extra_folders.is_empty() else ""
	open_chooser(fc)
	fc.chosen.connect(func(dir: String) -> void:
		close_chooser()
		add_folder(dir))


## SHELL-16: Megarocket's folder chooser `fc` (set up, not yet shown) over the launcher or the export page,
## framed in its look; the keys and the pad stay in it while it is up, and come back to the button that
## opened it.
func open_chooser(fc: FolderChooser) -> void:
	close_chooser()
	fc.canceled.connect(close_chooser)
	_chooser_return = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	for p: Control in [_page, export_page, studio_page, packs_page]:
		if p != null:
			p.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	folder_chooser = fc
	add_child(fc)


func close_chooser() -> void:
	if folder_chooser == null:
		return
	folder_chooser.queue_free()
	folder_chooser = null
	for p: Control in [_page, export_page, studio_page, packs_page]:
		if p != null:
			p.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if is_instance_valid(_chooser_return) and _chooser_return.is_visible_in_tree():
		_chooser_return.grab_focus()
	_chooser_return = null


## Remembers a folder (saved at once) and scans again. False if it was known.
func add_folder(dir: String) -> bool:
	var known: Array = settings.get_value("game_folders")
	if known.has(dir):
		if scan_on_ready:
			_scan.call_deferred()
		return false
	known.append(dir)
	settings.set_value("game_folders", known)
	if not settings.save():
		summary.text = ShellMessages.settings_not_saved(settings.path.get_file())
	extra_folders = PackedStringArray(known)
	if scan_on_ready:
		_scan.call_deferred()
	return true


# ---- importing games into the app's storage (AND-02)

## Copies the games a source holds into the app's storage on a thread, with a
## page showing each file as it comes and then each game's result; Done (or
## Enter, or A) closes it and the tiles are scanned again.
func import_games(source: Object) -> void:
	if _import_thread != null:
		return
	import_results = []
	import_page = PanelContainer.new()
	import_page.name = "ImportPage"
	import_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 24)
	import_page.add_child(m)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	m.add_child(col)
	_import_label = Label.new()
	_import_label.name = "Progress"
	_import_label.text = "Looking at the folder..."
	_import_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_import_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(_import_label)
	add_child(import_page)
	_page.visible = false
	var importer: GameImporter = GameImporter.new()
	importer.games_root = imported_games_root
	importer.progress = func(what: String, done: int, total: int) -> void:
		_set_import_text.call_deferred("Copying %d of %d: %s" % [done, total, what])
	_import_thread = Thread.new()
	_import_thread.start(func() -> void:
		var results: Array = importer.import_from(source)
		_import_done.call_deferred(results))


func _set_import_text(text: String) -> void:
	if _import_label != null:
		_import_label.text = text


func _import_done(results: Array) -> void:
	if _import_thread != null:
		_import_thread.wait_to_finish()
		_import_thread = null
	import_results = results
	var lines: PackedStringArray = PackedStringArray()
	for r: Dictionary in results:
		lines.append(("Imported: " if r.ok else "Not imported: ") + String(r.message))
		ShellMessages.note(lines[lines.size() - 1])
	_set_import_text("\n\n".join(lines))
	var done: Button = Button.new()
	done.name = "Done"
	done.text = "Done"
	done.pressed.connect(close_import)
	_import_label.get_parent().add_child(done)
	done.grab_focus()


func close_import() -> void:
	if import_page == null or _import_thread != null:
		return
	import_page.queue_free()
	import_page = null
	_import_label = null
	_page.visible = true
	_add.grab_focus()
	if scan_on_ready:
		_scan.call_deferred()


# ---- export for Android (SHELL-10)

## The export page: where to (a folder, or one ZIP), then each game as it is
## written and its result.
func show_export() -> void:
	if export_page != null or not GameExporter.can_export(found_results.values()):
		return
	export_page = PanelContainer.new()
	export_page.name = "ExportPage"
	export_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 24)
	export_page.add_child(m)
	var col: VBoxContainer = VBoxContainer.new()
	col.name = "Column"
	col.add_theme_constant_override("separation", 12)
	m.add_child(col)
	_export_label = Label.new()
	_export_label.name = "Progress"
	_export_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_export_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var n: int = GameExporter.exportable(found_results.values()).size()
	_export_label.text = ("Export the %d game%s found here for Megarocket on Android: their files go into a folder named \"%s\" " +
		"(or one ZIP), with a note saying what to do on the phone. Your games' own folders are only read.") % [n, "" if n == 1 else "s", GameExporter.FOLDER]
	col.add_child(_export_label)
	var row: HBoxContainer = HBoxContainer.new()
	row.name = "Choices"
	for spec: Array in [["ToFolder", "To a folder", false], ["AsZip", "As a ZIP", true]]:
		var b: Button = Button.new()
		b.name = spec[0]
		b.text = spec[1]
		b.pressed.connect(_pick_export_target.bind(spec[2]))
		row.add_child(b)
	var back: Button = Button.new()
	back.name = "Back"
	back.text = "Back"
	back.pressed.connect(close_export)
	row.add_child(back)
	col.add_child(row)
	add_child(export_page)
	_page.visible = false
	(row.get_child(0) as Button).grab_focus()


## Where the export goes, in Megarocket's folder chooser (SHELL-16): the folder the "Megarocket Games"
## folder goes into, or the one the ZIP is saved in under its own name (the box says when one is already
## there and would be replaced).
func _pick_export_target(as_zip: bool) -> void:
	var zip_name: String = GameExporter.FOLDER + ".zip"
	var fc: FolderChooser = FolderChooser.new()
	fc.look_for_games = false
	if as_zip:
		fc.title_text = "Where to save %s" % zip_name
		fc.accept_text = "Save the ZIP here"
		fc.file_name = zip_name
	else:
		fc.title_text = "Where to put the \"%s\" folder" % GameExporter.FOLDER
		fc.accept_text = "Export here"
		fc.note_text = "The \"%s\" folder goes inside the folder shown." % GameExporter.FOLDER
	fc.start_dir = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	open_chooser(fc)
	fc.chosen.connect(func(dir: String) -> void:
		close_chooser()
		export_games(dir.path_join(zip_name) if as_zip else dir, as_zip))


## Writes the export (into `target`, or as the ZIP `target`) on a thread.
func export_games(target: String, as_zip: bool) -> void:
	if export_page == null:
		show_export()
	if export_page == null or _export_thread != null:
		return
	var choices: Node = export_page.find_child("Choices", true, false)
	if choices != null:
		choices.queue_free()
	export_results = []
	export_progress = {}
	_export_label.text = "Exporting..."
	var games: Array = found_results.values()
	_export_thread = Thread.new()
	_export_thread.start(func() -> void:
		var ex: GameExporter = GameExporter.new()
		var progress: Callable = func(id: String, done: int, total: int) -> void:
			_export_step.call_deferred(id, done, total)
		var results: Array = ex.export_zip(games, target, progress) if as_zip else ex.export_folder(games, target, progress)
		_export_done.call_deferred(results, ex.error, target))


func _export_step(id: String, done: int, total: int) -> void:
	export_progress[id] = maxi(int(export_progress.get(id, 0)), done)
	if _export_label != null:
		_export_label.text = "%s: %d of %d files" % [_title_of(id), done, total]


func _export_done(results: Array, error: String, target: String) -> void:
	if _export_thread != null:
		_export_thread.wait_to_finish()
		_export_thread = null
	export_results = results
	var lines: PackedStringArray = PackedStringArray()
	if error != "":
		lines.append(error)
	for r: Dictionary in results:
		lines.append(("Exported: " if r.ok else "Not exported: ") + String(r.message))
	if error == "" and not results.is_empty():
		lines.append(ShellMessages.say("The export is in %s" % target, "Copy it to the phone, then choose Import games there and pick it."))
	for l: String in lines:
		ShellMessages.note(l)
	_export_label.text = "\n\n".join(lines)
	var done: Button = Button.new()
	done.name = "Done"
	done.text = "Done"
	done.pressed.connect(close_export)
	_export_label.get_parent().add_child(done)
	done.grab_focus()


func close_export() -> void:
	if export_page == null or _export_thread != null:
		return
	export_page.queue_free()
	export_page = null
	_export_label = null
	_page.visible = true
	if export_button != null:
		export_button.grab_focus()


# ---- the how-to page (J-12)

## Where Megarocket looks and what each game needs, in plain words.
static func howto_text() -> String:
	if ShellMessages.android():
		return "\n".join(PackedStringArray([
			"Bringing games to the phone",
			"",
			"1. On your PC, choose Export for Android. Copy the exported folder to your phone. You can also copy your original game folders or put an exported ZIP in a folder.",
			"",
			"2. Tap Import games. Open the folder you copied, choose Use this folder, then Allow.",
			"",
			"3. Check the list, tap Done, then tap a game to play. Your original files stay untouched.",
			"",
			"What each game needs",
			""]) + _remedies())
	var lines: PackedStringArray = PackedStringArray([
		"Where Megarocket looks",
		"",
		"Megarocket checks your Steam libraries and GOG Galaxy installations automatically. In Steam, it looks for Keen 1 to 5 and the DOS/EGA folder in Keen Dreams Definitive Edition.",
		"",
		"Missing a game? Choose Add a folder and select the folder with the original files. Megarocket remembers it and checks up to two folders deep.",
		"",
		"Megarocket only reads the games' files. It never changes or adds anything in a game's folder.",
		"",
		"What each game needs",
		""])
	lines.append_array(_remedies())
	return "\n".join(lines)


static func _remedies() -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for g: Array in GAMES:
		out.append("%s: %s" % [g[1], KnownFiles.REMEDY.get(g[0], "")])
	return out


func show_howto() -> void:
	if howto != null:
		return
	howto = PanelContainer.new()
	howto.name = "HowToPage"
	howto.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var m: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 24)
	howto.add_child(m)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	m.add_child(col)
	var text: RichTextLabel = RichTextLabel.new()
	text.name = "Text"
	text.text = howto_text() + "\n\nLog file\n" + ShellMessages.log_path()
	text.selection_enabled = true
	if OS.has_feature("mobile") and pixel == 1:
		text.add_theme_font_size_override("normal_font_size", 2 * MegaTheme.line_size())
	text.fit_content = false
	text.focus_mode = Control.FOCUS_ALL
	text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(text)
	var back: Button = Button.new()
	back.name = "Back"
	back.text = "Back"
	back.pressed.connect(close_howto)
	col.add_child(back)
	add_child(howto)
	_page.visible = false
	back.grab_focus()


# ---- the creative suite's pages (V15-06, V15-01)

## The games the player owns (id -> the finder's result) and every game's title.
func _owned() -> Array:
	var owned: Dictionary = {}
	var names: Dictionary = {}
	for g: Array in GAMES:
		names[g[0]] = g[1]
		if states.get(g[0], "") == "found" and found_results.has(g[0]):
			owned[g[0]] = found_results[g[0]]
	return [owned, names]


func show_closet() -> void:
	if closet_page != null:
		return
	var o: Array = _owned()
	closet_page = ClosetPage.new()
	closet_page.closed.connect(close_closet)
	add_child(closet_page)
	_page.visible = false
	closet_page.open(settings, o[0], o[1], selected, pixel)


func close_closet() -> void:
	if closet_page == null:
		return
	closet_page.queue_free()
	closet_page = null
	_page.visible = true
	closet_button.grab_focus()


func show_packs() -> void:
	if packs_page != null:
		return
	var o: Array = _owned()
	packs_page = PacksPage.new()
	packs_page.closed.connect(close_packs)
	packs_page.open_chooser_fn = open_chooser
	packs_page.close_chooser_fn = close_chooser
	add_child(packs_page)
	_page.visible = false
	packs_page.open(settings, o[0], o[1], selected)


func close_packs() -> void:
	if packs_page == null:
		return
	packs_page.queue_free()
	packs_page = null
	_page.visible = true
	packs_button.grab_focus()


## V15-05: the Asset Studio, on the game picked on the main screen; its Asset packs button shows that page
## in its place (Back there returns to the main screen).
func show_studio() -> void:
	if studio_page != null:
		return
	var o: Array = _owned()
	studio_page = StudioPage.new()
	studio_page.closed.connect(close_studio)
	studio_page.packs_wanted.connect(func() -> void:
		close_studio()
		show_packs())
	studio_page.open_chooser_fn = open_chooser
	studio_page.close_chooser_fn = close_chooser
	add_child(studio_page)
	_page.visible = false
	studio_page.open(settings, o[0], o[1], selected, pixel)


func close_studio() -> void:
	if studio_page == null:
		return
	close_chooser()
	studio_page.queue_free()
	studio_page = null
	_page.visible = true
	studio_button.grab_focus()


func close_howto() -> void:
	if howto == null:
		return
	howto.queue_free()
	howto = null
	_page.visible = true
	howto_button.grab_focus()


func _input(event: InputEvent) -> void:
	# SHELL-15 (the user, 2026-10-10: on the launcher only the sticks did anything): Godot 4.7's built-in
	# ui_accept holds Enter and Space only and ui_cancel Escape only (the d-pad and left stick are in
	# ui_left..ui_down, so they moved the focus), so a controller's A and Start press the focused control
	# as Enter does and B goes back as Escape does: the same action events, sent through Input, which
	# delivers them later in the same flush (after this event, never nested in its dispatch). Not in a
	# game (the host takes the controller there) and not where the button is already in the action (no
	# double press under a Godot that adds them; upstream issue godotengine/godot#75225, open since 4.0).
	# (Keen Maker opened from here gets this too; its scene run on its own does the same itself.)
	var jb: InputEventJoypadButton = event as InputEventJoypadButton
	if not _in_game() and jb != null:
		var action: String = ""
		if (jb.button_index == JOY_BUTTON_A or jb.button_index == JOY_BUTTON_START) and not jb.is_action("ui_accept"):
			action = "ui_accept"
		elif jb.button_index == JOY_BUTTON_B and not jb.is_action("ui_cancel"):
			action = "ui_cancel"
		if action != "":
			var ac: InputEventAction = InputEventAction.new()
			ac.action = action
			ac.pressed = jb.pressed
			ac.device = jb.device
			Input.parse_input_event(ac)
			get_viewport().set_input_as_handled()
			return
	if waiting_for_other and event.is_action_pressed("ui_accept"):
		start_anyway()
		get_viewport().set_input_as_handled()
	# F11: fullscreen on or off, everywhere (a game's host takes it in a game)
	var k: InputEventKey = event as InputEventKey
	if not _in_game() and k != null and k.pressed and not k.echo and k.keycode == KEY_F11:
		toggle_fullscreen()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if host == null and maker == null and event.is_action_pressed("ui_cancel"):
		if not close_page() and not OS.has_feature("android"):
			confirm_quit()    # Escape on the launcher itself: the way out, asked first
		get_viewport().set_input_as_handled()


## F11 on the launcher: the window fullscreen or not, kept as the shell's setting.
func toggle_fullscreen() -> void:
	var full: bool = get_window().mode != Window.MODE_FULLSCREEN
	get_window().mode = Window.MODE_FULLSCREEN if full else Window.MODE_WINDOWED
	if settings != null and settings.set_value("fullscreen", full):
		settings.save()


## Quit, asked first (the Quit button, Escape on the launcher): a framed box in Megarocket's own look,
## as the launcher's pages are (the user, 2026-10-10: the system's pop-up had no frame and its text ran
## to its edges), over the launcher dimmed. Stay is chosen first; Escape stays too.
func confirm_quit() -> void:
	if quit_box != null:
		return
	var s: int = maxi(pixel, 1)
	quit_box = ColorRect.new()
	quit_box.name = "QuitBox"
	(quit_box as ColorRect).color = Color(0, 0, 0, 0.6)
	quit_box.mouse_filter = Control.MOUSE_FILTER_STOP
	quit_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	quit_box.add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	center.add_child(panel)
	var m: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 10 * s)
	panel.add_child(m)
	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10 * s)
	m.add_child(col)
	var q: Label = Label.new()
	q.name = "Question"
	q.text = "Quit Megarocket?"
	q.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(q)
	var row: HBoxContainer = HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8 * s)
	col.add_child(row)
	var quit: Button = Button.new()
	quit.name = "Quit"
	quit.text = "Quit"
	quit.pressed.connect(func() -> void: get_tree().quit())
	row.add_child(quit)
	var stay: Button = Button.new()
	stay.name = "Stay"
	stay.text = "Stay"
	stay.pressed.connect(close_quit)
	row.add_child(stay)
	# the two buttons the same width, and focus kept between them
	var w: float = maxf(quit.get_combined_minimum_size().x, stay.get_combined_minimum_size().x) + 8.0 * s
	for b: Button in [quit, stay]:
		b.custom_minimum_size.x = w
	add_child(quit_box)
	# the keys and the pad move between Quit and Stay only (the user, 2026-10-10: Left left the box for the
	# tiles behind it, the mouse was needed): each the other's neighbour every way, and nothing behind the
	# box takes the focus while it is up
	for b: Button in [quit, stay]:
		var other: NodePath = (stay if b == quit else quit).get_path()
		b.focus_neighbor_top = b.get_path()
		b.focus_neighbor_bottom = b.get_path()
		b.focus_next = other
		b.focus_previous = other
	quit.focus_neighbor_left = quit.get_path()
	quit.focus_neighbor_right = stay.get_path()
	stay.focus_neighbor_left = quit.get_path()
	stay.focus_neighbor_right = stay.get_path()
	_page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	stay.grab_focus()


func close_quit() -> void:
	if quit_box == null:
		return
	quit_box.queue_free()
	quit_box = null
	_page.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if quit_button != null and quit_button.visible:
		quit_button.grab_focus()


## AND-04: Android's Back is Escape. In a game it goes to the game as the
## Escape key (which leaves through the game's own menus); on a launcher page
## it closes the page; on the launcher itself the app steps aside (to the
## background, as Android apps do), never quitting outside a quit path.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		back()


func back() -> String:
	var did: String = ""
	if host != null:
		host.send_key(0x01, true)
		get_tree().create_timer(0.1).timeout.connect(func() -> void:
			if host != null:
				host.send_key(0x01, false))
		did = "Escape to the game"
	elif maker != null:
		maker.back()
		did = "Keen Maker: back"
	elif close_page():
		did = "page closed"
	else:
		did = "to the background"
		if OS.has_feature("android") and Engine.has_singleton("AndroidRuntime"):
			Engine.get_singleton("AndroidRuntime").getActivity().moveTaskToBack(true)
	ShellMessages.note("Back: " + did)
	return did


## Closes whichever launcher page is open (the folder chooser, the quit box, how-to, the closet, the packs,
## import, export).
## False if none.
func close_page() -> bool:
	if folder_chooser != null:
		close_chooser()
		return true
	if quit_box != null:
		close_quit()
		return true
	if howto != null:
		close_howto()
		return true
	if closet_page != null:
		close_closet()
		return true
	if packs_page != null:
		close_packs()
		return true
	if studio_page != null:
		close_studio()
		return true
	if import_page != null and _import_thread == null:
		close_import()
		return true
	if export_page != null and _export_thread == null:
		close_export()
		return true
	return false


# ---- title art (J-12): made off the main thread, shown as each is ready

func _queue_art() -> void:
	_art_mutex.lock()
	_art_queue = []
	for g: Array in GAMES:
		if states.get(g[0], "") == "found" and not art_shown.has(g[0]):
			_art_queue.append(found_results[g[0]])
	_art_mutex.unlock()
	if _art_thread == null and not _art_queue.is_empty():
		_art_thread = Thread.new()
		_art_thread.start(_art_worker)


func _art_worker() -> void:
	while true:
		_art_mutex.lock()
		var next: Variant = _art_queue.pop_front() if not _art_queue.is_empty() else null
		_art_mutex.unlock()
		if next == null:
			break
		var img: Image = TitleArt.make(next)
		_show_art.call_deferred(String(next.id), img, TitleArt.cache_path(next))
	_art_done.call_deferred()


func _art_done() -> void:
	if _art_thread != null:
		_art_thread.wait_to_finish()
		_art_thread = null
	_art_mutex.lock()
	var more: bool = not _art_queue.is_empty()
	_art_mutex.unlock()
	if more:
		_art_thread = Thread.new()
		_art_thread.start(_art_worker)


func _show_art(id: String, img: Image, source: String) -> void:
	if source != _art_sources.get(id):
		return    # a later scan replaced this folder while its art was being built
	if img == null:
		_art_failed[id] = true
		_style_tile(id)
		return
	_art_failed.erase(id)
	tiles[id].get_child(0).get_node("EmptyArt").visible = false
	var art: TextureRect = tiles[id].get_child(0).get_node("Art")
	art.texture = ImageTexture.create_from_image(img)
	art.visible = true
	art_shown[id] = true


func _exit_tree() -> void:
	# the lock goes with this copy
	if FileAccess.file_exists(lock_path) and FileAccess.get_file_as_string(lock_path).strip_edges().to_int() == OS.get_process_id():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(lock_path))
	_art_mutex.lock()
	_art_queue = []
	_art_mutex.unlock()
	if _art_thread != null:
		_art_thread.wait_to_finish()
		_art_thread = null
	if _import_thread != null:
		_import_thread.wait_to_finish()
		_import_thread = null
	if _export_thread != null:
		_export_thread.wait_to_finish()
		_export_thread = null


## Whether a game is being played (the launcher's or one Keen Maker started): the host has the controller.
func _in_game() -> bool:
	return host != null or (maker != null and maker.host != null)


## V15-03: Keen Maker in this window, with the games found here; the launcher comes back when it closes,
## the Keen Maker button focused.
func open_maker() -> void:
	if maker != null or host != null:
		return
	maker = MakerScreen.new()
	maker.name = "Maker"
	for id: String in found_results:
		if states.get(id, "") == "found" and MakerModel.ENGINES.has(id):
			maker.found[id] = found_results[id]
	maker.closed.connect(close_maker)
	_page.visible = false
	starfield.visible = false
	add_child(maker)
	ShellMessages.note("Keen Maker opened (%d games)" % maker.found.size())


func close_maker() -> void:
	if maker == null:
		return
	maker.queue_free()
	maker = null
	_page.visible = true
	starfield.visible = true
	maker_button.grab_focus()


func _tile_input(event: InputEvent, id: String) -> void:
	var go: bool = false
	# Touch also produces mouse events. Use one path for activation, leaving
	# the entire press and drag to ScrollContainer until release.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed_tile = id
			_press_pos = event.global_position
			return
		go = not event.canceled and _pressed_tile == id and _press_pos.distance_to(event.global_position) <= 10.0 \
			and (tiles[id] as Control).get_global_rect().has_point(event.global_position)
		_pressed_tile = ""
	elif event is InputEventMouseMotion and _pressed_tile != "" and _press_pos.distance_to(event.global_position) > 10.0:
		_pressed_tile = ""
	elif event.is_action_pressed("ui_accept"):
		go = true
	if go:
		accept_event()
		if states.get(id) != "found":
			_pick_folder()
		else:
			launch(id)


## Plays a found game; the launcher returns when it ends. False (and the
## tile's status says why) when it can't start.
func launch(id: String) -> bool:
	if host != null or states.get(id, "") != "found":
		return false
	host = GameHost.new()
	host.settings_path = settings_path
	for g: String in ["keen4", "keen5"]:
		if states.get(g, "") == "found":
			host.galaxy_folders[g] = str(found_results[g].folder)    # AUDIO-06: their effects under Keen 1-3
	add_child(host)
	if not host.start(found_results[id]):
		_status_label(tiles[id]).text = host.error
		_launch_errors[id] = host.error
		_select(id)
		host.queue_free()
		host = null
		return false
	_page.visible = false
	starfield.visible = false
	host.finished.connect(_on_game_finished.bind(id))
	ShellMessages.note("Started %s (%s)" % [_title_of(id), found_results[id].get("version", "")])
	return true


func _on_game_finished(message: String, id: String) -> void:
	host.queue_free()
	host = null
	_page.visible = true
	starfield.visible = true
	if message != "":
		_launch_errors[id] = ShellMessages.game_stopped(_title_of(id), message)
		_status_label(tiles[id]).text = _launch_errors[id]
	else:
		_launch_errors.erase(id)
		_status_label(tiles[id]).text = "Ready  " + String(found_results[id].version).get_slice(" ", 0)
	(tiles[id] as Control).grab_focus()


static func _title_of(id: String) -> String:
	for g: Array in GAMES:
		if g[0] == id:
			return g[1]
	return id


func _status_label(tile: PanelContainer) -> Label:
	return tile.get_child(0).get_node("Status")
