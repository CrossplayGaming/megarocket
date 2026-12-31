# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
class_name MakerLibrary
extends RefCounted
## V15-03: the player's own levels, per game, in the player's folder (Settings.user_dir()/maker/<game>,
## never a game's folder and never the repository). One file per level ("<id>.mkl", JSON): its name, when
## it was made and last changed, the game's level slot it plays as, where it came from ("new" or "remix
## <n>"), its size, the engine's header values, its planes (16-bit words, deflated, base64) and Keen's
## last test run (the trail). A level is played by writing it into the engine's own format (MakerModel).

const EXT: String = "mkl"
const FORMAT: int = 1

var error: String = ""


## JSON numbers arrive as floats. Don't convert strings, arrays or fractional values into
## map dimensions, slot numbers, etc.
static func integer(v: Variant, fallback: int = -1) -> int:
	if v is int:
		return v
	if v is float and is_finite(v) and v == floorf(v) and absf(v) <= 9007199254740991.0:
		return int(v)
	return fallback


## A plane's byte length is a 16-bit word. Vorticons rounds it up to 16 bytes.
## Check before allocating or decompressing anything, including levels from other players.
static func valid_size(engine: String, w: int, h: int) -> bool:
	var max_cells: int = 32760 if engine == KeenLevel.VORTICONS else 32767
	return KeenLevel.PLANE_NAMES.has(engine) and w > 0 and w <= max_cells and h > 0 and h <= max_cells and w * h <= max_cells


static func decode_planes(level: KeenLevel, planes: Variant) -> bool:
	if not planes is Array or planes.size() != level.planes.size():
		return false
	var bytes: int = level.width * level.height * 2
	for p: int in range(planes.size()):
		if not planes[p] is String or planes[p] == "":
			return false
		var encoded: PackedByteArray = Marshalls.base64_to_raw(planes[p])
		if encoded.is_empty():
			return false
		var raw: PackedByteArray = encoded.decompress(bytes, FileAccess.COMPRESSION_DEFLATE)
		if raw.size() != bytes:
			return false
		level.planes[p] = LevelCodec.bytes_to_words(raw)
	return true


## The folder a game's levels live in.
static func dir_for(game: String) -> String:
	return Settings.user_dir().path_join("maker").path_join(game)


## V15-04's sharing: where shared level files are written (to send on), and where ones received are put
## to bring in.
static func shared_dir() -> String:
	return Settings.user_dir().path_join("maker").path_join("shared")


static func inbox_dir() -> String:
	return Settings.user_dir().path_join("maker").path_join("inbox")


## The game's saved levels, newest change first: [{path, name, created, modified, slot, origin}].
static func list(game: String) -> Array:
	var out: Array = []
	var dir: String = dir_for(game)
	if not DirAccess.dir_exists_absolute(dir):
		return out
	for f: String in DirAccess.get_files_at(dir):
		if f.ends_with("." + EXT + ".BAK"):
			f = f.trim_suffix(".BAK")
			if FileAccess.file_exists(dir.path_join(f)):
				continue
		if f.get_extension() != EXT:
			continue
		var meta: Dictionary = _read_json(dir.path_join(f))
		if meta.is_empty() or str(meta.get("game", "")) != game:
			continue
		out.append({"path": dir.path_join(f), "name": str(meta.get("name", f.get_basename())),
			"created": integer(meta.get("created"), 0), "modified": integer(meta.get("modified"), 0),
			"slot": integer(meta.get("slot"), 1), "origin": str(meta.get("origin", "new")), "cleared": str(meta.get("cleared", "")) != ""})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.modified > b.modified or (a.modified == b.modified and str(a.path) < str(b.path)))
	return out


static func _read_json(path: String) -> Dictionary:
	var text: String = PlayerFile.read(path).get_string_from_utf8()
	if text == "":
		return {}
	var json: JSON = JSON.new()
	return json.data if json.parse(text) == OK and json.data is Dictionary else {}


## A new file name in the game's folder (the time, then a number if taken).
static func new_path(game: String) -> String:
	var dir: String = dir_for(game)
	var base: String = "level_%d" % int(Time.get_unix_time_from_system())
	var path: String = dir.path_join(base + "." + EXT)
	var n: int = 2
	while FileAccess.file_exists(PlayerFile.readable(path)):
		path = dir.path_join("%s_%d.%s" % [base, n, EXT])
		n += 1
	return path


## Writes a level to `path`: `meta` holds game, name, slot, origin (and created, kept from the file it
## replaces); `trail` Keen's last run. False with `error`.
func save(path: String, level: KeenLevel, meta: Dictionary, trail: PackedVector2Array = PackedVector2Array()) -> bool:
	error = ""
	var game: String = str(meta.get("game", ""))
	if game == "" or level == null:
		error = "no level to save"
		return false
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var planes: Array = []
	for words: PackedInt32Array in level.planes:
		var raw: PackedByteArray = LevelCodec.words_to_bytes(words)
		planes.append(Marshalls.raw_to_base64(raw.compress(FileAccess.COMPRESSION_DEFLATE)))
	var now: int = int(Time.get_unix_time_from_system())
	var old: Dictionary = _read_json(path)
	var t: Array = []
	for p: Vector2 in trail:
		t.append([snappedf(p.x, 0.01), snappedf(p.y, 0.01)])
	var doc: Dictionary = {"megarocket_maker": FORMAT, "game": game, "engine": level.engine,
		"name": str(meta.get("name", "My level")), "created": integer(old.get("created", meta.get("created")), now),
		"modified": now, "slot": int(meta.get("slot", 1)), "origin": str(meta.get("origin", "new")), "cleared": str(meta.get("cleared", "")),
		"width": level.width, "height": level.height, "fields": level.fields, "planes": planes, "trail": t}
	if not PlayerFile.write(path, JSON.stringify(doc, " ").to_utf8_buffer()):
		error = "cannot finish saving " + path.get_file()
		return false
	return true


## Reads a saved level: {level: KeenLevel, meta: the file's other values, trail: PackedVector2Array};
## empty with `error`.
func load_level(path: String) -> Dictionary:
	error = ""
	var doc: Dictionary = _read_json(path)
	if doc.is_empty() or integer(doc.get("megarocket_maker")) != FORMAT:
		error = "%s is not a Keen Maker level" % path.get_file()
		return {}
	var w: int = integer(doc.get("width"))
	var h: int = integer(doc.get("height"))
	var engine: String = str(doc.get("engine", ""))
	if not valid_size(engine, w, h) or MakerModel.ENGINES.get(str(doc.get("game", ""))) != engine or integer(doc.get("slot", 1)) < 0:
		error = "%s: its size or planes are wrong" % path.get_file()
		return {}
	var level: KeenLevel = KeenLevel.create(engine, w, h, str(doc.get("name", "")))
	if not decode_planes(level, doc.get("planes")):
		error = "%s: damaged level data" % path.get_file()
		return {}
	var fields: Variant = doc.get("fields", {})
	if fields is Dictionary:
		for k: String in fields:
			level.fields[k] = integer(fields[k], 0)
	var trail: PackedVector2Array = PackedVector2Array()
	if doc.get("trail") is Array:
		for p: Variant in doc.trail:
			if p is Array and p.size() == 2 and (p[0] is float or p[0] is int) and (p[1] is float or p[1] is int):
				trail.append(Vector2(float(p[0]), float(p[1])))
	doc.erase("planes")
	doc.erase("trail")
	return {"level": level, "meta": doc, "trail": trail}


## Gives a saved level a new name. False with `error`.
func rename(path: String, name: String) -> bool:
	var got: Dictionary = load_level(path)
	if got.is_empty():
		return false
	var meta: Dictionary = got.meta
	meta["name"] = name
	return save(path, got.level, meta, got.trail)


## A copy of a saved level under a new file ("<name> copy"); its path, or "" with `error`.
func duplicate_level(path: String) -> String:
	var got: Dictionary = load_level(path)
	if got.is_empty():
		return ""
	var meta: Dictionary = got.meta
	meta["name"] = str(meta.get("name", "")) + " copy"
	meta.erase("created")
	var to: String = new_path(str(meta.get("game", "")))
	return to if save(to, got.level, meta, got.trail) else ""


## Removes a saved level's file (asked first on the screen). Only files of the maker's own folder.
func delete(path: String) -> bool:
	error = ""
	var game: String = path.get_base_dir().get_file()
	if path.get_extension() != EXT or not MakerModel.ENGINES.has(game) or path.get_base_dir().simplify_path() != dir_for(game).simplify_path():
		error = "not a Keen Maker level"
		return false
	if not PlayerFile.erase(path):
		error = "cannot remove " + path.get_file()
		return false
	return true
