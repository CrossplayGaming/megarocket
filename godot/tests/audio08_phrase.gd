# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
extends SceneTree
## The DOS timers continue to decide when a sound starts or can be interrupted.
## A known phrase must keep its pitch and duration across stalls in the host.
var t := T.new()
const RATE := HostAudio.RATE
const PERIOD := float(GalIO.SD_SOUND_PART_RATE_BASE / 560 * 4) / DosMachine.PIT_HZ


func _init() -> void:
	var root_dir: String = T.options().get("game_data", "")
	var bank := GalaxySounds.new()
	bank.load({"keen4": root_dir.path_join("keen4"), "keen5": root_dir.path_join("keen5")})
	if not bank.available() or not ClassDB.class_exists("D2Opl"):
		t.blocked("Need Galaxy data and the OPL mixer")
		t.finish(self)
		return
	for sound: String in ["KEENDIESND", "KEENJUMPSND", "KEENFIRESND", "GOTITEMSND", "LVLDONESND"]:
		var chunk: PackedByteArray = bank.sound_for(sound)
		if not t.ok(sound + " is available", chunk.size() > 23):
			continue
		var n: int = ceili((chunk.decode_u32(0) * PERIOD + 0.15) * RATE)
		var a: HostAudio = _phrase(chunk)
		t.ok("the native block mixer is in use", a.block_mixer)
		var want: PackedVector2Array = a.render(n)
		a.close()
		var ref: HostAudio = _phrase(chunk)
		ref.block_mixer = false
		t.ok(sound + " block mixer matches single-chip samples", ref.render(n) == want)
		ref.close()
		for ms: int in [45, 450, 1150]:
			a = _phrase(chunk)
			var first: int = 654
			var held: int = mini(ms * RATE / 1000, n - first)
			var got := a.render(first)
			got.append_array(a.render(held, true))
			got.append_array(a.render(n - first - held))
			t.ok("%s same PCM even with a %d ms gap" % [sound, ms], got == want)
			t.ok("the game clock did not jump", absf(a.t - float(n - held) / RATE) < 1e-8)
			a.close()
		if sound == "KEENDIESND":
			for engine: String in ["Galaxy", "Galaxy + music", "Dreams"]:
				var reference := _timer(engine, chunk, false)
				var scheduled := _timer(engine, chunk, true)
				t.ok(engine + " timer service and phrase output agree", reference == scheduled)
			_bench(chunk)
			var path: String = T.options().get("wav", "")
			if path != "":
				var pcm := PackedByteArray()
				pcm.resize(n * 2)
				for i: int in range(n):
					pcm.encode_s16(2 * i, roundi(want[i].x * 32767))
				var wave := AudioStreamWAV.new()
				wave.format = AudioStreamWAV.FORMAT_16_BITS
				wave.mix_rate = RATE
				wave.data = pcm
				wave.save_to_wav(path)
	var chunk: PackedByteArray = bank.sound_for("KEENDIESND")
	var a := _phrase(chunk)
	a.render(500)
	a.push_opl(a.t, 0xB0, 0)
	a.render(256)
	t.ok("an explicit stop cancels all remaining notes", a.sfx.is_empty())
	a.close()
	var b := _phrase(chunk)
	b.render(500)
	b.configure(0.2, 0.0)
	var muted := b.render(2048)
	var quiet: bool = true
	for frame: Vector2 in muted:
		if frame != Vector2.ZERO:
			quiet = false
	t.ok("live effects mute leaves no sustained voice", quiet)
	b.close()
	t.finish(self)


func _phrase(chunk: PackedByteArray) -> HostAudio:
	var a := HostAudio.new()
	a.push_opl(0.0, 1, 32)
	for w: Array in GalaxySounds.writes(chunk, 0.0):
		if w[0] == 0.0:
			a.push_opl(w[0], w[1], w[2])
	a.play_notes(0.001, chunk, PERIOD)
	return a


func _bench(chunk: PackedByteArray) -> void:
	for blocks: bool in [false, true]:
		var a := _phrase(chunk)
		a.block_mixer = blocks
		var start: int = Time.get_ticks_usec()
		for i: int in range(3):
			a.play_notes(a.t, chunk, PERIOD)
			for j: int in range(200):
				a.render(249)
		print("Mixer: blocks=%s, 149400 frames in %.2f ms" % [blocks, (Time.get_ticks_usec() - start) / 1000.0])
		a.close()


## Use each game's own PIT divisor, register setup, ISR and note service
## as an independent reference for migrating that phrase to the audio thread.
func _timer(which: String, chunk: PackedByteArray, scheduled: bool) -> PackedVector2Array:
	var vm := DosMachine.new()
	var mixer := HostAudio.new()
	var dreams: bool = which == "Dreams"
	var g: Variant = DrmIO.new() if dreams else GalIO.new()
	g.vm = vm
	mixer.push_opl(0.0, 1, 32)
	g.sd_alOutHook = func(reg: int, value: int) -> void:
		mixer.push_opl(vm.seconds(), reg, value)
	if scheduled:
		g.sd_phrase_hook = func(data: PackedByteArray, ticks: int) -> void:
			mixer.play_notes(vm.seconds(), data, float(ticks) / DosMachine.PIT_HZ)
	if dreams:
		g.SoundMode = DrmIO.sdm_AdLib
		g.SDL_SetIntsPerSec(140)
		g.SDL_ALPlaySound(chunk)
	else:
		g.sd_soundMode = GalIO.sdm_AdLib
		g.sd_musicMode = GalIO.smm_AdLib if which == "Galaxy + music" else GalIO.smm_Off
		g.SD_SetTimerSpeed()
		g.SD_AL_PlaySound(chunk)
	for i: int in range(chunk.decode_u32(0) * (4 if which == "Galaxy + music" else 1)):
		vm.now += vm.pit0_reload * DosMachine.UNIT
		g.SDL_t0Service()
	var pcm := mixer.render(ceili((vm.seconds() + 0.1) * RATE))
	mixer.close()
	return pcm
