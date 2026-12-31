# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
class_name PlayerFile
extends RefCounted
## Keep the last complete save across a failed write or an interrupted swap.
## The .TMP is never a candidate for loading. A .BAK by itself is the old save.

static func readable(path: String) -> String:
	if not FileAccess.file_exists(path) and FileAccess.file_exists(path + ".BAK"):
		return path + ".BAK"
	return path


static func read(path: String) -> PackedByteArray:
	var file: FileAccess = FileAccess.open(readable(path), FileAccess.READ)
	return file.get_buffer(file.get_length()) if file != null else PackedByteArray()


static func write(path: String, bytes: PackedByteArray) -> bool:
	if path == "":
		return false
	path = ProjectSettings.globalize_path(path)
	var dir: String = path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir) and DirAccess.make_dir_recursive_absolute(dir) != OK:
		return false
	var tmp: String = path + ".TMP"
	var bak: String = path + ".BAK"
	var file: FileAccess = FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	var ok: bool = file.store_buffer(bytes)
	file.flush()
	ok = ok and file.get_error() == OK and file.get_length() == bytes.size()
	file.close()
	if not ok:
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(bak) and DirAccess.remove_absolute(bak) != OK:
			DirAccess.remove_absolute(tmp)
			return false
		if DirAccess.rename_absolute(path, bak) != OK:
			DirAccess.remove_absolute(tmp)
			return false
	if DirAccess.rename_absolute(tmp, path) != OK:
		if not FileAccess.file_exists(path) and FileAccess.file_exists(bak):
			DirAccess.rename_absolute(bak, path)
		DirAccess.remove_absolute(tmp)
		return false
	if FileAccess.file_exists(bak):
		DirAccess.remove_absolute(bak)
	return true


static func erase(path: String) -> bool:
	# An old backup must not reappear as a game the player just removed.
	for name: String in [path + ".BAK", path]:
		if FileAccess.file_exists(name) and DirAccess.remove_absolute(name) != OK:
			return false
	return true
