# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
extends SceneTree
## AUDIO-09. Run Keen 4 into a hazard with live audio. Hold the engine for
## 450 ms during the effect, and count both output samples and device skips.
## Requires a window and an audio device. Use --game_data=<folder>.


func _init() -> void:
	root.add_child.call_deferred(preload("res://tests/live_death_run.gd").new())
