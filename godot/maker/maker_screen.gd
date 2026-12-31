# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
class_name MakerScreen
extends Control
## Keen Maker (MAKER-03, V15-02, V15-03, V15-04), opened from the launcher's Keen Maker button in the same
## window (the launcher swaps to it as it does to a game, and back), or on its own from maker_main.tscn.
## Its own look is Megarocket's (MegaTheme: original art in the EGA's colours, no game file); a level's
## tiles come from the player's game. Pages:
##   games    - the seven games; the ones found can be picked, the others say how to add them (J-24 (a):
##              one maker for every game the player owns)
##   library  - the player's levels for that game (name, date): open, play, rename, duplicate, delete
##              (asked first); New level; Remix (any of the game's levels as a copy)
##   remix    - the game's levels to remix
##   editor   - the level: tools (paint, pick, erase, fill a rectangle, Keen's start), the parts palette
##              by use, undo and redo, zoom out to the whole level, play from the cursor or from Keen's
##              start and back with everything where it was, Keen's last run as a fading trail; saves into
##              the player's folder (MakerLibrary), never a game's
## Keyboard, controller and mouse all work everywhere (A16). The controller in the editor: the d-pad or
## left stick moves the cursor, A uses the tool (held: paints on), B erases, X the next tool, Y plays from
## the cursor, LB/RB the part before/after, LT/RT the category before/after, Start the menu. The keys:
## arrows, Enter or Space, Delete, Tab, [ and ], Page Up/Down, C (parts), +/- zoom, P (play here),
## F5 (play from the start), Z (whole level), Ctrl+Z/Y/S, Escape (cancel a pending endpoint, then menu).

signal closed

const Icons = preload("res://maker/maker_icons.gd")
const GAMES: Array = [["keen1", "Keen 1"], ["keen2", "Keen 2"], ["keen3", "Keen 3"], ["keen4", "Keen 4"],
	["keen5", "Keen 5"], ["keen6", "Keen 6"], ["kdreams", "Keen Dreams"]]
## MAKER-09: the kinds' names as the palette shows them (a toy box's words, not the engine's)
const KIND_NAMES: Dictionary = {"Slopes": "Ramps", "Doors, keys and gems": "Doors, keys & gems", "Exit": "Exits",
	"Scenery": "Decorations", "Background": "Backgrounds", "All tiles": "All tiles (advanced)",
	"All background tiles": "All background tiles (advanced)"}
## One row of shortcuts for the device being used. The menu has the full controls.
const EDITOR_KEYS: Dictionary = {
	"keys": "Arrows move  Enter use  C parts  [ ] pick  Tab tool  F5 play  Esc menu",
	"pad": "A use  B erase  X tool  L3 parts  R3 undo  LB/RB pick  Y here  Start menu",
	"mouse": "Left build   Right copy   Wheel zoom   Middle drag to look around   C parts",
	"touch": "Tap Parts to choose what to build. Tap Look and drag to see more.",
}
const TOOL_NAMES: Dictionary = {"paint": "Paint", "brush": "Ground brush", "pick": "Copy", "erase": "Erase", "rect": "Box", "link": "Link", "start": "Start", "pan": "Look"}
const TOOL_HELP: Dictionary = {
	"paint": "Build with the part you chose.",
	"pick": "Copy something in your level, then paint more of it.",
	"erase": "Erase takes a whole object at once. Drag to clear a path.",
	"rect": "Fill a box. Drag from one corner to the other.",
	"link": "Pick a switch, gem holder or door. Then pick what it opens.",
	"start": "Move Keen to the spot where he starts.",
	"pan": "Drag to look around. Pick a part to build again.",
}
const SHORT_KINDS: Dictionary = {"Doors, keys and gems": "Doors/keys", "Moving platforms": "Movers", "All tiles": "All tiles", "All background tiles": "All backs"}
## The cursor's repeat while a direction is held: first step, then every
const REPEAT_FIRST: float = 0.28
const REPEAT_EVERY: float = 0.06
## Keen's last run: at most this many positions kept
const TRAIL_MAX: int = 6000

## GameFinder results by game id (the launcher gives its own; on its own the screen scans)
var found: Dictionary = {}
## Extra folders to look in when scanning (--game_data=<folder> on the command line)
var roots: PackedStringArray = PackedStringArray()
## Run on its own (maker_main.tscn): the controller's A and B made ui_accept and ui_cancel here, as the
## launcher's _input does for its own scenes (Godot 4.7's ui_accept and ui_cancel hold no pad buttons)
var standalone: bool = false

var model: MakerModel = MakerModel.new()
var tiles: MakerTiles = MakerTiles.new()
var library: MakerLibrary = MakerLibrary.new()
var view: MakerView = null
## MAKER-07: building's sounds (the game's own effects)
var sounds: MakerSounds = null
var _scale: int = 0               # the pixel scale the theme was built at (_apply_scale)
var _side: VBoxContainer = null   # the palette's column, as wide as its cells at this scale
var palette: MakerPalette = null
var host: GameHost = null
## "games", "library", "remix", "editor"
var page: String = ""
var game: String = ""
## The dialog over the page (a question, the rename box, the editor's menu), or null
var dialog: Control = null
var status: Label = null
var hints: Label = null

var _body: VBoxContainer = null
var _page_box: Control = null
var _part_label: Label = null
var _cat_label: Button = null
var _title_label: Label = null
var _level_label: Label = null
var _save_label: Label = null
var _whole_b: Button = null
var _icons: Dictionary = {}
var _symbols: Array[Button] = []
var _device: String = "touch" if OS.has_feature("android") else "keys"
var _read_revision: int = -1
var _object_count: int = 0
var _start: Vector2i = Vector2i.ZERO
var _cleared: bool = false
var _opening: Thread = null
var _pending: MakerModel = null
var _opening_game: String = ""
var _tool_buttons: Dictionary = {}
var _undo_b: Button = null
var _redo_b: Button = null
var _return_focus: String = ""
var _dialog_return: Control = null
var _held: Vector2i = Vector2i.ZERO
var _held_for: float = 0.0
var _a_down: bool = false
var _b_down: bool = false
var _trig: Dictionary = {}
var _played_from: String = ""
var _from_start: bool = false
var _played: Object = null
var _rename_edit: LineEdit = null
## A refusal's reason, shown first on the status line for a few seconds
var _notice: String = ""
var _notice_until: int = 0


func _ready() -> void:
	sounds = MakerSounds.new()
	sounds.name = "Sounds"
	add_child(sounds)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	standalone = get_parent() == get_tree().root
	_apply_scale()
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var bg: ColorRect = ColorRect.new()
	bg.color = MegaTheme.SPACE
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	add_child(margin)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", 6)
	margin.add_child(_body)
	var title: Label = Label.new()
	_title_label = title
	title.name = "Title"
	title.text = "KEEN MAKER"
	title.add_theme_color_override("font_color", MegaTheme.ega(14))
	title.add_theme_color_override("font_shadow_color", MegaTheme.ega(4))
	title.add_theme_constant_override("shadow_offset_x", 2)
	title.add_theme_constant_override("shadow_offset_y", 2)
	_body.add_child(title)
	_page_box = VBoxContainer.new()
	_page_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(_page_box)
	status = Label.new()
	status.name = "Status"
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", MegaTheme.ega(11))
	_body.add_child(status)
	hints = Label.new()
	hints.name = "Hints"
	hints.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hints.add_theme_color_override("font_color", MegaTheme.ega(7))
	_body.add_child(hints)
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--game_data="):
			roots.append(a.substr(12))
	if found.is_empty():
		_scan()
	show_games()


## The games found (when not given by the launcher): Steam, GOG, the player's folders and imports.
func _scan() -> void:
	var s: Settings = Settings.new(Settings.default_path())
	var r: PackedStringArray = PackedStringArray(roots)
	r.append_array(PackedStringArray(s.get_value("game_folders")))
	var imported: String = OS.get_user_data_dir().path_join("games")    # the launcher's imports (AND-02)
	if DirAccess.dir_exists_absolute(imported):
		r.append(imported)
	for res: Dictionary in GameFinder.new().scan_all(r):
		if res.status == GameFinder.STATUS_OK and MakerModel.ENGINES.has(res.id) and not found.has(res.id):
			found[res.id] = res


# ------------------------------------------------------------------ pages

func _clear_page() -> void:
	close_dialog()
	_symbols.clear()
	status.tooltip_text = ""
	_title_label.show()
	_side = null
	_recent_box = null
	_notice_until = 0
	_reset_input()
	for c: Node in _page_box.get_children():
		_page_box.remove_child(c)
		c.queue_free()
	view = null
	palette = null
	_tool_buttons = {}


func _reset_input() -> void:
	_a_down = false
	_b_down = false
	_held = Vector2i.ZERO
	_trig.clear()
	if view != null:
		view.stop_drag()


func _button(parent: Control, text: String, on: Callable, node_name: String = "") -> Button:
	var b: Button = Button.new()
	b.text = text
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if node_name != "":
		b.name = node_name
	b.pressed.connect(on)
	parent.add_child(b)
	return b


func _symbol(b: Button, key: String, rim: int = -1) -> Button:
	_symbols.append(b)
	b.set_meta("symbol", key)
	b.set_meta("rim", rim)
	_style_symbol(b)
	return b


func _style_symbol(b: Button) -> void:
	b.icon = _icons[b.get_meta("symbol")]
	b.add_theme_constant_override("h_separation", 2 * _scale)
	var rim: int = b.get_meta("rim")
	if rim >= 0:
		var tint: Color = MegaTheme.ega(rim)
		b.add_theme_stylebox_override("normal", MegaTheme.bevel(tint, _scale, tint.darkened(0.77)))
		b.add_theme_stylebox_override("hover", MegaTheme.bevel(tint, _scale, tint.darkened(0.6)))


func _heading(text: String) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", MegaTheme.ega(10))
	_page_box.add_child(l)
	return l


func _scroll_list() -> VBoxContainer:
	var sc: ScrollContainer = ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	_page_box.add_child(sc)
	var list: VBoxContainer = VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(list)
	return list


## Page 1: the seven games, the ones found first to pick.
func show_games() -> void:
	_clear_page()
	page = "games"
	_heading("Which game would you like to build for?")
	var list: VBoxContainer = _scroll_list()
	var first: Button = null
	for g: Array in GAMES:
		var id: String = g[0]
		var have: bool = found.has(id)
		var b: Button = _button(list, "%s   %s" % [g[1], str(found[id].get("version", "")) if have else "- not found"],
			_on_game_button.bind(id), id)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if not have:
			b.add_theme_color_override("font_color", MegaTheme.ega(8))
		if have and first == null:
			first = b
	var back: Button = _button(list, "Back to Megarocket" if not standalone else "Quit", leave, "Leave")
	back.alignment = HORIZONTAL_ALIGNMENT_LEFT
	status.text = "Pick a game to build with its own parts, enemies and sounds." if not found.is_empty() \
		else "Add your games on Megarocket's main screen, then come back."
	hints.text = "Move: arrows / d-pad   Pick: Enter / A   Back: Esc / B"
	_focus(_page_box.find_child(_return_focus, true, false) as Control if _return_focus != "" else (first if first != null else back))
	_return_focus = ""


func _on_game_button(id: String) -> void:
	if _opening != null:
		return
	if not found.has(id):
		var how: String = KnownFiles.REMEDY.get(id, "")
		ask("%s was not found.\n\nTo add it: on Megarocket's main screen press Add a folder (Import games on Android) and choose the folder that holds it; How to add games explains where to get it.\n\n%s" % [_title(id), how],
			[["OK", func() -> void: pass]], id)
		return
	if game == id and model.parts != null:
		show_library()
		return
	# Learning parts can take several seconds. Build a private model off the
	# scene tree. Only the main thread touches the page, sounds and textures.
	var r: Dictionary = found[id]
	_pending = MakerModel.new()
	_opening = Thread.new()
	if _opening.start(_pending.open.bind(id, str(r.folder), str(r.get("version", "")))) != OK:
		_opening = null
		_pending = null
		open_game(id)
		return
	_opening_game = id
	_clear_page()
	page = "opening"
	_heading("Building the %s parts box" % _title(id))
	hints.text = "Reading your game's tiles, creatures and levels."


func _load_progress() -> void:
	if _opening.is_alive():
		status.text = "Finding ground, platforms and other parts" + ".".repeat(1 + (Time.get_ticks_msec() / 250) % 3)
		return
	var opened: bool = bool(_opening.wait_to_finish())
	_opening = null
	if opened:
		model = _pending
		_read_revision = -1
		_loaded(_opening_game)
	else:
		_return_focus = _opening_game
		show_games()
		status.text = "Could not open %s: %s" % [_title(_opening_game), _pending.error]
	_pending = null


func _exit_tree() -> void:
	if _opening != null:
		_opening.wait_to_finish()
		_opening = null


## Opens a game for making levels (its levels, tiles and parts); then its library.
func open_game(id: String) -> bool:
	var r: Dictionary = found.get(id, {})
	if r.is_empty():
		return false
	status.text = "Opening %s..." % _title(id)
	if not model.open(id, str(r.folder), str(r.get("version", ""))):
		status.text = "Could not open %s: %s" % [_title(id), model.error]
		return false
	_loaded(id)
	return true


func _loaded(id: String) -> void:
	tiles.use(model.parts)
	game = id
	show_library()


static func _title(id: String) -> String:
	for g: Array in GAMES:
		if g[0] == id:
			return g[1]
	return id


## Page 2: the player's levels for the game.
func show_library(focus_path: String = "") -> void:
	_clear_page()
	page = "library"
	_heading("%s: your levels" % _title(game))
	var row: HFlowContainer = HFlowContainer.new()
	_page_box.add_child(row)
	var new_b: Button = _symbol(_button(row, "New level", new_level, "NewLevel"), "paint", 10)
	_button(row, "Remix a level", show_remix, "Remix")
	_button(row, "Import levels", bring_in, "BringIn")
	_button(row, "Change game", func() -> void:
		_return_focus = game
		show_games(), "OtherGame")
	var list: VBoxContainer = _scroll_list()
	list.name = "Levels"
	var focus: Control = new_b
	var saved: Array = MakerLibrary.list(game)
	for e: Dictionary in saved:
		var when: String = Time.get_datetime_string_from_unix_time(int(e.modified) + _tz(), true).substr(0, 16)
		var b: Button = _button(list, "%s    %s    %s    %s" % [e.name, "Cleared!" if e.cleared else "In progress", "Remix of %s" % str(e.origin).substr(6) if str(e.origin).begins_with("remix") else "Original", when],
			_on_level_button.bind(str(e.path)), "Level_%s" % str(e.path).get_file().get_basename())
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		if e.cleared:
			b.add_theme_color_override("font_color", MegaTheme.ega(10))
		b.set_meta("path", e.path)
		if focus_path != "" and e.path == focus_path:
			focus = b
	if saved.is_empty():
		var none: Label = Label.new()
		none.text = "\nYour first level\n\nChoose New level. Paint a ledge, then press Play to jump on it!\n\nWant a head start? Remix a level gives you a copy of a %s map.\nYour original game stays untouched." % _title(game)
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.add_theme_color_override("font_color", MegaTheme.ega(15))
		list.add_child(none)
	status.text = "Keen Maker saves your work when you leave the editor." if saved.is_empty() else "%d level%s   Finish a level from Keen's start to share it." % [saved.size(), "" if saved.size() == 1 else "s"]
	status.tooltip_text = MakerLibrary.dir_for(game)
	hints.text = "Move: arrows / d-pad   Choose: Enter / A   Back: Esc / B"
	_focus(focus)


static func _tz() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60


func _on_level_button(path: String) -> void:
	var name: String = ""
	for e: Dictionary in MakerLibrary.list(game):
		if e.path == path:
			name = e.name
	ask(name, [["Edit", func() -> void: edit_saved(path)], ["Play", func() -> void: play_saved(path)],
		["Rename", func() -> void: rename_box(path, name)], ["Duplicate", func() -> void: _duplicate(path)],
		["Share", func() -> void: share(path)],
		["Delete", func() -> void: _confirm_delete(path, name)], ["Cancel", func() -> void: pass]], "")


## Where sharing last wrote, and bringing in last read (the chooser starts there)
var share_dir: String = MakerLibrary.shared_dir()
var inbox_dir: String = MakerLibrary.inbox_dir()
## The launcher's folder chooser while it is up (SHELL-16's, only called)
var chooser: FolderChooser = null


## The launcher's folder chooser over the maker: `then` gets the folder chosen.
func open_chooser(title: String, accept: String, note: String, start: String, then: Callable) -> void:
	close_chooser()
	DirAccess.make_dir_recursive_absolute(start)
	var fc: FolderChooser = FolderChooser.new()
	fc.name = "Chooser"
	fc.title_text = title
	fc.accept_text = accept
	fc.note_text = note
	fc.look_for_games = false
	fc.start_dir = start
	fc.canceled.connect(close_chooser)
	fc.chosen.connect(func(dir: String) -> void:
		close_chooser()
		then.call(dir))
	_dialog_return = get_viewport().gui_get_focus_owner()
	_page_box.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	chooser = fc
	add_child(fc)


func close_chooser() -> void:
	if chooser == null:
		return
	chooser.queue_free()
	chooser = null
	_page_box.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if _dialog_return != null and is_instance_valid(_dialog_return) and _dialog_return.is_inside_tree():
		_dialog_return.grab_focus()
	_dialog_return = null


## V15-04: a cleared level written as a file to share (MakerModel.share_text: a remix as its changes
## only) into the shared folder, which the status line names.
func share(path: String) -> String:
	if not model.load_doc(path):
		status.text = "Can't share it: " + model.error
		return ""
	var text: String = model.share_text()
	if text == "":
		show_library(path)
		status.text = "Not shared: " + model.error
		return ""
	var file: String = "%s_%s.keenlevel" % [game, model.doc_name.validate_filename().replace(" ", "_")]
	# where it goes: the launcher's folder chooser
	open_chooser("Where should the shared level go?", "Save it here", "It is saved as " + file, share_dir, func(dir: String) -> void:
		share_dir = dir
		var to: String = dir.path_join(file)
		if not PlayerFile.write(to, text.to_utf8_buffer()):
			status.text = "Not shared: can't write " + to
			return
		status.text = "Shared as %s. Your friend can choose its folder with Import levels." % to)
	return file


## V15-04: the shared level files for this game in the inbox brought into the library (each opened against
## the player's own copy of the game, saved as a new level; the file then marked brought in).
func bring_in() -> void:
	open_chooser("Choose the folder with the shared levels", "Bring them in", "Every %s level file (.keenlevel) in the folder comes in." % _title(game),
		inbox_dir, func(dir: String) -> void:
			inbox_dir = dir
			bring_in_from(dir))


## Every shared level file for this game in `dir` brought into the library (a level already there, the
## same name and cells, is not brought in twice); the number brought in.
func bring_in_from(dir: String) -> int:
	var have: Dictionary = {}
	var check: MakerModel = MakerModel.new()
	check.open(game, model.folder, model.version, false)
	for e: Dictionary in MakerLibrary.list(game):
		if check.load_doc(str(e.path)):
			have[check.doc_name + check.fingerprint()] = true
	var n: int = 0
	var duplicates: int = 0
	var refused: PackedStringArray = PackedStringArray()
	for f: String in DirAccess.get_files_at(dir):
		if f.get_extension().to_lower() != "keenlevel":
			continue
		var text: String = FileAccess.get_file_as_string(dir.path_join(f))
		var json: JSON = JSON.new()
		var doc: Variant = json.data if json.parse(text) == OK else null
		if not (doc is Dictionary):
			refused.append("%s is damaged." % f)
			continue
		if str((doc as Dictionary).get("game", "")) != game:
			continue
		if not model.open_shared(text):
			refused.append("%s: %s" % [f, model.error])
			continue
		var key: String = model.doc_name + model.fingerprint()
		if have.has(key):
			duplicates += 1
		elif model.save_doc():
			have[key] = true
			n += 1
		else:
			refused.append("%s: %s" % [f, model.error])
	show_library()
	status.text = "Imported %d. Already in your levels %d." % [n, duplicates]
	if not refused.is_empty():
		status.text += " Skipped %d. %s" % [refused.size(), refused[0]]
	elif n + duplicates == 0:
		status.text = "No shared %s levels in %s." % [_title(game), dir]
	return n


func _duplicate(path: String) -> void:
	var to: String = library.duplicate_level(path)
	show_library(to)
	status.text = "Duplicated." if to != "" else "Not duplicated: " + library.error


func _confirm_delete(path: String, name: String) -> void:
	ask("Delete \"%s\"? It can't be brought back." % name, [["Keep it", func() -> void: show_library(path)],
		["Delete", func() -> void:
			var ok: bool = library.delete(path)
			show_library()
			status.text = ("Deleted \"%s\"." % name) if ok else "Not deleted: " + library.error]], "")


## Page: the game's own levels, any opened as a copy to remix.
func show_remix() -> void:
	_clear_page()
	page = "remix"
	_heading("Remix one of %s's levels (the game's own stays as it is)" % _title(game))
	var list: VBoxContainer = _scroll_list()
	var first: Button = null
	for l: Array in model.level_list():
		var b: Button = _button(list, "%d  %s" % [l[0], l[1]] if model.engine != KeenLevel.VORTICONS else str(l[1]),
			remix.bind(int(l[0])), "Remix_%d" % int(l[0]))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		if first == null:
			first = b
	_button(list, "Back", show_library, "Back").alignment = HORIZONTAL_ALIGNMENT_LEFT
	status.text = ""
	hints.text = "Move: arrows / d-pad   Remix: Enter / A   Back: Esc / B"
	_focus(first)


func new_level() -> void:
	var names: Dictionary = {}
	for entry: Dictionary in MakerLibrary.list(game):
		names[entry.name] = true
	var n: int = 1
	while names.has("My level %d" % n):
		n += 1
	if not model.new_level("My level %d" % n):
		status.text = "Can't make a level: " + model.error
		return
	show_editor()


func remix(n: int) -> void:
	if not model.remix(n):
		status.text = "Can't remix: " + model.error
		return
	show_editor()


func edit_saved(path: String) -> void:
	if not model.load_doc(path):
		status.text = "Can't open it: " + model.error
		return
	show_editor()


## Page: the editor.
func show_editor() -> void:
	_clear_page()
	page = "editor"
	_title_label.hide()
	# The name, save state and play buttons stay in one place as tools and parts change.
	var top: HBoxContainer = HBoxContainer.new()
	top.name = "LevelBar"
	_page_box.add_child(top)
	_level_label = Label.new()
	_level_label.clip_text = true
	_level_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_level_label.add_theme_color_override("font_color", MegaTheme.ega(14))
	top.add_child(_level_label)
	_save_label = Label.new()
	top.add_child(_save_label)
	_undo_b = _symbol(_button(top, "Undo", _history.bind(false), "Undo"), "undo")
	_redo_b = _symbol(_button(top, "Redo", _history.bind(true), "Redo"), "redo")
	_undo_b.tooltip_text = "Take back your last change (Ctrl+Z / R3)."
	_redo_b.tooltip_text = "Put it back (Ctrl+Y)."
	var play: Button = _symbol(_button(top, "Play", play_start, "Play"), "play", 10)
	play.tooltip_text = "Play from Keen's start (F5). Finish this way to share."
	_button(top, "Try here", play_here, "PlayHere").tooltip_text = "Try a jump from the cursor (P / Y)."
	_button(top, "Save", save, "Save").tooltip_text = "Save this level (Ctrl+S)."
	_button(top, "Menu", open_menu, "Menu").tooltip_text = "Menu and controls (Esc / Start)."
	for b: Node in top.get_children():
		(b as Control).focus_mode = Control.FOCUS_NONE
	var bar: HFlowContainer = HFlowContainer.new()
	bar.name = "Tools"
	_page_box.add_child(bar)
	for t: String in tools():
		var b: Button = _symbol(_button(bar, TOOL_NAMES[t], set_tool.bind(t), "Tool_" + t), t)
		b.tooltip_text = TOOL_HELP[t]
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.focus_mode = Control.FOCUS_NONE
		_tool_buttons[t] = b
	bar.add_child(VSeparator.new())
	_button(bar, "-", _zoom.bind(-1), "ZoomOut").tooltip_text = "Zoom out"
	_whole_b = _button(bar, "Map", toggle_whole, "Whole")
	_whole_b.tooltip_text = "Toggle the whole level (Z / Back)"
	_button(bar, "+", _zoom.bind(1), "ZoomIn").tooltip_text = "Zoom in"
	bar.add_theme_constant_override("h_separation", 0)
	for b: Node in bar.get_children():
		(b as Control).focus_mode = Control.FOCUS_NONE    # the cursor has the keys; the menu reaches them all
	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page_box.add_child(split)
	view = MakerView.new()
	view.name = "Level"
	view.model = model
	view.zoom = float(clampi(_scale, 2, 6))    # a level's tiles as big as the page's pixels
	view.tiles = tiles
	view.parts = model.parts
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.picked.connect(_on_picked)
	view.hovered.connect(func(_c: Vector2i) -> void: _refresh())
	view.changed.connect(func() -> void:
		_follow_up()
		_refresh())
	view.built.connect(func(kind: String) -> void:
		sounds.play(kind)
		if view.lesson.x >= 0:
			_update_ledge(kind)
		# MAKER-10: a part built with goes to the front of the recent ones (browsing the palette does not)
		if kind in ["place", "paint", "box"] and view.tool in ["paint", "rect"]:
			_note_recent(view.plane, view.value))
	view.refused.connect(func(why: String) -> void:
		_notice = "Can't: " + why
		_notice_until = Time.get_ticks_msec() + 4000
		_refresh())
	split.add_child(view)
	var side: VBoxContainer = VBoxContainer.new()
	side.custom_minimum_size = Vector2(_side_width(), 0)
	_side = side
	side.name = "Side"
	split.add_child(side)
	var cats: HBoxContainer = HBoxContainer.new()
	side.add_child(cats)
	var prev: Button = _button(cats, "<", func() -> void: _category(-1), "CatPrev")
	_cat_label = _symbol(_button(cats, "Parts", show_kinds, "Kinds"), "parts", 11)
	_cat_label.clip_text = true
	_cat_label.focus_mode = Control.FOCUS_NONE
	_cat_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var next: Button = _button(cats, ">", func() -> void: _category(1), "CatNext")
	prev.focus_mode = Control.FOCUS_NONE
	next.focus_mode = Control.FOCUS_NONE
	_part_label = Label.new()
	_part_label.clip_text = true
	_part_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_part_label.add_theme_color_override("font_color", MegaTheme.ega(14))
	side.add_child(_part_label)
	var sc: ScrollContainer = ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side.add_child(sc)
	palette = MakerPalette.new()
	palette.name = "Parts"
	palette.zoom = clampi(_scale, 2, 6)    # its tiles as big as the level's
	palette.chosen.connect(_on_part)
	sc.add_child(palette)
	palette.objects = model.kit
	palette.slope_rise = func(i: int) -> float: return float(model.slopes.families[i].rise) if model.slopes != null and i < model.slopes.families.size() else 0.0
	palette.setup(tiles, model.parts)
	sounds.use(model.parts, float(Settings.new(Settings.default_path()).get_value("effects_volume")) / 100.0)
	# MAKER-10: the parts used last, a press away
	_recent_box = HBoxContainer.new()
	_recent_box.name = "Recent"
	_recent_box.add_theme_constant_override("separation", 2 * _scale)
	side.add_child(_recent_box)
	_recent = []
	_show_recent()
	set_tool("paint")
	palette.show_category(0)
	_focus(view)
	_centre.call_deferred()
	# MAKER-11: the first time, a short tour
	if not bool(Settings.new(Settings.default_path()).get_value("maker_tour_done")):
		_tour.call_deferred(0, true)


func _centre() -> void:
	if view != null:
		view.centre_on_start()
		if model.path == "" and model.origin == "new" and not model.can_undo() and view.terrain():
			# Start with the same ground as the floor, when it has a brush.
			var floor_y: int = model.level.height - MakerModel.NEW_GROUND
			var floor_key: int = model.parts.brush_key(model.level, view.cursor.x, floor_y)
			var style: int = int(model.terrain.style_of.get(floor_key, -1))
			if style >= 0:
				for i: int in range(model.kit.objects.size()):
					if model.kit.objects[i].get("terrain", -1) == style and palette.select_value(MakerObjects.PLANE, i):
						view.value = i
						break
			view.lesson = view.cursor + Vector2i(3, -2)
			view.set_cursor(view.lesson)
		_refresh()


## Only celebrate a real ledge. A tap, a short drag and a four-cell stroke
## all count. Starting somewhere else quietly dismisses the suggestion.
func _update_ledge(kind: String) -> void:
	if kind == "undo":
		return
	if kind in ["place", "paint", "box"] and view.show_lesson():
		var filled: int = 0
		for i: int in range(MakerView.LEDGE_WIDTH):
			if view.lesson_filled(i):
				filled += 1
		if filled == MakerView.LEDGE_WIDTH:
			_notice = _try_jump()
			_notice_until = Time.get_ticks_msec() + 5200
		elif filled > 0 and view.cursor.y == view.lesson.y and view.cursor.x >= view.lesson.x and view.cursor.x < view.lesson.x + MakerView.LEDGE_WIDTH:
			return
	view.lesson = Vector2i(-1, -1)


func _try_jump() -> String:
	if _device == "touch":
		return "Ledge built! Tap Play, then use Jump to reach it."
	var hint: String = {"keys": "Press F5 to play.", "pad": "Press Start and choose Play."}.get(_device, "Click Play.")
	var controls: ControlsModel = ControlsModel.new(Settings.new(Settings.default_path()))
	var jump: String = controls.shown("pad" if _device == "pad" else "keys", "jump").replace(", ", " or ")
	if jump != "none":
		hint += " Try the jump with %s!" % jump
	return "Ledge built! " + hint


## MAKER-11: the first-time tour (Mario Maker's way of showing round): [what it frames (a node's name in the
## editor, or "" the level), what it says]. Six steps; Next goes on, Skip ends it; seen once, it waits in the
## menu ("Show me around").
const TOUR: Array = [
	["Level", "The flag marks Keen's start. Choose Look and drag to see more."],
	["Side", "Open Parts and choose Ground. Pick a picture you like."],
	["Side", "Drag a line to paint a ledge. Or hold A or Enter and move right."],
	["Tools", "Copy a part, erase it or move Keen's start. Made a mistake? Press Undo."],
	["Recent", "Your last six parts wait here. Tap one to use it again."],
	["Play", "Press Play to try your jump, then Edit to build some more. Your level saves when you leave."],
]
var tour_step: int = -1


## Starts the tour at its first step.
func start_tour() -> void:
	if page != "editor":
		return
	_tour(0)


func _tour(i: int, welcome: bool = false) -> void:
	if page != "editor" or view == null:
		return
	if i >= TOUR.size():
		_end_tour()
		return
	tour_step = i
	var last: bool = i == TOUR.size() - 1
	if welcome:
		var greeting: String = "Paint the yellow boxes. Then press Play and try the jump!" if view.lesson.x >= 0 else "Change a part, then press Play to try it out!"
		ask(greeting, [["Let's build!", _end_tour], ["Show me around", start_tour]], "")
	else:
		ask("(%d/%d)  %s" % [i + 1, TOUR.size(), TOUR[i][1]], [["Let's build!" if last else "Next", _tour.bind(i + 1)],
			["Skip the tour", _end_tour]], "")
	(dialog as ColorRect).color = Color(0, 0, 0, 0.35)
	dialog.name = "Tour"
	sounds.play("pick")
	# the thing it is about, framed; the words out of its way
	var target: Control = _page_box.find_child(str(TOUR[i][0]), true, false) as Control
	if str(TOUR[i][0]) == "Side":
		target = _side
	if target == null:
		return
	var frame: ReferenceRect = ReferenceRect.new()
	frame.name = "Frame"
	frame.editor_only = false
	frame.border_color = MegaTheme.ega(14)
	frame.border_width = maxf(2.0, float(_scale))
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dialog.add_child(frame)
	dialog.move_child(frame, 0)
	_layout_tour(target, frame)
	var layout: Callable = _layout_tour.bind(target, frame)
	target.resized.connect(layout)
	frame.tree_exiting.connect(func() -> void:
		if is_instance_valid(target):
			target.resized.disconnect(layout))
	_fit_dialog()


func _layout_tour(target: Control, frame: ReferenceRect) -> void:
	var r: Rect2 = target.get_global_rect()
	frame.position = r.position - dialog.get_global_rect().position - Vector2(4, 4)
	frame.size = r.size + Vector2(8, 8)
	var center: Control = dialog.get_child(1) as Control
	var mid: float = dialog.size.y / 2.0
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if target == _side:
		center.anchor_right = 0.66
	elif target == view:
		center.anchor_left = 0.5    # keep the suggested ledge in view
	elif r.get_center().y < mid:
		center.anchor_top = 0.5    # the words below it
	else:
		center.anchor_bottom = 0.5    # above it
	center.offset_top = 0
	center.offset_bottom = 0
	center.offset_left = 0
	center.offset_right = 0


func _end_tour() -> void:
	tour_step = -1
	close_dialog()
	var s: Settings = Settings.new(Settings.default_path())
	s.set_value("maker_tour_done", true)
	s.save()
	_refresh()    # the device may have changed while the tour had focus


func set_tool(t: String) -> void:
	if view == null:
		return
	_reset_input()
	_notice_until = 0
	view.tool = t
	view.mouse_default_cursor_shape = Control.CURSOR_DRAG if t == "pan" else Control.CURSOR_CROSS
	view.anchor = Vector2i(-1, -1)
	for k: String in _tool_buttons:
		(_tool_buttons[k] as Button).set_pressed_no_signal(k == t)
	view.queue_redraw()
	_refresh()


func next_tool(d: int = 1) -> void:
	var list: Array = tools()
	var i: int = list.find(view.tool)
	set_tool(list[posmod(i + d, list.size())])


## MAKER-10: the tools this game's levels use (Link only in Keen 4-6, the games that link).
func tools() -> Array:
	return MakerView.TOOLS.filter(func(t: String) -> bool: return t != "link" or model.engine == KeenLevel.GALAXY)


func _category(d: int) -> void:
	palette.show_category(palette.category + d, true)
	palette.show_chosen()


func _kind(c: Dictionary) -> String:
	if c.name == MakerParts.ITEMS and not c.names.is_empty() and model.engine == KeenLevel.GALAXY:
		return "Pickups"
	if c.name == MakerParts.SPECIAL and not c.names.is_empty():
		return "Characters"
	return KIND_NAMES.get(c.name, c.name)


## A direct route to any category or recent part, including with just a pad.
func show_kinds() -> void:
	ask("PARTS   Pick a kind or a recent part.", [["Back", func() -> void: pass]], "")
	var box: VBoxContainer = dialog.find_child("Box", true, false)
	var grid: GridContainer = GridContainer.new()
	grid.name = "KindsGrid"
	grid.columns = 3
	box.add_child(grid)
	box.move_child(grid, 1)
	var active: Button = null
	for i: int in range(model.parts.categories.size()):
		var c: Dictionary = model.parts.categories[i]
		var title: String = SHORT_KINDS.get(c.name, _kind(c))
		if c.name == MakerModel.ALL_BACKGROUND:
			title = "All backdrops"
		var b: Button = _button(grid, title, _choose_kind.bind(i), "Kind_%d" % i)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.tooltip_text = "%s (%d)" % [_kind(c), c.values.size()]
		b.clip_text = true
		b.expand_icon = true
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.add_theme_constant_override("icon_max_width", 16 * _scale)
		if c.name in [MakerModel.ALL_BACKGROUND, MakerModel.ALL_TILES]:
			b.add_theme_color_override("font_color", MegaTheme.ega(7))
		elif not c.values.is_empty():
			var v: int = c.values[0]
			b.icon = _part_texture(MakerObjects.PLANE, -1 - v) if v < 0 else _part_texture(c.plane, v)
		if i == palette.category:
			active = b
			b.add_theme_color_override("font_color", MegaTheme.ega(10))
	var recent: HBoxContainer = HBoxContainer.new()
	recent.name = "QuickParts"
	box.add_child(recent)
	box.move_child(recent, 2)
	if not _recent.is_empty():
		var label: Label = Label.new()
		label.text = "Recent "
		label.add_theme_color_override("font_color", MegaTheme.ega(11))
		recent.add_child(label)
	for i: int in range(_recent.size()):
		var b: Button = _button(recent, str(i + 1), _choose_quick.bind(i), "Quick_%d" % i)
		b.custom_minimum_size.x = 44.0 * _scale
		b.icon = _part_texture(_recent[i][0], _recent[i][1])
		b.expand_icon = true
	_fit_dialog()
	if active != null:
		active.grab_focus()


func _choose_kind(i: int) -> void:
	close_dialog()
	_category(i - palette.category)


func _choose_quick(i: int) -> void:
	close_dialog()
	choose_recent(i)


func _on_part(plane: int, value: int) -> void:
	_notice_until = 0
	sounds.play("pick")
	view.anchor = Vector2i(-1, -1)
	view.plane = plane
	view.value = value
	if view.tool in ["pick", "erase", "start", "brush", "link", "pan"] or (view.tool == "rect" and plane == MakerObjects.PLANE and not view.terrain() and not view.backdrop()):
		set_tool("paint")
	view.queue_redraw()
	_refresh()


func _on_picked(plane: int, value: int) -> void:
	if not palette.select_value(plane, value):
		view.plane = plane
		view.value = value
	palette.show_chosen()
	set_tool("paint")


## MAKER-10: the parts built with last, newest first ([plane, value]; at most RECENT_MAX), shown under the palette
const RECENT_MAX: int = 6
var _recent: Array = []
var _recent_box: HBoxContainer = null


## Notes a part chosen (moved to the front of the recent ones).
func _note_recent(plane: int, value: int) -> void:
	var p: Array = [plane, value]
	if not _recent.is_empty() and _recent[0] == p:
		return
	_recent.erase(p)
	_recent.push_front(p)
	if _recent.size() > RECENT_MAX:
		_recent.resize(RECENT_MAX)
	_show_recent()


## The recent parts as buttons with their pictures; pressing one (or its number key) chooses it again.
func _show_recent() -> void:
	if _recent_box == null:
		return
	for c: Node in _recent_box.get_children():
		_recent_box.remove_child(c)
		c.queue_free()
	# six to the palette's width (its column, less the gaps)
	var cell: float = maxf(16.0, (_side.custom_minimum_size.x - 2.0 * _scale * (RECENT_MAX - 1)) / RECENT_MAX)
	_recent_box.custom_minimum_size = Vector2(0, cell)    # its room kept while empty (the tour frames it)
	if _recent.is_empty():
		var empty: Label = Label.new()
		empty.text = "Recent parts"
		empty.add_theme_color_override("font_color", MegaTheme.ega(7))
		_recent_box.add_child(empty)
	for i: int in range(_recent.size()):
		var p: Array = _recent[i]
		var b: TextureButton = TextureButton.new()
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.name = "Recent%d" % (i + 1)
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(cell, cell)
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		b.texture_normal = _part_texture(int(p[0]), int(p[1]))
		b.tooltip_text = "%d" % (i + 1)
		b.pressed.connect(choose_recent.bind(i))
		# a frame round it, the first (the part in use) in the focus colour
		var frame: ReferenceRect = ReferenceRect.new()
		frame.editor_only = false
		frame.border_color = MegaTheme.ega(14) if i == 0 else MegaTheme.ega(8)
		frame.border_width = maxf(1.0, _scale * 0.5)
		frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(frame)
		_recent_box.add_child(b)


func _part_texture(plane: int, value: int) -> Texture2D:
	if plane == MakerObjects.PLANE:
		return tiles.object_texture(model.kit.objects[value]) if model.kit != null and value < model.kit.objects.size() else null
	if plane == model.parts.marker_plane():
		return tiles.marker_texture(value)
	return tiles.texture(plane, value)


## Chooses recent part `i` again (0 the last used).
func choose_recent(i: int) -> void:
	if i < 0 or i >= _recent.size():
		return
	var p: Array = _recent[i]
	if palette.select_value(int(p[0]), int(p[1])):
		palette.show_chosen()
	_on_part(int(p[0]), int(p[1]))
	_note_recent(int(p[0]), int(p[1]))


## MAKER-09: what the tool and the part chosen do, in a sentence (the builder's tutor).
func tip() -> String:
	if view.anchor.x >= 0:
		if view.tool == "link":
			return "Pick the target. Esc or B cancels the link."
		if view.tool == "rect":
			var span: Vector2i = (view.anchor - view.cursor).abs() + Vector2i.ONE
			return "Fill %d x %d. Mark the opposite corner. Esc or B cancels." % [span.x, span.y]
		return "Mark the other end. Esc or B cancels."
	match view.tool:
		"brush":
			return "Paint ground. Edges and corners fit themselves."
		"rect":
			if view.plane == MakerObjects.PLANE and not view.terrain() and not view.backdrop():
				return "Choose ground, a pattern or a tile to fill a box."
			return "Drag a box or mark two opposite corners."
	if view.tool != "paint":
		return TOOL_HELP[view.tool]
	if view.plane == MakerObjects.PLANE and model.kit != null and view.value >= 0 and view.value < model.kit.objects.size():
		var o: Dictionary = model.kit.objects[view.value]
		if o.has("slope") or o.has("stretch"):
			return "Drag from one end to the other, or press A / Enter at each end."
		if o.has("terrain"):
			return "Paint ground by dragging. Try Box for a hill."
		if o.has("backdrop"):
			return "Paint the background pattern or fill an area with Box."
		return "Place the whole thing at once. Erase removes it in one go."
	if view.plane == model.parts.marker_plane():
		if view.swimming_start():
			return "Start underwater here. Choose Start to walk again."
		if model.parts.use_of(view.plane, view.value) == MakerParts.ENEMIES:
			return "Place a creature. Press Play to see how it moves!"
		return "Place it where you want it to appear."
	return "Place one tile for fine detail, or drag to paint a line."


## MAKER-05: what the last step calls for (the keycard or gem a door needs, the door a gem holder opens),
## chosen for the player, with a word on the status line.
func _follow_up() -> void:
	var n: Dictionary = model.next_step()
	if n.is_empty():
		return
	if n.has("link_from"):
		set_tool("link")
		view.anchor = n.link_from
	elif n.has("part"):
		if palette.select_value(int(n.part[0]), int(n.part[1])):
			palette.show_chosen()
		view.plane = int(n.part[0])
		view.value = int(n.part[1])
		set_tool("paint")
	_notice = str(n.say)
	_notice_until = Time.get_ticks_msec() + 8000
	sounds.play("ask")
	view.queue_redraw()


func _history(redo: bool) -> void:
	_reset_input()
	var changed: bool = model.redo() if redo else model.undo()
	view.anchor = Vector2i(-1, -1)
	if changed:
		_notice = "Restored! Press Play to try it." if redo else "Undone! Press Redo to put it back."
	else:
		_notice = "Nothing to redo." if redo else "Nothing to undo."
	_notice_until = Time.get_ticks_msec() + 1900
	view.queue_redraw()
	_refresh()


func toggle_whole() -> void:
	view.toggle_overview()
	_refresh()


func _zoom(direction: int) -> void:
	view.zoom_step(direction)
	view.set_cursor(view.cursor)
	_refresh()


func _refresh() -> void:
	if page != "editor" or view == null or model.level == null:
		return
	_undo_b.disabled = not model.can_undo()
	_redo_b.disabled = not model.can_redo()
	_whole_b.text = "Back" if view.in_overview() else "Map"
	var c: Dictionary = palette.current()
	if not c.is_empty():
		_part_label.text = "%s  %d/%d" % [SHORT_KINDS.get(c.name, _kind(c)), palette.index + 1, c.values.size()]
		_cat_label.tooltip_text = "%s   %d of %d\nChoose another kind (C / L3)" % [_kind(c), palette.index + 1, c.values.size()]
	var part: String = palette.part_name() if palette.part() == [view.plane, view.value] else "Copied part"
	hints.text = EDITOR_KEYS[_device]
	if _read_revision != model.revision:
		_start = model.start_at()
		_object_count = model.objects()
		_cleared = model.is_cleared()
		_read_revision = model.revision
	_level_label.text = ("KEEN MAKER   " if size.x >= 605 * _scale else "") + "%s   %s" % [_title(game), model.doc_name]
	_level_label.tooltip_text = "%s   %dx%d   %s" % [model.doc_name, model.level.width, model.level.height,
		"Start %d,%d" % [_start.x, _start.y] if _start.x >= 0 else "No start"]
	var unsaved: bool = model.dirty or model.path.is_empty()
	_save_label.text = ("Cleared!  " if _cleared else "") + ("Unsaved " if unsaved else "Saved ")
	_save_label.add_theme_color_override("font_color", MegaTheme.ega(14 if unsaved else 10))
	var under: String = ""
	if model.level.in_bounds(view.cursor.x, view.cursor.y):
		var mv: int = model.level.get_word(model.parts.marker_plane(), view.cursor.x, view.cursor.y)
		var tv: int = model.level.get_word(model.parts.tile_plane(), view.cursor.x, view.cursor.y)
		under = model.parts.marker_name(mv) if mv != 0 else ""
		if under == "":
			under = "Keen's start" if view.cursor == _start else model.parts.use_of(model.parts.tile_plane(), tv)
		var to: Vector2i = model.parts.link_target(model.level, view.cursor.x, view.cursor.y)
		if to.x >= 0:
			under += ", works on %d,%d" % [to.x, to.y]
	var info: String = tip()
	if view.show_lesson():
		info = {"keys": "Hold Enter and move right to build a ledge in the yellow boxes.",
			"pad": "Hold A and move right to build a ledge in the yellow boxes."}.get(_device, "Tap or drag across the yellow boxes to build a ledge.")
	if Time.get_ticks_msec() < _notice_until:
		info = _notice
	var selection: String = part if view.tool in ["paint", "rect"] else TOOL_NAMES[view.tool]
	var details: String = "%s   %d%%   (%d,%d) %s" % [selection, roundi(view.zoom * 100), view.cursor.x, view.cursor.y, under]
	status.text = info + "\n" + details + "   objects %d/%d" % [_object_count, MakerModel.OBJECT_LIMIT[model.engine]]


func save() -> bool:
	if model.save_doc():
		_notice = "Saved \"%s\" into your levels." % model.doc_name
		_notice_until = Time.get_ticks_msec() + 2400
		_refresh()
		return true
	_notice = "Not saved: " + model.error
	_notice_until = Time.get_ticks_msec() + 8000
	_refresh()
	return false


## The editor's menu (Start, Escape): everything the bar holds, for the pad and keys.
func open_menu() -> void:
	ask("%s" % model.doc_name, [["Back to editing", func() -> void: pass], ["Play from Keen's start", play_start],
		["Play from the cursor", play_here], ["Save", save], ["Rename", func() -> void: rename_box("", model.doc_name)],
		["Undo", _history.bind(false)], ["Redo", _history.bind(true)],
		["Return to zoom" if view.in_overview() else "See all", toggle_whole], ["Level settings", show_slots],
		["Parts", show_kinds], ["Controls", show_controls], ["Show me around", start_tour], ["Back to your levels", leave_editor]], "")
	(dialog.find_child("Ask_Undo", true, false) as Button).disabled = not model.can_undo()
	(dialog.find_child("Ask_Redo", true, false) as Button).disabled = not model.can_redo()


func show_controls() -> void:
	ask("BUILD\nArrows / D-pad move. Hold Enter or A to paint. Delete / B erases. Tab / X changes tools.\n\n"
		+ "PARTS\nPress C or click the left stick. PgUp PgDn / LT RT change kind. [ ] / LB RB pick a part. Keys 1 to 6 recall recent parts.\n\n"
		+ "VIEW\nZ / Back shows the map. Wheel or + - zooms. Right click copies. Look or middle drag moves the view.\n\n"
		+ "PLAY\nP / Y tries from here. F5 plays from the start. Edit or F12 brings you back. Ctrl+Z / R3 undoes, Ctrl+Y redoes, Ctrl+S saves.", [["Back", open_menu]], "")


## Leaves the editor for the library, saving first (the user, 2026-10-11: no question; undo works while
## the level is open).
func leave_editor() -> void:
	if model.dirty and not save():
		return
	show_library(model.path)


## The level's settings: which of the game's level slots it plays as (its music and that level's own
## behaviour come with it); back to the editor.
func show_slots() -> void:
	# Keep the live editor underneath. Changing the music must not cost the player
	# their cursor, current part, recent strip, tool, zoom or scroll position.
	var options: Array = []
	for e: Array in model.slot_choices():
		var n: int = int(e[0])
		var label: String = "%d  %s" % [n, e[1]] if model.engine != KeenLevel.VORTICONS else str(e[1])
		options.append([label + ("   (now)" if n == model.number else ""), _set_slot.bind(n), "Slot_%d" % n])
	options.append(["Back", func() -> void: pass])
	ask("Choose a level for its music and special rules.", options, "")
	page = "slots"
	_focus(dialog.find_child("Slot_%d" % model.number, true, false) as Control)


func _set_slot(n: int) -> void:
	model.set_slot(n)
	_notice = "Plays as level %d now." % n
	_notice_until = Time.get_ticks_msec() + 3500
	_refresh()


# ------------------------------------------------------------------ dialogs

## A framed box over the page with a message and buttons ([text, callable]); the first focused. Each
## button closes the box, then calls its callable. `focus_back`: the node to focus after (by name).
func ask(text: String, buttons: Array, focus_back: String) -> void:
	close_dialog()
	_reset_input()
	_dialog_return = get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focus_back != "":
		_dialog_return = _page_box.find_child(focus_back, true, false) as Control
	dialog = ColorRect.new()
	dialog.name = "Dialog"
	(dialog as ColorRect).color = Color(0, 0, 0, 0.6)
	dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dialog.add_child(center)
	var sc: ScrollContainer = ScrollContainer.new()
	sc.name = "DialogScroll"
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	center.add_child(sc)
	var panel: PanelContainer = PanelContainer.new()
	sc.add_child(panel)
	var m: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		m.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(m)
	var col: VBoxContainer = VBoxContainer.new()
	col.name = "Box"
	col.add_theme_constant_override("separation", 6)
	m.add_child(col)
	if text != "":
		var q: Label = Label.new()
		q.name = "Question"
		q.text = text
		q.add_theme_color_override("font_color", MegaTheme.ega(14))
		q.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(q)
	var first: Button = null
	var compact: bool = buttons.size() >= 10
	if compact:
		col.add_theme_constant_override("separation", 1)
	var styles: Dictionary = {}
	if compact:
		for state: String in ["normal", "pressed", "focus", "hover", "disabled"]:
			var style: StyleBox = theme.get_stylebox(state, "Button").duplicate()
			style.content_margin_top = 5 * _scale
			style.content_margin_bottom = 5 * _scale
			styles[state] = style
	for spec: Array in buttons:
		var cb: Callable = spec[1]
		var b: Button = _button(col, spec[0], func() -> void:
			close_dialog()
			cb.call(), str(spec[2]) if spec.size() > 2 else "Ask_" + str(spec[0]).replace(" ", "_").replace("'", ""))
		for state: String in styles:
			b.add_theme_stylebox_override(state, styles[state])
		if first == null:
			first = b
	add_child(dialog)
	panel.minimum_size_changed.connect(_fit_dialog)
	_fit_dialog()
	_page_box.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
	first.grab_focus()
	sc.set_deferred("scroll_vertical", 0)


## Keep long menus reachable on short displays and when resizing mid-dialog.
func _fit_dialog() -> void:
	if dialog == null:
		return
	var sc: ScrollContainer = dialog.find_child("DialogScroll", true, false)
	var panel: PanelContainer = sc.get_child(0)
	var q: Label = panel.find_child("Question", true, false)
	if q != null:
		var grid: GridContainer = panel.find_child("KindsGrid", true, false)
		if grid != null:
			grid.columns = 3 if size.x >= 420 * _scale else 2
			q.custom_minimum_size.x = minf(size.x - 56 - 16 * _scale, 387 * _scale)
		elif dialog.name == "Tour":
			var fraction: float = 0.5 if tour_step == 0 else 0.66
			q.custom_minimum_size.x = minf(size.x * fraction - 56 - 14 * _scale, 300 * _scale)
		else:
			q.custom_minimum_size.x = minf(get_viewport_rect().size.x * 0.6, 320 * _scale)
	sc.custom_minimum_size.y = minf(panel.get_combined_minimum_size().y, maxf(64.0, size.y - 16))


func close_dialog() -> void:
	if dialog == null:
		return
	if page == "slots":
		page = "editor"
	dialog.queue_free()
	remove_child(dialog)
	dialog = null
	_rename_edit = null
	_page_box.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
	if page == "editor" and view != null:
		view.grab_focus()
	elif _dialog_return != null and is_instance_valid(_dialog_return) and _dialog_return.is_inside_tree():
		_dialog_return.grab_focus()
	_dialog_return = null


## The rename box: a line typed with the keys, or with the d-pad (Up and Down step the letter, Right moves
## on, Left erases: PadTextEntry's way); OK keeps it. `path` a library file ("" for the level being made).
func rename_box(path: String, name: String) -> void:
	ask("New name (keys, or the d-pad: up/down change the letter, right adds one, left erases):",
		[["OK", func() -> void: _rename(path)], ["Cancel", func() -> void: pass]], "")
	var box: VBoxContainer = dialog.find_child("Box", true, false)
	_rename_edit = LineEdit.new()
	_rename_edit.name = "Name"
	_rename_edit.text = name
	_rename_edit.max_length = 40
	_rename_edit.custom_minimum_size = Vector2(180 * _scale, 0)
	_pending_name = name
	_rename_edit.text_changed.connect(func(t: String) -> void: _pending_name = t)
	_rename_edit.text_submitted.connect(func(_t: String) -> void: (box.find_child("Ask_OK", true, false) as Button).pressed.emit())
	box.add_child(_rename_edit)
	box.move_child(_rename_edit, 1)
	_rename_edit.grab_focus()
	_rename_edit.caret_column = name.length()


func _rename(path: String) -> void:
	var name: String = _pending_name.strip_edges()
	if name == "":
		status.text = "A level needs a name."
		return
	if path == "":
		model.doc_name = name
		model.dirty = true
		_refresh()
		return
	var ok: bool = library.rename(path, name)
	show_library(path)
	status.text = ("Renamed \"%s\"." % name) if ok else "Not renamed: " + library.error


var _pending_name: String = ""


## The pad's d-pad typing into the rename box (PadTextEntry's rules).
func _pad_type(dir: JoyButton) -> void:
	var sc: int = {JOY_BUTTON_DPAD_UP: PadTextEntry.UP, JOY_BUTTON_DPAD_DOWN: PadTextEntry.DOWN,
		JOY_BUTTON_DPAD_LEFT: PadTextEntry.LEFT, JOY_BUTTON_DPAD_RIGHT: PadTextEntry.RIGHT}[dir]
	var r: Array = PadTextEntry.press(_rename_edit.text, _rename_edit.caret_column, sc,
		func(t: String) -> bool: return t.length() < _rename_edit.max_length)
	_rename_edit.text = r[0]
	_rename_edit.caret_column = r[1]
	_pending_name = r[0]


# ------------------------------------------------------------------ playing

## Only for a Maker playtest. This child sees its shortcuts before the host.
## The regular game keeps all of its keys and all its screen space.
class ReturnButton extends Button:
	var session: GameHost
	var touch: int = -1
	var use_stick: bool = true
	var intro_until: int = 0
	var prompt: String

	func setup(target: GameHost, editor: bool, device: String) -> void:
		session = target
		focus_mode = FOCUS_NONE
		mouse_default_cursor_shape = CURSOR_POINTING_HAND
		name = "BackToMaker"
		for action: String in ControlsModel.PAD_ACTIONS:
			if session.controls.buttons(action).has(JOY_BUTTON_RIGHT_STICK):
				use_stick = false
		prompt = "Edit" if editor else "Levels"
		text = prompt
		if device != "touch":
			text += "  F12" + (" / R3" if use_stick else "")
		tooltip_text = "Back to Keen Maker"
		pressed.connect(session.stop)
		_place()

	func _process(_delta: float) -> void:
		if intro_until == 0 and session.frames_shown > 0:
			intro_until = Time.get_ticks_msec() + 3500
		if intro_until > 0 and Time.get_ticks_msec() >= intro_until:
			text = prompt
			self_modulate.a = 1.0 if is_hovered() else 0.52
		_place()

	func _place() -> void:
		# Keep the score box clear. On a narrow screen the button also
		# gives way to the three touch controls, including mirrored layouts.
		size = get_combined_minimum_size()
		var x: float = roundf((session.size.x - size.x) / 2.0)
		var touch_bar: TouchOverlay = session.overlay
		if touch_bar != null and touch_bar.visible:
			var edge: Rect2 = touch_bar.button_rect("Status")
			if touch_bar.layout == "swapped":
				x = maxf(x, edge.end.x + 6)
			else:
				x = minf(x, edge.position.x - size.x - 6)
		position = Vector2(clampf(x, 0.0, session.size.x - size.x), 8)

	func _input(event: InputEvent) -> void:
		if session.pad_paused:
			return
		if session.engine != null and "controls_capture" in session.engine and str(session.engine.get("controls_capture")) != "":
			return
		if event is InputEventScreenTouch:
			# TouchOverlay handles all releases. Track the finger that pressed
			# this button ourselves and leave every other touch to the game.
			var inside: bool = get_global_rect().has_point(event.position)
			if event.pressed and inside and touch < 0:
				touch = event.index
			elif not event.pressed and event.index == touch:
				touch = -1
				if inside and not event.canceled:
					session.stop()
			else:
				return
		elif event is InputEventKey and event.keycode == KEY_F12:
			if event.pressed and not event.echo:
				session.stop()
		elif use_stick and event is InputEventJoypadButton and event.button_index == JOY_BUTTON_RIGHT_STICK:
			if event.pressed:
				session.stop()
		else:
			return
		get_viewport().set_input_as_handled()


func play_start() -> void:
	_play(Vector2i(-1, -1))


func play_here() -> void:
	_play(view.cursor if view != null else Vector2i(-1, -1))


func play_saved(path: String) -> void:
	if not model.load_doc(path):
		status.text = "Can't open it: " + model.error
		return
	_played_from = path
	_play(Vector2i(-1, -1))


## Plays the level (MAKER-02's start-anywhere: Keen set down at `at` when it is in the level); back here
## when the level ends, everything where it was, and Keen's run left as the trail.
func _play(at: Vector2i, checked: bool = false) -> void:
	_reset_input()
	# V15-04: what would spoil the play said first (a door with no key); play anyway, or keep building
	var trouble: Array = [] if checked else model.problems()
	if not checked and not trouble.is_empty() and model.start_at().x >= 0:
		ask("
".join(trouble), [["Keep building", func() -> void: pass], ["Play anyway", func() -> void: _play(at, true)]], "")
		return
	var req: Dictionary = model.play_request(_title(game), at)
	if req.is_empty():
		status.text = "Can't play: " + model.error
		return
	host = GameHost.new()
	host.settings_path = Settings.default_path()
	add_child(host)
	if not host.start(req):
		status.text = "Can't play: " + host.error
		host.queue_free()
		host = null
		return
	_body.visible = false
	var resume_building: ReturnButton = ReturnButton.new()
	resume_building.icon = _icons.paint
	host.add_child(resume_building)
	resume_building.setup(host, page == "editor", _device)
	model.trail = PackedVector2Array()
	_from_start = at.x < 0 or not model.level.in_bounds(at.x, at.y)
	_played = host.engine    # kept: the host lets its engine go before it says the game finished
	host.finished.connect(_on_played)


func _process(delta: float) -> void:
	if _opening != null:
		_load_progress()
		return
	if host != null:
		_record_trail()
		return
	if page != "editor" or dialog != null or view == null:
		_held = Vector2i.ZERO
		return
	if _notice_until > 0 and Time.get_ticks_msec() >= _notice_until:
		_notice_until = 0
		_refresh()
	var d: Vector2i = Vector2i(int(Input.is_action_pressed("ui_right")) - int(Input.is_action_pressed("ui_left")),
		int(Input.is_action_pressed("ui_down")) - int(Input.is_action_pressed("ui_up")))
	if d == Vector2i.ZERO:
		_held = d
		return
	if d != _held:
		_held = d
		_held_for = 0.0
		_step_cursor(d)
		return
	_held_for += delta
	if _held_for >= REPEAT_FIRST:
		_held_for -= REPEAT_EVERY
		_step_cursor(d)


func _step_cursor(d: Vector2i) -> void:
	view.move_cursor(d)
	if _a_down:
		view.act_at(view.cursor, true)
	elif _b_down:
		_erase_at_cursor(true)
	_refresh()


func _record_trail() -> void:
	var e: Object = host.engine
	var p: Vector2 = Vector2(-1, -1)
	if e == null:
		return
	if e is GalGame:
		var o: Object = (e as GalGame).ck_keenObj
		if o != null:
			p = Vector2(int(o.get("posX")), int(o.get("posY"))) / 256.0 + Vector2(0.5, 1.0)
	elif e is DreamsGame:
		var o: Object = (e as DreamsGame).player
		if o != null:
			p = Vector2(int(o.get("x")), int(o.get("y"))) / 256.0 + Vector2(0.5, 1.0)
	elif e is VortScreens and e.get("shell_in_level") and not (e.get("objlist") as Array).is_empty():
		var o: Object = (e.get("objlist") as Array)[0]
		p = Vector2(int(o.get("x")), int(o.get("y"))) / 4096.0 + Vector2(0.5, 1.0)
	# (before Keen is set down his place is the map's corner)
	if p.x < 0 or p == Vector2(0.5, 1.0) or model.level == null or not model.level.in_bounds(int(p.x), int(p.y)):
		return
	if model.trail.is_empty() or model.trail[model.trail.size() - 1].distance_to(p) >= 0.2:
		if model.trail.size() < TRAIL_MAX:
			model.trail.append(p)


func _on_played(_message: String) -> void:
	var won: bool = model.note_play(_played, _from_start)
	_played = null
	var result: String = "Back to building! Change the level or press Play to go again."
	if won and _from_start and model.path != "" and not model.dirty:
		if model.save_doc():
			result = "Cleared! Your level is ready to share."
		else:
			model.dirty = true
			result = "Cleared, but the save failed. " + model.error
	elif won and _from_start:
		model.dirty = true
		result = "Cleared! Save this level to share it."
	elif won:
		result = "Finished! Play from Keen's start to unlock sharing."
	host.queue_free()
	host = null
	_body.visible = true
	if page == "editor" and view != null:
		view.grab_focus()
		view.queue_redraw()
		_notice = result
		_notice_until = Time.get_ticks_msec() + 5000
		_refresh()
	else:
		show_library(_played_from)
		status.text = result if won else "Back from playing."
	_played_from = ""


# ------------------------------------------------------------------ input

func _erase_at_cursor(drag: bool) -> void:
	var t: String = view.tool
	view.tool = "unbrush" if t == "brush" else "erase"
	view.act_at(view.cursor, drag)
	view.tool = t


## Leaves the maker (to the launcher, or quits when run on its own).
func leave() -> void:
	if standalone:
		get_tree().quit()
	else:
		closed.emit()


## Escape / B / Android's Back on the maker: closes the dialog, or goes back a page; the games page leaves.
func back() -> void:
	if host != null:
		# Mirror the launcher's Android Back even while testing a level. Release
		# only in the same session, never in a second play started in the meantime.
		var playing: int = host.get_instance_id()
		host.send_key(0x01, true)
		get_tree().create_timer(0.1).timeout.connect(func() -> void:
			if host != null and host.get_instance_id() == playing:
				host.send_key(0x01, false))
		return
	if _opening != null:
		return
	if chooser != null:
		close_chooser()
	elif dialog != null and dialog.name == "Tour":
		_end_tour()
	elif dialog != null:
		close_dialog()
	elif page == "editor":
		if not _cancel_anchor():
			open_menu()
	elif page == "remix":
		show_library()
	elif page == "library":
		_return_focus = game
		show_games()
	else:
		leave()


func _cancel_anchor() -> bool:
	if view.anchor.x < 0:
		return false
	view.anchor = Vector2i(-1, -1)
	_notice_until = 0
	view.queue_redraw()
	_refresh()
	return true


func _input(event: InputEvent) -> void:
	if host != null:
		return
	var jb: InputEventJoypadButton = event as InputEventJoypadButton
	var jm: InputEventJoypadMotion = event as InputEventJoypadMotion
	var device: String = _device
	if jb != null or (jm != null and absf(jm.axis_value) > 0.5):
		device = "pad"
	elif event is InputEventKey:
		device = "keys"
	elif event is InputEventScreenTouch:
		device = "touch"
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		device = "mouse"
	if device != _device:
		_device = device
		if page == "editor" and dialog == null:
			_refresh()
	# the rename box: the d-pad types (PadTextEntry)
	if _rename_edit != null and jb != null and jb.pressed and jb.button_index in [JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
		_pad_type(jb.button_index)
		get_viewport().set_input_as_handled()
		return
	if _rename_edit != null and jb != null and jb.button_index == JOY_BUTTON_A:
		if jb.pressed:
			(dialog.find_child("Ask_OK", true, false) as Button).pressed.emit()    # A keeps the name
		get_viewport().set_input_as_handled()
		return
	if page == "editor" and dialog == null and view != null:
		if jb != null:
			_editor_pad(jb)
			get_viewport().set_input_as_handled()
			return
		if jm != null and (jm.axis == JOY_AXIS_TRIGGER_LEFT or jm.axis == JOY_AXIS_TRIGGER_RIGHT):
			var on: bool = jm.axis_value > 0.5
			if on and not _trig.get(jm.axis, false):
				_category(-1 if jm.axis == JOY_AXIS_TRIGGER_LEFT else 1)
			_trig[jm.axis] = on
			get_viewport().set_input_as_handled()
			return
		# the arrows, the d-pad and the stick move the cursor (_process), not the focus
		for a: String in ["ui_left", "ui_right", "ui_up", "ui_down"]:
			if event.is_action(a):
				get_viewport().set_input_as_handled()
				return
		var k: InputEventKey = event as InputEventKey
		if k != null:
			if not k.pressed and k.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_DELETE, KEY_BACKSPACE]:
				if k.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
					_a_down = false
				else:
					_b_down = false
				view.act_end()
				get_viewport().set_input_as_handled()
			elif k.pressed and _editor_key(k):
				get_viewport().set_input_as_handled()
		return
	# on its own the maker makes the pad's A and Start ui_accept and B ui_cancel (as the launcher does)
	if standalone and jb != null:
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


func _editor_pad(jb: InputEventJoypadButton) -> void:
	match jb.button_index:
		JOY_BUTTON_A:
			_a_down = jb.pressed
			if jb.pressed:
				view.act_at(view.cursor)
			else:
				view.act_end()
		JOY_BUTTON_B:
			if jb.pressed and _cancel_anchor():
				return
			_b_down = jb.pressed
			if jb.pressed:
				_erase_at_cursor(false)
			else:
				view.act_end()
		_:
			if not jb.pressed:
				return
			match jb.button_index:
				JOY_BUTTON_X:
					next_tool()
				JOY_BUTTON_Y:
					play_here()
				JOY_BUTTON_LEFT_STICK:
					show_kinds()
				JOY_BUTTON_RIGHT_STICK:
					_history(false)
				JOY_BUTTON_LEFT_SHOULDER:
					palette.step(-1)
					palette.show_chosen()
				JOY_BUTTON_RIGHT_SHOULDER:
					palette.step(1)
					palette.show_chosen()
				JOY_BUTTON_START:
					open_menu()
				JOY_BUTTON_BACK:
					toggle_whole()
	_refresh()


func _editor_key(k: InputEventKey) -> bool:
	if k.echo and k.keycode not in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT, KEY_PAGEUP, KEY_PAGEDOWN]:
		return true
	if k.ctrl_pressed:
		match k.keycode:
			KEY_Z:
				_history(false)
			KEY_Y:
				_history(true)
			KEY_S:
				save()
			_:
				return false
		return true
	match k.keycode:
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			_a_down = true
			view.act_at(view.cursor)
		KEY_DELETE, KEY_BACKSPACE:
			_b_down = true
			_erase_at_cursor(false)
		KEY_C:
			show_kinds()
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD:
			_zoom(1)
		KEY_MINUS, KEY_KP_SUBTRACT:
			_zoom(-1)
		KEY_TAB:
			next_tool(-1 if k.shift_pressed else 1)
		KEY_BRACKETLEFT:
			palette.step(-1)
			palette.show_chosen()
		KEY_BRACKETRIGHT:
			palette.step(1)
			palette.show_chosen()
		KEY_PAGEUP:
			_category(-1)
		KEY_PAGEDOWN:
			_category(1)
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
			choose_recent(k.keycode - KEY_1)
		KEY_P:
			play_here()
		KEY_F5:
			play_start()
		KEY_Z:
			toggle_whole()
		KEY_ESCAPE:
			back()
		_:
			return false
	_refresh()
	return true


func _unhandled_input(event: InputEvent) -> void:
	if host != null:
		return
	if event.is_action_pressed("ui_cancel"):
		back()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and standalone:
		back()
	elif what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		if page in ["editor", "slots"] and model.dirty:
			_reset_input()
			save()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_reset_input()
	elif what == NOTIFICATION_RESIZED:
		_apply_scale()
		_fit_dialog()


## The maker's pixel scale for a window's: Megarocket's (MegaTheme.pixel_scale), a step smaller from 4 up (a
## tool: more room for the level) but never below 2 there, so its text stays as readable as the launcher's
## at 720p and keeps up with 1080p and 4K (the user, 2026-10-13: the new pages too small on big screens).
static func ui_scale(window: Vector2) -> int:
	var s: int = MegaTheme.pixel_scale(window)
	return s - 1 if s >= 4 else s


func _side_width() -> float:
	return maxf(128.0 * _scale, MakerPalette.COLUMNS * (16.0 * clampi(_scale, 2, 6) + 4.0) + 16)


## The theme, the side panel and the level's first zoom for the window's size now (and again on a resize).
func _apply_scale() -> void:
	var s: int = ui_scale(size if size.x > 0 else get_viewport_rect().size)
	if s == _scale:
		return
	_scale = s
	theme = MegaTheme.build(s)
	_icons = Icons.build(s)
	for b: Button in _symbols:
		_style_symbol(b)
	if _side != null:
		_side.custom_minimum_size = Vector2(_side_width(), 0)
	if palette != null:
		palette.zoom = clampi(s, 2, 6)
		palette._resize()
		_recent_box.add_theme_constant_override("separation", 2 * s)
		_show_recent()


func _focus(c: Control) -> void:
	if c != null:
		(func() -> void:
			if is_instance_valid(c) and c.is_inside_tree():
				c.grab_focus()).call_deferred()
