# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
extends RefCounted
## Maker's tool symbols. A dot is transparent, a digit is an EGA colour.
## Draw once per UI scale so a button never resamples a fractional pixel.

const ART: Dictionary = {
	"paint": [
		"........ff.",
		".......fee6",
		"......fee6.",
		".....fee6..",
		"....fee6...",
		"...fff6....",
		"..bff7.....",
		".bbb7......",
		".b33.......",
		"333........",
		"..........."],
	"pick": [
		"ffffff.....",
		"f9999f.....",
		"f9999f.....",
		"f99bbbbbbb.",
		"f99b.....b.",
		"fffb..a..b.",
		"...b.aaa.b.",
		"...b..a..b.",
		"...b.....b.",
		"...bbbbbbb.",
		"..........."],
	"erase": [
		"...........",
		"......ff...",
		".....fddf..",
		"....fddddf.",
		"...fdddd5..",
		"..fffdd5...",
		".ff7ff5....",
		".f7775.....",
		"..775......",
		"...5..ccc..",
		"..........."],
	"rect": [
		"fff.....fff",
		"f.........f",
		"f.bbbbbbb.f",
		"..b33333b..",
		"..b33333b..",
		"..b33333b..",
		"..b33333b..",
		"..b33333b..",
		"f.bbbbbbb.f",
		"f.........f",
		"fff.....fff"],
	"link": [
		"......dddd.",
		".....dd..dd",
		"....dd...dd",
		"....d..f.dd",
		"......ffdd.",
		".....ffdd..",
		".bb.ff.....",
		"bb.ff.b....",
		"bb...bb....",
		"bb..bb.....",
		".bbbb......"],
	"start": [
		".ff........",
		".ffeee.....",
		".ffeeeeeee.",
		".ffeeeee6..",
		".ffeee6....",
		".ffe6......",
		".ff........",
		".ff........",
		".ff........",
		"7777.......",
		"..........."],
	"pan": [
		".....b.....",
		"....bbb....",
		"...bbbbb...",
		"..b..f..b..",
		".bb..f..bb.",
		"bbbfffffbbb",
		".bb..f..bb.",
		"..b..f..b..",
		"...bbbbb...",
		"....bbb....",
		".....b....."],
	"undo": [
		"...b.......",
		"..bb.......",
		".bbb.......",
		"bbbbbbbb...",
		".bbbbbbbb..",
		"..bb...bbb.",
		"...b....bb.",
		"........bb.",
		".......bb..",
		"......b....",
		"..........."],
	"play": [
		".aa........",
		".aaaa......",
		".aaaaaa....",
		".aaaaaaaa..",
		".aaaaaaaaa.",
		".aaaaaaaaaa",
		".aaaaaaaaa.",
		".aaaaaaaa..",
		".aaaaaa....",
		".aaaa......",
		".aa........"],
	"parts": [
		"eeeee.bbbbb",
		"eeee6.bbbb3",
		"eeee6.bbbb3",
		"eeee6.bbbb3",
		"66666.33333",
		"...........",
		"ddddd.aaaaa",
		"dddd5.aaaa2",
		"dddd5.aaaa2",
		"dddd5.aaaa2",
		"55555.22222"],
}


static func build(scale: int) -> Dictionary:
	var result: Dictionary = {}
	for key: String in ART:
		var img: Image = Image.create(11, 11, false, Image.FORMAT_RGBA8)
		for y: int in range(11):
			for x: int in range(11):
				var pixel: String = ART[key][y][x]
				if pixel != ".":
					img.set_pixel(x, y, MegaTheme.ega(pixel.hex_to_int()))
		img.resize(11 * scale, 11 * scale, Image.INTERPOLATE_NEAREST)
		result[key] = ImageTexture.create_from_image(img)
		if key == "undo":
			img.flip_x()
			result.redo = ImageTexture.create_from_image(img)
	return result
