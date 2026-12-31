# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
class_name HostAudio
extends RefCounted
## The sound of a game being played (HOST-02): the AdLib register writes and
## PC speaker changes the machine made, each with its machine time, turned
## into samples at the OPL's own rate. The OPL is d2opl (NATIVE-01); the
## speaker is a square wave at the timer's frequency. Samples are made on the
## screen side as the audio output asks for them; an event is applied when
## the audio clock reaches its time, so the sound follows the game a fixed
## latency behind. Not the oracle's measure of sound (AUDIO units); a way to
## hear the game.
## AUDIO-06: music and effects have their own volume (the settings' 0-100,
## here 0-1). The speaker is effects. On the AdLib, id's sound effects play
## on channel 0 and the music on the others. The native block mixer scales
## them independently without restarting a voice when its volume changes.

const RATE: int = 49716
const PIT_HZ: float = 1193182.0

var opl: Object = null
var events: Array = []        # [seconds, kind (0 opl, 1 speaker), a, b], in time order
var _next: int = 0
var t: float = 0.0            # the audio clock, seconds of machine time
var _spk_freq: float = 0.0
var _spk_phase: float = 0.0
var opl_volume: float = 0.6
var speaker_volume: float = 0.2
var writes_applied: int = 0
var music_volume: float = 1.0
var effects_volume: float = 1.0
var opl_fx: Object = null    # older, sample-only builds of the extension
var block_mixer: bool = false
var _commands := PackedByteArray()
var _frame: int = -1
var _sfx_advance: float = 0.0
## AUDIO-06: Keen 4-6's AdLib effects under Keen 1-3 ([seconds, register, value], in time order): a track of
## their own, since an effect is written ahead and a new one cuts the rest of the one sounding.
var sfx: Array = []
var _sfx_next: int = 0
var _sfx_ready: bool = false
## AUDIO-06, the tracks: Keen 4-5's music under Keen 1-3, played as it goes (Galaxy's 560 Hz, looping); a
## change waits for its time ([seconds, chunk] queued; an empty chunk: silence).
var _mus: PackedByteArray = PackedByteArray()
var _mus_pos: int = 0
var _mus_end: int = 0
var _mus_due: float = 0.0
var _mus_queue: Array = []


func _init() -> void:
	if ClassDB.class_exists("D2Opl"):
		opl = ClassDB.instantiate("D2Opl")
		block_mixer = opl.has_method("render_block") and not OS.has_feature("double")


## The volumes (0-1), set before the first event.
func configure(music: float, effects: float) -> void:
	music_volume = clampf(music, 0.0, 1.0)
	effects_volume = clampf(effects, 0.0, 1.0)
	if not block_mixer and music_volume != effects_volume and opl != null and opl_fx == null:
		opl_fx = ClassDB.instantiate("D2Opl")


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if is_instance_valid(opl):
			opl.free()
		if is_instance_valid(opl_fx):
			opl_fx.free()


func close() -> void:
	if opl != null:
		opl.free()
		opl = null
	if opl_fx != null:
		opl_fx.free()
		opl_fx = null


## Channel 0's registers: its frequency, key-on and feedback, and its two
## operators' (slots 0 and 3).
static func is_effects_register(reg: int) -> bool:
	if reg == 0xA0 or reg == 0xB0 or reg == 0xC0:
		return true
	for base: int in [0x20, 0x40, 0x60, 0x80, 0xE0]:
		if reg == base or reg == base + 3:
			return true
	return false


## The registers all channels share (test, waveform enable, CSM/note select, rhythm).
static func is_shared_register(reg: int) -> bool:
	return reg == 0x01 or reg == 0x04 or reg == 0x08 or reg == 0xBD


func _opl_write(reg: int, value: int) -> void:
	if opl == null:
		return
	if _frame >= 0 and block_mixer:
		_commands.append(_frame & 255)
		_commands.append(_frame >> 8)
		_commands.append(reg)
		_commands.append(value)
	elif opl_fx == null:
		opl.write(reg, value)
	elif is_shared_register(reg):
		opl.write(reg, value)
		opl_fx.write(reg, value)
	elif is_effects_register(reg):
		opl_fx.write(reg, value)
	else:
		opl.write(reg, value)


func push_opl(at: float, reg: int, value: int) -> void:
	events.append([at, 0, reg, value])


## Keep complete effects on the audio thread. An interruption replaces a phrase at the
## exact time it reaches the mixer, never when the game happens to queue the next one.
func play_sfx(at: float, writes: Array) -> void:
	if not _sfx_ready:
		push_opl(at, 0x01, 0x20)
		push_opl(at, 0xBD, 0)
		_sfx_ready = true
	events.append([at, 2, writes])


## Galaxy and Dreams have already sent the instrument. The first timer interrupt
## supplies the exact start and PIT interval. Their final tick also releases the key.
func play_notes(at: float, chunk: PackedByteArray, period: float) -> void:
	if chunk.size() <= 23 or period <= 0:
		return
	var block: int = ((chunk[22] & 7) << 2) | 0x20
	var n: int = mini(chunk.decode_u32(0), chunk.size() - 23)
	var writes: Array = []
	for i: int in range(n):
		var when: float = at + i * period
		if chunk[23 + i] != 0:
			writes.append([when, 0xA0, chunk[23 + i]])
			writes.append([when, 0xB0, block])
		if chunk[23 + i] == 0 or i == n - 1:
			writes.append([when, 0xB0, 0])
	events.append([at, 2, writes])


## AUDIO-06: a track from `at` (an empty chunk stops the music).
func play_music(at: float, chunk: PackedByteArray) -> void:
	_mus_queue.append([at, chunk])


func _apply_music(to: float) -> void:
	while not _mus_queue.is_empty() and float(_mus_queue[0][0]) <= to:
		var q: Array = _mus_queue.pop_front()
		for ch: int in range(1, 9):
			_opl_write(0xB0 + ch, 0)    # the one before let go (channels 1-8: music's; 0 is the effects')
		_mus = q[1]
		_mus_pos = 2
		_mus_end = mini(2 + (_mus.decode_u16(0) if _mus.size() >= 2 else 0), _mus.size())
		_mus_due = float(q[0])
		if not _sfx_ready:
			_opl_write(0x01, 0x20)
			_opl_write(0xBD, 0)
			_sfx_ready = true
	if _mus_end <= 6:
		return
	var immediate: int = 0
	while _mus_due <= to:
		if _mus_pos + 4 > _mus_end:
			_mus_pos = 2
		var delay: int = _mus.decode_u16(_mus_pos + 2)
		_opl_write(_mus[_mus_pos], _mus[_mus_pos + 1])
		_mus_pos += 4
		_mus_due += float(delay) / GalaxySounds.MUSIC_RATE
		immediate = immediate + 1 if delay == 0 else 0
		if immediate >= (_mus_end - 2) / 4:
			_mus_end = 0    # corrupt track with no delay anywhere
			break


func _apply_sfx(to: float) -> void:
	while _sfx_next < sfx.size() and float(sfx[_sfx_next][0]) <= to:
		var e: Array = sfx[_sfx_next]
		_sfx_next += 1
		_opl_write(e[1], e[2])


## count: the speaker's timer divisor, 0 for off.
func push_speaker(at: float, count: int) -> void:
	events.append([at, 1, count, 0])


func _due(at: float) -> void:
	while _next < events.size() and float(events[_next][0]) <= at:
		var e: Array = events[_next]
		_next += 1
		match e[1]:
			0:
				if e[2] == 0xB0:    # explicit stop, new instrument, or chip reset
					sfx = []
					_sfx_next = 0
				_opl_write(e[2], e[3])
				writes_applied += 1
			1:
				_spk_freq = PIT_HZ / float(e[2]) if e[2] > 0 else 0.0
			2:
				sfx = e[2]
				_sfx_next = 0
				_sfx_advance = 0.0
	if _mus_end > 6 or not _mus_queue.is_empty():
		_apply_music(at)


func skip_to(to: float) -> void:
	t = maxf(t, to)
	_due(t)
	_apply_sfx(t + _sfx_advance)


## A stalled simulation cannot supply new commands. Keep playing an effect whose
## notes we already have, without advancing the game or consuming future commands.
func render(n: int, hold: bool = false) -> PackedVector2Array:
	var out := PackedVector2Array()
	if n > 65536:
		while n > 0:
			out.append_array(render(mini(n, 65536), hold))
			n -= 65536
		return out
	if not block_mixer:
		out.resize(n)
	_commands.clear()
	var speaker: Array = []
	var i: int = 0
	while i < n:
		_frame = i
		var now: float = t + float(i) / RATE
		var next: float = t + float(n) / RATE
		if not hold:
			_due(now)
			if _next < events.size():
				next = minf(next, events[_next][0])
			if not _mus_queue.is_empty():
				next = minf(next, _mus_queue[0][0])
			if _mus_end > 6:
				next = minf(next, _mus_due)
		_apply_sfx(now + _sfx_advance)
		if _sfx_next < sfx.size():
			next = minf(next, float(sfx[_sfx_next][0]) - _sfx_advance)
		var end: int = clampi(ceili((next - t) * RATE), i + 1, n)
		if _spk_freq > 0.0:
			speaker.append([i, end, _spk_freq])
		if not block_mixer and opl != null:
			for k: int in range(i, end):
				var s: float = float(opl.sample()) * music_volume
				if opl_fx != null:
					s += float(opl_fx.sample()) * effects_volume
				s *= opl_volume / 32768.0
				out[k] = Vector2(s, s)
		i = end
	_frame = -1
	if block_mixer and n > 0:
		out = opl.render_block(_commands, n, roundi(opl_volume * music_volume * 1e6), roundi(opl_volume * effects_volume * 1e6))
	for span: Array in speaker:
		var step: float = span[2] / RATE
		var v: float = speaker_volume * effects_volume
		for k: int in range(span[0], span[1]):
			_spk_phase = fmod(_spk_phase + step, 1.0)
			out[k] += Vector2.ONE * (v if _spk_phase < 0.5 else -v)
	if hold:
		_sfx_advance += float(n) / RATE
	else:
		t += float(n) / RATE
	if _next > 4096:
		events = events.slice(_next)
		_next = 0
	return out
