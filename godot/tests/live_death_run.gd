# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
extends Node
## AUDIO-09. Run Keen 4 into a hazard with live audio. Hold the engine for
## 450 ms during the effect, and count both output samples and device skips.
## Requires a window and an audio device. Use --game_data=<folder>.

var t := T.new()


class DeathHost extends GameHost:
	var target := PackedByteArray()
	var triggered: bool = false
	var first_sample: int = -1
	var last_sample: int = -1
	var output_count: int = 0
	var edge_frames: int = 0
	var skips_at_start: int = 0
	var skips_at_end: int = 0
	var expected: int = 0
	var stall_at: float = -1.0
	var recorded := PackedVector2Array()

	func _pace() -> void:
		if not triggered:
			for command: Array in _opl_local:
				if command[1] == -3 and command[2] == target:
					triggered = true
					stall_at = vm.seconds() + 0.10
					expected = roundi((target.decode_u32(0) - 1) * float(command[3]) * HostAudio.RATE)
					break
		elif stall_at > 0.0 and vm.seconds() >= stall_at:
			stall_at = -1.0
			OS.delay_msec(450)
		super()

	func _push_samples(samples: PackedVector2Array) -> void:
		super(samples)
		output_count += samples.size()
		if first_sample < 0 and not audio.sfx.is_empty() and audio.sfx.size() >= target.decode_u32(0) and triggered:
			first_sample = output_count - samples.size()
			edge_frames = samples.size()
			skips_at_start = _playback.get_skips()
		if first_sample >= 0 and last_sample < 0:
			recorded.append_array(samples)
			if audio._sfx_next >= audio.sfx.size():
				skips_at_end = _playback.get_skips()
				last_sample = output_count
				edge_frames += samples.size()


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var folder: String = T.options().get("game_data", OS.get_user_data_dir().path_join("games")).path_join("keen4")
	var bank := GalaxySounds.new()
	bank.load({"keen4": folder})
	var host := DeathHost.new()
	host.target = bank.sound_for("KEENDIESND")
	if host.target.size() <= 23:
		host.free()
		t.blocked("Need Keen 4 game files")
		t.finish(get_tree())
		return
	var cfg: String = OS.get_temp_dir().path_join("mr_audio09_%d_%d.cfg" % [OS.get_process_id(), Time.get_ticks_usec()])
	host.settings_path = cfg
	host.saves_dir = cfg.get_basename()
	var settings := Settings.new(cfg)
	settings.set_value("music_volume", 0, "keen4")
	settings.save()
	add_child(host)
	if not host.start({"id": "keen4", "title": "Keen 4", "play_level": 2, "folder": folder}):
		t.blocked(host.error)
		t.finish(get_tree())
		return
	var end: int = Time.get_ticks_msec() + 35000
	var moving: bool = false
	while Time.get_ticks_msec() < end and host.thread != null and host.last_sample < 0:
		if host.paused:
			host.set_paused(false)
		if not moving and host.controls_live():
			host.send_key(0x4B, true)
			moving = true
		await get_tree().process_frame
	t.ok("episode functions were registered at startup", host.engine is GalKeen4 and (host.engine as GalKeen4).ck_functionTable.has("CK4_KeenSwim"))
	host.stop()
	while host.thread != null:
		await get_tree().process_frame
	var n: int = host.last_sample - host.first_sample
	var skips: int = host.skips_at_end - host.skips_at_start
	print("Live death on ", OS.get_name(), ": notes span ", host.expected, " frames, captured ", n, ", skips ", skips)
	t.ok("Keen ran left into a hazard and the engine stalled during the effect", host.triggered and host.stall_at < 0)
	t.ok("device did not underrun", host.first_sample >= 0 and skips == 0)
	# Only the two blocks that contain the first and final writes are
	# uncertain. A fixed 200 ms allowance could mask an audible slowdown.
	print("First and last blocks contain ", host.edge_frames, " frames in total")
	t.ok("the hold did not stretch or truncate playback", n >= host.expected and n <= host.expected + host.edge_frames)
	var peak: float = 0.0
	for v: Vector2 in host.recorded:
		peak = maxf(peak, absf(v.x))
	t.ok("the output contained audio", peak > 0.01)
	var path: String = T.options().get("wav", "user://death.wav" if OS.has_feature("android") else "")
	if path != "" and n > 0:
		var pcm := PackedByteArray()
		pcm.resize(n * 2)
		for i: int in range(n):
			pcm.encode_s16(2 * i, clampi(roundi(host.recorded[i].x * 32767), -32768, 32767))
		var wave := AudioStreamWAV.new()
		wave.format = AudioStreamWAV.FORMAT_16_BITS
		wave.mix_rate = HostAudio.RATE
		wave.data = pcm
		wave.save_to_wav(path)
	host.queue_free()
	DirAccess.remove_absolute(cfg)
	var saves := cfg.get_basename().path_join("keen4")
	if DirAccess.dir_exists_absolute(saves):
		for file: String in DirAccess.get_files_at(saves):
			DirAccess.remove_absolute(saves.path_join(file))
		DirAccess.remove_absolute(saves)
	if DirAccess.dir_exists_absolute(cfg.get_basename()):
		DirAccess.remove_absolute(cfg.get_basename())
	await get_tree().create_timer(0.15).timeout
	t.finish(get_tree())
