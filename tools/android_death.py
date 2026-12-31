# Copyright (C) 2026 the Megarocket contributors. GPL v2 or later. See LICENSE.md.
"""Run AUDIO-09 under the Android runtime on the disposable Megarocket AVD.

Uses its own package and a temporary project. The APK contains no Keen files.
The input files are transferred only to the probe's private emulator storage.
The recorded mixer output is saved under build/android/checks for listening.
"""
import io
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

import android_check as device
import common

PACKAGE = "org.megarocket.audiocheck"


def export_probe(project, apk):
    source = common.ROOT / "godot"
    for folder in ("bin", "branding", "data", "games", "maker", "render", "shell", "sim", "suite"):
        shutil.copytree(source / folder, project / folder, ignore=shutil.ignore_patterns("~*"))
    for script in ("t.gd", "live_death_run.gd"):
        shutil.copyfile(source / "tests" / script, project / script)
    scene = ('[gd_scene load_steps=2 format=3]\n'
             '[ext_resource type="Script" path="res://live_death_run.gd" id="1"]\n'
             '[node name="Probe" type="Node"]\nscript = ExtResource("1")\n')
    (project / "probe.tscn").write_text(scene, encoding="utf-8")
    for name, old, new in (("project.godot", "res://shell/main.tscn", "res://probe.tscn"),
                           ("export_presets.cfg", device.PACKAGE, PACKAGE)):
        original = (source / name).read_text(encoding="utf-8")
        if old not in original:
            raise ValueError(f"Unexpected {name}, cannot isolate probe")
        (project / name).write_text(original.replace(old, new), encoding="utf-8")
    godot = [device._kit(), "--headless", "--path", project]
    for args in (["--import"], ["--export-debug", "Android", apk]):
        subprocess.run([*godot, *args], check=True, timeout=300, stdout=subprocess.DEVNULL)


def run():
    device.OUTPUT.mkdir(parents=True, exist_ok=True)
    game = Path(common.config()["game_data"]) / "keen4"
    if not game.is_dir() or not device.ensure_emulator():
        print("COULD-NOT-RUN: need Keen 4 and the test AVD")
        return common.COULD_NOT_RUN
    with tempfile.TemporaryDirectory(prefix="mr_probe_") as tmp:
        apk = device.OUTPUT / "audio-check.apk"
        export_probe(Path(tmp), apk)
        device.adb("wait-for-device")
        if "Success" not in device.adb("install", "-r", str(apk)).stdout:
            return common.FAIL
        try:
            # Copy only the four engine inputs, even if the folder has saves.
            payload = io.BytesIO()
            with tarfile.open(mode="w", fileobj=payload, format=tarfile.USTAR_FORMAT) as archive:
                for name in ("AUDIO.CK4", "EGAGRAPH.CK4", "GAMEMAPS.CK4", "KEEN4E.EXE"):
                    archive.add(game / name, arcname="files/games/keen4/" + name)
            adb = [device.ADB, "-s", device.SERIAL]
            subprocess.run([*adb, "exec-in", "run-as", PACKAGE, "tar", "-xf", "-"],
                           input=payload.getvalue(), timeout=60, check=True)
            device.adb("logcat", "-c")
            device.adb("shell", "am", "start", "-W", "-n", PACKAGE + "/com.godot.game.GodotAppLauncher")
            log = device.wait_log("RESULT:", 60)
            print(log)
            if "RESULT: PASS" not in log or "SCRIPT ERROR" in log or "Live death on Android" not in log:
                return common.FAIL
            wav = subprocess.check_output([*adb, "exec-out", "run-as", PACKAGE, "cat", "files/death.wav"], timeout=30)
            if not wav.startswith(b"RIFF"):
                return common.FAIL
            (device.OUTPUT / "death.wav").write_bytes(wav)
            return common.PASS
        finally:
            device.adb("uninstall", PACKAGE)


if __name__ == "__main__":
    sys.exit(run())
