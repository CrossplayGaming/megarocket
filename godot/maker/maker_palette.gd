# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
class_name MakerPalette
extends Control
## The parts palette (V15-02): one category of MakerParts at a time (ground, slopes, platforms, poles,
## hazards, doors and gems, items, creatures, moving platforms, the exit, scenery, background), its tiles
## the game's own in a grid, or its creatures and items as named boxes; the part being placed framed. A
## click chooses one; the screen steps through the parts and categories for the pad and keys. Sits in a
## ScrollContainer: its height is the grid's.

signal chosen(plane: int, value: int)

const COLUMNS: int = 6
var tiles: MakerTiles = null
var parts: MakerParts = null
## The category shown (an index into parts.categories) and the part chosen in it (an index into its values)
var category: int = 0
var index: int = 0
var zoom: int = 2
var _last: Dictionary = {}
var _tap: int = -1
var _hover: int = -1


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_exited.connect(_set_hover.bind(-1))


func _ready() -> void:
	var sc: ScrollContainer = get_parent() as ScrollContainer
	if sc != null:
		sc.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: queue_redraw())


## Keeps the chosen part in sight in the ScrollContainer.
func show_chosen() -> void:
	var sc: ScrollContainer = get_parent() as ScrollContainer
	if sc == null:
		return
	var r: Rect2 = rect_of(index)
	if r.position.y < sc.scroll_vertical:
		sc.scroll_vertical = int(r.position.y)
	elif r.end.y > sc.scroll_vertical + sc.size.y:
		sc.scroll_vertical = int(r.end.y - sc.size.y)
	queue_redraw()


func setup(t: MakerTiles, p: MakerParts) -> void:
	tiles = t
	parts = p
	_last.clear()
	category = 0
	index = 0
	_resize()


func current() -> Dictionary:
	if parts == null or parts.categories.is_empty():
		return {}
	return parts.categories[category]


## The part chosen: [plane, value] (empty without parts).
func part(at: int = index) -> Array:
	var c: Dictionary = current()
	if c.is_empty() or (c.values as PackedInt32Array).is_empty():
		return []
	var v: int = int(c.values[clampi(at, 0, c.values.size() - 1)])
	return [MakerObjects.PLANE, -1 - v] if v < 0 else [int(c.plane), v]


func part_name(at: int = index) -> String:
	var c: Dictionary = current()
	var p: Array = part(at)
	if p.is_empty():
		return ""
	if int(p[0]) == MakerObjects.PLANE and objects != null and p[1] < objects.objects.size():
		var o: Dictionary = objects.objects[p[1]]
		if o.has("slope"):
			return "Ramp %s, %s" % ["up" if float(slope_rise.call(int(o.slope))) < 0.0 else "down",
				"steep" if absf(float(slope_rise.call(int(o.slope)))) >= 0.75 else "gentle"]
		if o.has("terrain"):
			return "Ground style %d" % (int(o.terrain) + 1)
		if o.has("backdrop"):
			return "Background pattern"
		if o.has("stretch"):
			return "%s, stretches %s" % [o.use, "across" if o.stretch == "h" else "up and down"]
		return "%s, %dx%d" % [o.use, o.size.x, o.size.y]
	return str(c.names.get(p[1], "%s tile %d" % [c.name, p[1]]))


## MAKER-04: the kit the objects category shows (set by the screen)
var objects: MakerObjects = null
## MAKER-09: a ramp family's rise (rows per cell, - up), for its name (set by the screen)
var slope_rise: Callable = func(_i: int) -> float: return 0.0


func _objects() -> bool:
	return bool(current().get("objects", false))


## Columns: a category holding objects gives every picture room (half as many, twice the size)
func _cols() -> int:
	return COLUMNS / 2 if _objects() else COLUMNS


func _named() -> bool:
	return not (current().get("names", {}) as Dictionary).is_empty()


func _cell() -> float:
	return (16.0 * zoom + 4.0) * (2.0 if _objects() else 1.0)


func _row_h() -> float:
	return maxf(36.0, get_theme_default_font_size() * 2.2)


func _resize() -> void:
	_hover = -1
	_tap = -1
	var c: Dictionary = current()
	var n: int = (c.get("values", PackedInt32Array()) as PackedInt32Array).size()
	if _named():
		custom_minimum_size = Vector2(COLUMNS * _cell(), n * _row_h())
	else:
		custom_minimum_size = Vector2(_cols() * _cell(), ceili(float(n) / _cols()) * _cell())
	# The scroll range is only updated when its container has resized the grid.
	show_chosen.call_deferred()
	queue_redraw()


## Shows category `i` (wrapping round), its first part chosen.
func show_category(i: int, remember: bool = false) -> void:
	if parts == null or parts.categories.is_empty():
		return
	_last[category] = index
	category = posmod(i, parts.categories.size())
	index = int(_last.get(category, 0)) if remember else 0
	_resize()
	_emit()


## Chooses the part `d` steps on in the category (wrapping round).
func step(d: int) -> void:
	var c: Dictionary = current()
	if c.is_empty():
		return
	index = posmod(index + d, maxi(1, (c.values as PackedInt32Array).size()))
	queue_redraw()
	_emit()


## Shows the category holding `value` on `plane` with it chosen; false if no category has it.
func select_value(plane: int, value: int) -> bool:
	if parts == null:
		return false
	for i: int in range(parts.categories.size()):
		var c: Dictionary = parts.categories[i]
		if int(c.plane) == plane or plane == MakerObjects.PLANE:
			var at: int = (c.values as PackedInt32Array).find(-1 - value if plane == MakerObjects.PLANE else value)
			if at >= 0:
				_last[category] = index
				category = i
				index = at
				_resize()
				return true
	return false


func _emit() -> void:
	var p: Array = part()
	if not p.is_empty():
		chosen.emit(p[0], p[1])


## The rectangle of part `i` in the palette.
func rect_of(i: int) -> Rect2:
	if _named():
		return Rect2(Vector2(0, i * _row_h()), Vector2(size.x, _row_h()))
	var t: float = _cell()
	return Rect2(Vector2(i % _cols(), i / _cols()) * t, Vector2(t, t))


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), MegaTheme.ega(0))
	var c: Dictionary = current()
	if c.is_empty() or tiles == null:
		return
	var values: PackedInt32Array = c.values
	var font: Font = get_theme_default_font()
	var fs: int = get_theme_default_font_size()
	# only the parts in sight (a background holds two thousand tiles)
	var seen: Rect2 = Rect2(Vector2.ZERO, size)
	var sc: ScrollContainer = get_parent() as ScrollContainer
	if sc != null:
		seen = Rect2(Vector2(0, sc.scroll_vertical), sc.size)
	var cols: int = 1 if _named() else _cols()
	var h: float = _row_h() if _named() else _cell()
	var first: int = maxi(0, floori(seen.position.y / h) * cols)
	var last: int = mini(values.size(), ceili(seen.end.y / h) * cols)
	for i: int in range(first, last):
		var r: Rect2 = rect_of(i)
		if i == index:
			draw_rect(r, Color8(38, 38, 75))
		if _named():
			var colour: Color = MegaTheme.ega(12) if c.name == MakerParts.ENEMIES else MegaTheme.ega(10)
			var box: Rect2 = Rect2(r.position + Vector2(2, 2), Vector2(r.size.y - 4, r.size.y - 4))
			draw_rect(box, colour, false, 1.0)
			var label: String = str(c.names.get(values[i], str(values[i])))
			var tex: Texture2D = tiles.marker_texture(values[i])
			if tex != null:
				# the game's own sprite, fitted to the box
				var fit: float = minf(box.size.x / tex.get_width(), box.size.y / tex.get_height())
				var s: Vector2 = tex.get_size() * fit
				draw_texture_rect(tex, Rect2(box.get_center() - s / 2.0, s), false)
			else:
				draw_string(font, box.get_center() + Vector2(-fs * 0.5, fs * 0.35), label.substr(0, 2), HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, fs - 2), colour)
			draw_string(font, Vector2(box.end.x + 6, r.position.y + r.size.y * 0.5 + fs * 0.35), label, HORIZONTAL_ALIGNMENT_LEFT, size.x - box.end.x - 8, fs, MegaTheme.ega(15))
		elif values[i] < 0:
			if objects != null and -1 - values[i] < objects.objects.size():
				var tex: Texture2D = tiles.object_texture(objects.objects[-1 - values[i]])
				var box: Rect2 = r.grow(-4)
				# the object's picture fitted to its cell, never stretched, whole-pixel steps where it fits
				var fit: float = minf(box.size.x / tex.get_width(), box.size.y / tex.get_height())
				if fit >= 1.0:
					fit = floorf(fit)
				var s: Vector2 = tex.get_size() * fit
				draw_texture_rect(tex, Rect2(box.get_center() - s / 2.0, s), false)
		else:
			var tex: Texture2D = tiles.texture(int(c.plane), values[i])
			if tex != null:
				draw_texture_rect(tex, r.grow(-2), false)
		if i == index:
			draw_rect(r.grow(-1), MegaTheme.ega(14), false, 2.0)
		elif i == _hover:
			draw_rect(r.grow(-1), MegaTheme.ega(11), false, 2.0)


## Direct hit testing also on the last row, whose trailing cells may be empty.
func index_at(p: Vector2) -> int:
	if not Rect2(Vector2.ZERO, size).has_point(p):
		return -1
	var i: int = floori(p.y / _row_h())
	if not _named():
		var col: int = floori(p.x / _cell())
		if col >= _cols():
			return -1
		i = floori(p.y / _cell()) * _cols() + col
	return i if i < (current().get("values", PackedInt32Array()) as PackedInt32Array).size() else -1


func _set_hover(at: int) -> void:
	if _hover != at:
		_hover = at
		queue_redraw()


func _get_tooltip(at_position: Vector2) -> String:
	var at: int = index_at(at_position)
	return part_name(at) if at >= 0 else ""


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_set_hover(index_at(event.position))
	# A swipe through a long palette is not a selection. Let its container scroll.
	var b: InputEventMouseButton = event as InputEventMouseButton
	if b != null and b.button_index == MOUSE_BUTTON_LEFT:
		if b.pressed:
			_tap = index_at(b.position)
		else:
			if _tap >= 0 and _tap == index_at(b.position):
				index = _tap
				queue_redraw()
				_emit()
			_tap = -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_SCROLL_BEGIN:
		_tap = -1
