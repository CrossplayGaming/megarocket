# Copyright (C) 2026 the Megarocket contributors; adapted from the Sidescroller Recomps
# project (Copyright (C) 2026 its contributors), GPL v2 or later. See LICENSE.md.
"""The regression set: every check that has ever passed, run together.

  python tools/regress.py --fast        after every unit (no DOSBox runs)
  python tools/regress.py --full        at group boundaries
  python tools/regress.py <unit id>...  just those checks

A check returns PASS, FAIL or COULD-NOT-RUN. COULD-NOT-RUN (missing game files,
missing oracle recordings, a broken test script) is reported separately and
makes the whole run fail, because an unrun check proves nothing.
"""

import json
import subprocess
import sys
import time
from pathlib import Path

import common
import frames

NAMES = common.NAMES

# Games whose boot the oracle self-test records, one per engine.
BOOT_GAMES = ("keen1", "keen4", "kdreams")


def _oracle_pair(game, case):
    """Two recordings of the same case, made (or reused if present) as <game>_<case>_a / _b."""
    import oracle_decode
    import oracle_run
    root = common.config()["oracle_runs"]
    runs = []
    for suffix in ("a", "b"):
        name = f"{game}_{case}_{suffix}"
        if not (root / name / "frames" / "frames.json").exists():
            code, _ = oracle_run.run(game, case, run_name=name)
            if code != common.PASS:
                return code, None
            if oracle_decode.decode(name) != common.PASS:
                return common.FAIL, None
        runs.append(frames.Sequence(root / name / "frames"))
    return common.PASS, runs


def harn01a():
    """Two oracle runs of the same case give the same recorded length and the
    same ordered sequence of pictures held three refreshes or more."""
    worst = common.PASS
    for game in BOOT_GAMES:
        if not common.game_files(game):
            print(f"  {game}: COULD-NOT-RUN (no game files)")
            return common.COULD_NOT_RUN
        code, runs = _oracle_pair(game, "boot")
        if code != common.PASS:
            return code
        a, b = runs
        # The first and last pictures are cut by where the recording starts
        # and stops (a few refreshes either way), so their hold counts are
        # not the game's; they are left out of the comparison.
        # Pictures up four refreshes or more count (compare_frames.LONG_LIVED):
        # a picture caught for two refreshes in one run is caught for three
        # in the other, at the mercy of where refreshes fall, as the Duke
        # project found; Dreams' intro animation (two refreshes a frame)
        # showed exactly that on 2026-10-06.
        held_a = [a.digest(i) for i in range(1, len(a) - 1) if a.repeats(i) >= 4]
        held_b = [b.digest(i) for i in range(1, len(b) - 1) if b.repeats(i) >= 4]
        same = held_a == held_b
        length_ok = abs(a.raw_frames - b.raw_frames) <= 3
        unique = len(set(held_a))
        print(f"  {game}: {a.raw_frames}/{b.raw_frames} recorded, {len(held_a)}/{len(held_b)} held pictures "
              f"({unique} different): {'identical in order' if same else 'DIFFERENT'}; "
              f"length {'agrees' if length_ok else 'DIFFERS'}")
        # The comparison must be able to fail: plant one altered picture.
        tampered = list(held_b)
        if tampered:
            tampered[len(tampered) // 2] = "0" * 40
        noticed = held_a != tampered
        print(f"  {game}: planted one altered picture: {'noticed' if noticed else 'MISSED'}")
        if not (same and length_ok and noticed and unique >= 2):
            worst = common.FAIL
    return worst


# HARN-06a: each game's main-menu screen case (tools/cases/<game>/scr_menu.json), recorded twice
MENU_GAMES = ("keen1", "keen2", "keen3", "keen4", "keen5", "keen6", "kdreams", "kdreams193")


def harn06a():
    """Two key-fed recordings of each game's main-menu case (the title, the menu opened, held, Down twice,
    held) agree on every picture up four refreshes or more, in order (harn01a's rule, first and last left
    out); a planted altered picture is noticed. A run not yet recorded is recorded (tools/screen_case.py)."""
    import screen_case
    root = common.config()["oracle_runs"]
    worst = common.PASS
    for game in MENU_GAMES:
        if not common.game_files(game):
            print(f"  {game}: COULD-NOT-RUN (no game files)")
            return common.COULD_NOT_RUN
        for run in ("a", "b"):
            if not (root / screen_case.run_name(game, "scr_menu", run) / "frames" / "frames.json").exists():
                code = screen_case.record(game, "scr_menu", run)
                if code != common.PASS:
                    return code
        code, lines = screen_case.pair(game, "scr_menu")
        for line in lines:
            print("  " + line)
        worst = max(worst, code)
    return worst


def harn06():
    """The screen-case tool (tools/screen_case.py) fails on planted faults: in Keen 1's and Keen Dreams
    v1.93's menu cases, one settled picture of the port altered by a pixel and one settled picture of the
    original left out of the port are each reported, two swapped, a screen no key ends cut to one refresh
    (S4), and (v1.93's start screens) one text cell's colour, one character swapped for one the screen shows
    nowhere else (cells read by shape, J-38) and the text cursor moved."""
    import screen_case
    worst = common.PASS
    tag = screen_case.checkout_tag("harn06")
    for game in ("keen1", "kdreams193"):
        lines = []
        code = screen_case.check(game, "scr_menu", tag=tag, say=lines.append)
        print("  " + lines[0] if lines else f"  {game}: no report")
        if code != common.PASS:
            for line in lines[1:]:
                print("  " + line)
            return code
        worst = max(worst, screen_case.selftest(game, "scr_menu", tag=tag))
    return worst


def _screen_cases(games):
    """SCR-01's per-engine rows: every tools/cases/<game>/scr_*.json of the games, the port held against
    the original's recording by content (tools/screen_case.py check: S1-S5, masks, text screens)."""
    import screen_case
    return screen_case.check_games(games)


def scr01v():
    """Keen 1-3's screen cases (SCR-01V): 34 cases, every menu row, F-key window, prompt, the map's
    windows, high scores, game over, the attract loop, the exit screen and Keen 1's ending (about 45 s)."""
    return _screen_cases(("keen1", "keen2", "keen3"))


def scr01g():
    """Keen 4-6's screen cases (SCR-01G): the cards, Paddle War, the help screens, a game (map, status window,
    save, END GAME, high scores), the endings, game over, the quit screen. The endings and game over load saved
    games kept outside the project (python tools/galaxy_case_save.py rebuilds them)."""
    return _screen_cases(("keen4", "keen5", "keen6"))


def scr01d():
    """Keen Dreams' screen cases, v1.00 and v1.93 (SCR-01D): nine a release (the start screens and menu,
    the attract loop, the help texts, the options, the save slots and quitting, a game with the debug keys'
    windows, saving and loading, losing the game, the ending), each held against its recording (run a). v1.93's
    ending loads a saved game kept outside the project: rebuilt first if it is missing (tools/dreams_case_save.py)."""
    import dreams_case_save
    if not dreams_case_save.present():
        dreams_case_save.make(say=lambda line: print("  " + line))
    return _screen_cases(("kdreams", "kdreams193"))


def harn03a():
    """Godot writes a known pattern through FrameWriter; Python regenerates it and reads the store back."""
    import shutil
    import tempfile
    from pathlib import Path
    import gdtest
    import numpy as np

    def pattern(seed):
        out = bytearray(frames.FRAME_BYTES)
        x = seed
        for i in range(frames.FRAME_BYTES):
            x = (x * 1103515245 + 12345) & 0x7FFFFFFF
            out[i] = (x >> 16) & 0xFF
        return np.frombuffer(bytes(out), dtype=np.uint8).reshape(frames.HEIGHT, frames.WIDTH, 3)

    want_seeds = [1, 2, 3, 4, 5, 5, 6, 7, 8]
    want_kinds = ["P", "P", "I", "P", "P", "P", "P", "I", "P"]
    want_repeats = [1, 2, 1, 1, 2, 1, 1, 1, 1]
    want_starts = [0, 5]
    patterns = {seed: pattern(seed) for seed in set(want_seeds)}

    def read_back(folder):
        seq = frames.Sequence(folder)
        problems = []
        if len(seq) != len(want_seeds):
            return [f"entry count {len(seq)}, want {len(want_seeds)}"]
        for i, seed in enumerate(want_seeds):
            if not np.array_equal(seq.frame(i), patterns[seed]):
                problems.append(f"pixels of entry {i}")
            if seq.repeats(i) != want_repeats[i]:
                problems.append(f"repeat count of entry {i}")
        if seq.meta.get("kinds") != want_kinds:
            problems.append(f"kinds {seq.meta.get('kinds')}")
        if seq.meta.get("level_starts") != want_starts:
            problems.append(f"level starts {seq.meta.get('level_starts')}")
        if seq.raw_frames != 12:
            problems.append(f"raw frame count {seq.raw_frames}")
        return problems

    tmp = Path(tempfile.mkdtemp(prefix="harn03_"))
    try:
        code, _ = gdtest.run("harn03_frame_writer", [f"--out={tmp / 'clean'}"])
        if code != common.PASS:
            return code
        problems = read_back(tmp / "clean")
        print(f"  read back by Python: {'identical to the pattern' if not problems else problems}")
        if problems:
            return common.FAIL
        code, _ = gdtest.run("harn03_frame_writer", [f"--out={tmp / 'planted'}", "--plant=9"], quiet=True)
        if code != common.PASS:
            return common.COULD_NOT_RUN
        problems = read_back(tmp / "planted")
        noticed = problems == ["pixels of entry 6"]
        print(f"  planted one altered pixel: {'noticed, in that picture only' if noticed else 'WRONG: ' + str(problems)}")
        return common.PASS if noticed else common.FAIL
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


def harn04a():
    """The frame comparator's self-test on two decoded oracle runs of the same case."""
    import compare_frames
    root = common.config()["oracle_runs"]
    for run in ("keen1_boot_a", "keen1_boot_b"):
        if not (root / run / "frames" / "frames.json").exists():
            print(f"COULD-NOT-RUN: {run} is not decoded (python tools/regress.py HARN-01a makes it)")
            return common.COULD_NOT_RUN
    return compare_frames.selftest("keen1_boot_a", "keen1_boot_b")


def harn12a():
    import check_clean
    code = check_clean.selftest()
    if code != common.PASS:
        return code
    return check_clean.check()[0]


def native01():
    import subprocess
    import sys as _sys
    for args in (["tools/build_native.py"], ["tools/build_native.py", "--selftest"]):
        done = subprocess.run([_sys.executable, *args], cwd=str(common.ROOT), capture_output=True, text=True)
        print(done.stdout.rstrip())
        if done.returncode != 0:
            return done.returncode
    return common.PASS


def data01v():
    """The Vorticons loader over Keen 1-3, damaged copies refused by name, and
    the GDScript LZEXE unpacker agreeing with the Python one on every program."""
    import hashlib
    import gdtest
    import unlzexe
    code, out = gdtest.run("data01_vorticons", timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "digests" in line or "unpacked program" in line or "checks" in line:
            print("  " + line.strip())
    if code != common.PASS:
        return code
    for game in ("keen2", "keen3"):
        exe = [p for p in common.game_files(game) if p.suffix.upper() == ".EXE"][0]
        want = hashlib.sha1(unlzexe.unpack(exe.read_bytes())).hexdigest()[:12]
        if f"{game} unpacked program" not in out or want not in out:
            print(f"  {game}: the GDScript unpacker's image digest is not {want} (Python's)")
            return common.FAIL
    print("  unpacked programs: GDScript and Python agree")
    for victim in ("EGALATCH.CK1", "LEVEL01.CK1", "EGAHEAD.CK1", "SOUNDS.CK1", "EGASPRIT.CK1"):
        code, out = gdtest.run("data01_vorticons", [f"--plant={victim}"], timeout=300.0, quiet=True)
        if code != common.PASS:
            print(f"  planted damage in {victim}: NOT refused by name")
            return common.FAIL
    print("  planted damage in five file kinds: each refused by name")
    return common.PASS


def data01g():
    """The Galaxy loader over Keen 4-6 with omnispeak's metadata, and damaged copies refused by name."""
    import gdtest
    # Keen 6 is the user's v1.0 copy: its three version tables are read from
    # KEEN6C.EXE beside the data (DATA-01G6); the rest is omnispeak's keen6e14.
    code, out = gdtest.run("data01_galaxy", ["--games=keen4,keen5,keen6"], timeout=1800.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "digests" in line or "maps:" in line or "checks" in line:
            print("  " + line.strip())
    if code != common.PASS:
        return code
    for victim in ("EGAGRAPH.CK4", "GAMEMAPS.CK4", "AUDIO.CK4", "KEEN6C.EXE", "GAMEMAPS.CK6"):
        code, out = gdtest.run("data01_galaxy", [f"--plant={victim}"], timeout=600.0, quiet=True)
        if code != common.PASS:
            print(f"  planted damage in {victim}: NOT refused by name")
            for line in out.splitlines():
                if "FAIL" in line:
                    print("    " + line.strip())
            return common.FAIL
    print("  planted damage in five file kinds: each refused by name")
    return common.PASS


def data01d():
    """The Keen Dreams loader (PKLITE-unpacked executable, embedded headers) and damaged copies refused."""
    import gdtest
    code, out = gdtest.run("data01_dreams", timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "digests" in line or "maps:" in line or "checks" in line or "unpacked" in line:
            print("  " + line.strip())
    if code != common.PASS:
        return code
    for victim in ("EGAGRAPH.KDR", "GAMEMAPS.KDR", "AUDIO.KDR", "KDREAMS.EXE"):
        code, out = gdtest.run("data01_dreams", [f"--plant={victim}"], timeout=600.0, quiet=True)
        if code != common.PASS:
            print(f"  planted damage in {victim}: NOT refused by name")
            for line in out.splitlines():
                if "FAIL" in line:
                    print("    " + line.strip())
            return common.FAIL
    print("  planted damage in four file kinds: each refused by name")
    return common.PASS


def sim02():
    """The emulated EGA card against golden pictures worked out from the EGA specification, and
    compose() against a one-pixel-at-a-time reading over random states."""
    import gdtest
    code, out = gdtest.run("sim02_ega_card", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "differs" in line:
            print("  " + line.strip())
    return code


def data02():
    """Detection fixtures (fake Steam/GOG/loose/ZIP/read-only trees built from the development
    copies) and the finder's identification of every release, wrong file and CGA rename over them."""
    import gdtest
    code, out = gdtest.run("harn13_detect", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "real Steam" in line:
            print("  " + line.strip())
    return code


def _intro_refreshes(run_dir):
    """How many refreshes a Keen 1-3 recording holds from its first intro picture
    (the first with a few hundred lit pixels: the stars) to its end, and that picture's index."""
    import numpy as np
    seq = frames.Sequence(Path(run_dir) / "frames")
    reps = [seq.repeats(i) for i in range(len(seq))]
    for i in range(len(seq)):
        lit = int((np.frombuffer(seq.frame(i), np.uint8).reshape(200, 320, 3).max(axis=2) > 0).sum())
        if 100 < lit < 1000:
            return i, sum(reps[i:])
    return None, 0


def simv01():
    """The Vorticons port's Keen 1 boot (intro, title) against the oracle's 30 s recording:
    the same pictures in the same order, by the comparator's rules."""
    import gdtest
    import shutil
    cfg = common.config()
    oracle = Path(cfg["oracle_runs"]) / "keen1_boot_a"
    if not (oracle / "frames" / "frames.json").exists():
        print("  COULD-NOT-RUN: no decoded oracle run keen1_boot_a")
        return common.COULD_NOT_RUN
    intro, after = _intro_refreshes(oracle)
    if intro is None:
        print("  COULD-NOT-RUN: the recording's first intro picture was not found")
        return common.COULD_NOT_RUN
    out = Path(cfg["oracle_runs"]).parent / "port_runs" / "keen1_boot"
    shutil.rmtree(out, ignore_errors=True)
    code, text = gdtest.run("simv01_boot", ["--game=keen1", "--seconds=40", f"--out={out}", f"--refreshes_after_intro={after - 10}"],
                            timeout=600.0, quiet=True)
    for line in text.splitlines():
        if "keen1:" in line or "FAIL" in line:
            print("  " + line.strip())
    if code != common.PASS:
        return code
    r = subprocess.run([sys.executable, str(Path(__file__).parent / "compare_frames.py"), "port", str(out), str(oracle)],
                       capture_output=True, text=True)
    for line in r.stdout.splitlines()[-3:]:
        print("  " + line.strip())
    return common.PASS if "PASS" in r.stdout else common.FAIL


def _tag(what):
    """A work-folder tag naming this checkout too, so that worktrees running the same check at once do not
    share the port's folders (screen_case.checkout_tag)."""
    import screen_case
    return screen_case.checkout_tag(what)


def _lists(folder):
    """REND-01R: the counts a session runner's --compare_lists left in `folder` (lists.json), {} if none."""
    f = Path(folder) / "lists.json"
    return json.loads(f.read_text(encoding="utf-8")) if f.exists() else {}


def _timing_case(game, case, seconds, extra=(), tag=None):
    """Run the port from power-on for a recording's case and score it refresh for refresh."""
    code, lines, _ = _timing_run(game, case, seconds, extra, tag)
    for line in lines:
        print("  " + line)
    return code


def _timing_run(game, case, seconds, extra=(), tag=None):
    """_timing_case's run: (code, the lines to report, the run's folder). The folder is named for the case
    and `tag` (this checkout's by default)."""
    import gdtest
    import shutil
    import timing_score
    cfg = common.config()
    oracle = Path(cfg["oracle_runs"]) / f"{game}_{case}_a"
    out = Path(cfg["oracle_runs"]).parent / "port_runs" / f"timing_{game}_{case}_{tag or _tag('regress')}"
    if not (oracle / "frames" / "frames.json").exists():
        return common.COULD_NOT_RUN, [f"COULD-NOT-RUN: no decoded oracle run {game}_{case}_a"], out
    shutil.rmtree(out, ignore_errors=True)
    args = [f"--game={game}", f"--seconds={seconds}", f"--out={out}"]
    port_case = Path(__file__).parent / "cases" / game / f"{case}.port.json"
    if port_case.exists():
        # a session with keys: the keys fitted to the recording, run past its end
        from fit_keys import SCANCODES
        pc = json.loads(port_case.read_text(encoding="utf-8"))
        args = [f"--game={game}", "--seconds=120", f"--out={out}",
                "--keys_after_intro=" + ",".join(f"{t:.4f}:{SCANCODES[k]}:{h}" for t, k, h in pc["keys_after_intro"]),
                f"--refreshes_after_intro={pc['refreshes_after_intro'] + 20}"]
        spec = json.loads((Path(__file__).parent / "cases" / game / f"{case}.json").read_text())
        if spec.get("overrides"):
            args.append(f"--save_seed={(common.ROOT / spec['overrides']).as_posix()}")
    code, text = gdtest.run("simv01_boot", args + list(extra), timeout=900.0, quiet=True)
    if code != common.PASS:
        return code, [line.strip() for line in text.splitlines() if "FAIL" in line or "ERROR" in line], out
    k, note, port, orc, _ = timing_score.score(out, oracle, transient=True)
    return (common.PASS if k >= len(orc) - 1 else common.FAIL,
            [f"{game} {case}: {note} (recording: {len(orc) - 1} complete pictures)"], out)


# TIME-V1's recordings: (game, case, seconds)
TIME_V1_CASES = [("keen1", "boot", 33), ("keen1", "title", 53), ("keen1", "newgame", 120), ("keen1", "level1", 120),
                 ("keen2", "title", 53), ("keen3", "title", 53)]


def timev1():
    """The Vorticons port's timing against DOSBox, refresh for refresh: the Keen 1 boot (30 s)
    and title (50 s, through the id and high-score screens) recordings and Keen 2's and Keen 3's titles, every picture lasting
    exactly as many refreshes as in the recording (instruction-counted drawing, fitted phase/rate)."""
    results = [_timing_case(game, case, seconds) for game, case, seconds in TIME_V1_CASES]
    return common.COULD_NOT_RUN if common.COULD_NOT_RUN in results else max(results)


# Keen 1 level sessions (save on the entrance, enter, play ~20 s) that match their recordings
# picture for picture and refresh for refresh; Border Village (level1) is in TIME-V1.
REPLAY_V1_LEVELS = [f"level{n:02d}" for n in range(2, 17)]


REPLAY_V2_LEVELS = [f"level{n:02d}" for n in range(1, 17)]
# Keen 3's sessions that match so far (1, 2 and 8 are still being fitted)
REPLAY_V3_LEVELS = [f"level{n:02d}" for n in (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16)]


def _replay(game, levels):
    """A game's verified level sessions, run side by side: every picture and its duration
    match the DOSBox recording (one-refresh slips that recover at the next picture pass)."""
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda case: _timing_case(game, case, 120), levels))
    return common.COULD_NOT_RUN if common.COULD_NOT_RUN in results else max(results)


def rend04():
    """The wide view (REND-04), Keen 1-3, a reach of six tiles past the picture: the snapped list is still
    the original at 320, at 416 every image shifts alike and the map's tiles cover all of it, and J-30's edges: creatures wake and stay by the
    wide view's edges only with it on."""
    import gdtest
    code, out = gdtest.run("rend01_vorticons", ["--games=keen1,keen2,keen3", "--wide=6"], timeout=2400.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "compared" in line:
            print("  " + line.strip())
    return code


def rend09():
    """Windows over the wide view centred in the field (REND-09): the placement rule at 320, centred and
    pushed to either side at 416, scaled."""
    import gdtest
    code, out = gdtest.run("rend09_place", [], timeout=120.0, quiet=True)
    code2, out2 = gdtest.run("rend04_filler", [], timeout=120.0, quiet=True)    # J-31's map filler
    code = max(code, code2)
    out = out + out2
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def cheat03():
    """The one-shot cheats (CHEAT-03), Keen 1 and Keen 4 in level 1: Free items gives the original's own,
    Extra lives adds 9 up to 99 and says when full, Skip ends the level as completed at once."""
    import gdtest
    code, out = gdtest.run("cheat03_once", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def save02():
    """Quicksave and quickload (SAVE-02, Enhanced). Keen 4-6: F5 into the sixth slot named QuickSave, F9
    back to where it was saved, with and without the question; Classic's F5 is the original's save card.
    Keen 1-3: F7 and F9 in the level and from the world map after leaving it, kept on disk; Classic: none.
    Dreams: F8 and F9 in a level through the original's own save, asked first or not, off with quicksave off."""
    import gdtest
    code, out = gdtest.run("save02_quicksave", [], timeout=900.0, quiet=True)
    code2, out2 = gdtest.run("save02v_quicksave", [], timeout=900.0, quiet=True)
    code = max(code, code2)
    out += out2
    for game in ("kdreams", "kdreams193"):
        result, log = gdtest.run("save02d_quicksave", [f"--folder={game}"], timeout=600.0, quiet=True)
        code = max(code, result)
        out += log
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def save06():
    """Keen 4-6 keep the player's files between sessions (SAVE-06): a game saved through the original's
    routine and the config written at quit are on disk; a new session reads them, the high score is in
    the table, the save loads; a write cut short leaves the last good file."""
    import gdtest
    code, out = gdtest.run("save06_galaxy", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker01():
    """A level from the maker plays in the game (MAKER-01): Keen 1-3's LEVELnn and Keen 4-6's map set,
    one tile changed, loaded by the game's own ReadLevel / CA_CacheMap with nothing else changed."""
    import gdtest
    code, out = gdtest.run("maker01_play", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker02():
    """The maker's play button (MAKER-02): Keen's start moved in a maker's copy of level 1; the game
    started straight into it (Keen 1-3 shell_play_level, Keen 4-6 the original's /TEDLEVEL), headless
    and in the host, Keen where the maker put him, the level played on."""
    import gdtest
    code, out = gdtest.run("maker02_play_in_place", [], timeout=600.0, quiet=True)
    code2, out2 = gdtest.run("maker02_host", [], timeout=600.0, quiet=True)
    for line in (out + out2).splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return max(code, code2)


def maker03():
    """The level maker's document (MAKER-03, V15-02..04): Keen 1, 4 and Dreams opened, a remix a copy, a
    drag and a filled box each one undo step, Keen's start moved, a new level (ground, frame, start), the
    library (save, list, read back, rename, duplicate, delete), play from the cursor written in the
    engine's format, the tile-use tables (PREP-01) checked against the engines' tile properties."""
    import gdtest
    code, out = gdtest.run("maker03_model", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def v1502():
    """Keen Maker's levels play through the games' own loaders (V15-02, V15-04; MAKER-01/02 for every
    engine, Keen Dreams too): a new level played from the cursor in Keen 1, 4 and Dreams, and Dreams' own
    level 1 remixed, each in the host with Keen set down where the maker said."""
    import gdtest
    code, out = gdtest.run("maker05_play_made", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def v1503():
    """Keen Maker's screens by real input (V15-03, V15-02): from the launcher's button through the game
    picker, the library (new, save, rename by d-pad, duplicate, delete asked first, play) and the editor
    (cursor, tools, parts, play from the cursor and back with the trail), controller, keys and mouse."""
    import gdtest
    code, out = gdtest.run("maker04_screen", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def rend01g():
    """The draw list (REND-01..03, REND-05's status window), Keen 4-6: every gameplay picture of every
    demo drawn again from its refresh's list equals the card's; the native layout within each image's
    step; smooth motion's halfway sprites; the status window's strip from the card; the demo ends the
    same without the lists."""
    import gdtest
    code, out = gdtest.run("rend01_galaxy", ["--games=keen4,keen5,keen6"], timeout=3600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "compared" in line:
            print("  " + line.strip())
    return code


def rend01d():
    """The draw list (REND-01D), Keen Dreams v1.00 and v1.93: every gameplay picture of the title demo and a
    level played by script, drawn again from its refresh's list, equals the card's; the native layout within
    each image's step; windows over the play (the credits, the status window) as the list's overlay from the
    card; the level ends the same without the lists."""
    import gdtest
    code, out = gdtest.run("rend01_dreams", [], timeout=1800.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "compared" in line:
            print("  " + line.strip())
    return code


def v1506():
    """Keen's Closet (V15-06): every Keen frame of every game recoloured exactly on the rules' parts, every
    other sprite unchanged, a planted fault caught, Keen 4's demo ending the same with an outfit on; the
    frames the rules cannot settle listed."""
    import gdtest
    code, out = gdtest.run("v15_closet", [], timeout=1800.0, quiet=True)
    page_code, page_out = gdtest.run("v15_closet_page", [], timeout=300.0, quiet=True)
    code = max(code, page_code)
    out += page_out
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "Keen frames" in line:
            print("  " + line.strip())
    return code


def v1501():
    """Replacement packs (V15-01) made from shapes: a 4x picture in the native view, an own-size one on
    the card, broken files falling back with a log line, packs off restoring the originals, the listing,
    the export; the closet and packs pages opened from the launcher and driven with a pad."""
    import gdtest
    code, out = gdtest.run("v15_packs", [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def v1505():
    """The Asset Studio (V15-05) by real input: opened from the launcher beside the packs page, Keen 4's
    sprites in categories, moved through by the pad; shape pictures dropped at 1x and 4x replace one (My
    pack made and on, the stage serving it), a wrong size and non-PNG files refused with their messages,
    several by their names; Replace... through the chooser in file mode, Revert, the template; My pack
    shared as a folder and a ZIP and brought back in, the same files."""
    import gdtest
    code, out = gdtest.run("v15_studio", [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def rend04d():
    """The wide view (REND-04D), Keen Dreams, a reach of six tiles past the picture: the 1x picture still the
    card's, at 416 every image shifted alike with the score box kept on the screen and the map's tiles over
    all of it, J-30's edges (creatures wake past the original's only with it); the trace against
    ReflectionHLE (HARN-23) is the check that with it off the game is the original's."""
    import gdtest
    code, out = gdtest.run("rend01_dreams", ["--wide=6"], timeout=1800.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "compared" in line:
            print("  " + line.strip())
    return code


def rend04g():
    """The wide view (REND-04), Keen 4-6: a reach of six tiles past the picture (416) and a 16:9 window's
    427 (4:3 pixels; seven tiles' reach, not a whole number of tiles): the 1x picture still the card's,
    every image shifted alike with the score box kept on the screen and the map's tiles over all of it,
    and J-30's edges; the camera's edge rules (rend04_edges) at 356, 416, 427 and 448."""
    import gdtest
    worst = 0
    for args in (["--wide=6"], ["--view_w=427"]):
        code, out = gdtest.run("rend01_galaxy", ["--games=keen4,keen5,keen6", "--demos=0,1", *args], timeout=3600.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line or "compared" in line:
                print("  %s: %s" % (args[0], line.strip()))
        worst = max(worst, code)
    code, out = gdtest.run("rend04_edges", [], timeout=120.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  edges: " + line.strip())
    return max(worst, code)


def rend03():
    """REND-03: native resolution and smooth motion leave the game alone: Keen 1, 2 and 3's level sessions
    run with the draw lists kept (sprites' owners and their slots' numbers, the grid's margin, the capture
    time) and still match the recordings refresh for refresh."""
    from concurrent.futures import ThreadPoolExecutor
    cases = ([("keen1", c) for c in REPLAY_V1_LEVELS] + [("keen2", c) for c in REPLAY_V2_LEVELS]
             + [("keen3", c) for c in REPLAY_V3_LEVELS])
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda gc: _timing_case(gc[0], gc[1], 120, ("--draw_capture=1",), _tag("rend03")), cases))
    return common.COULD_NOT_RUN if common.COULD_NOT_RUN in results else max(results)


def native02():
    """NATIVE-02: the native screen-to-card conversion (D2Blit.planes) gives the GDScript loop's bytes
    exactly, refuses requests outside the screen (tests/native02_planes.gd)."""
    import gdtest
    code, out = gdtest.run("native02_planes", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def native03():
    """NATIVE-03: the native card-to-screen conversion (D2Blit.compose) gives the GDScript loop's bytes
    exactly for panning, split, compatibility, start-address, line-width and row-range cases, refuses
    out-of-range requests, and a whole frame is the same with and without the class (tests/native03_compose.gd)."""
    import gdtest
    code, out = gdtest.run("native03_compose", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker04():
    """MAKER-04: Keen Maker's whole objects (Keen 1, 4, Dreams): found in the game's levels, none ground or a
    slope, each placed one thing to the eraser, placed and erased in one undo step each; the palette shows
    every object in its kinds, no object's piece loose, the raw tiles last (tests/maker06_objects.gd)."""
    import gdtest
    code, out = gdtest.run("maker06_objects", [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker05():
    """MAKER-05: a door is never left without what opens it: Keen 1's door asks for its keycard, Keen 4's gem
    holder for the door it opens and then its gem; nothing asked twice, after an undo, or when the level
    already has it (tests/maker07_pairs.gd)."""
    import gdtest
    code, out = gdtest.run("maker07_pairs", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker06():
    """MAKER-06: Keen Maker's ground styles (Keen 1, 4, Dreams): three or more each, agreeing with id's own
    ground (a guard), a box of one that material only with each cell its shape's piece, the styles first
    under Ground, a cell taken out re-fitting its neighbours (tests/maker08_terrain.gd)."""
    import gdtest
    code, out = gdtest.run("maker08_terrain", [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker07():
    """MAKER-07: building's animations (Keen 4's view): a placed object pops in a cell at a time, an erased one
    puffs out with its tiles, a big box flashes once, an undo animates, all gone in half a second
    (tests/maker09_fx.gd); and its sounds, the game's own effects for every event, audible and short, each
    action's kind told for its sound, none at volume 0 (tests/maker10_sounds.gd)."""
    import gdtest
    worst = common.PASS
    for test in ("maker09_fx", "maker10_sounds"):
        code, out = gdtest.run(test, [], timeout=600.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line:
                print("  " + line.strip())
        worst = max(worst, code)
    return worst


def maker08():
    """MAKER-08: Keen 4's ramps, one thing to draw: ramp families up and down agreeing with id's ramps (a
    guard), a ramp laid ten long following its family with its top, band and the ground beneath, right to
    left ending where the drag began, one undo step, the palette leading Slopes with them
    (tests/maker11_slopes.gd)."""
    import gdtest
    code, out = gdtest.run("maker11_slopes", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker09():
    """MAKER-09: Keen Maker explains itself: a tip for each kind of part and the eraser, the toy box's names
    for the kinds, no loose piece of a ramp or ground style (tests/maker12_tips.gd)."""
    import gdtest
    code, out = gdtest.run("maker12_tips", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker10():
    """MAKER-10: the parts built with last, a press away: browsing adds nothing, parts built with go to the
    front as pictures, a number key chooses one again, six at most (tests/maker13_recent.gd)."""
    import gdtest
    code, out = gdtest.run("maker13_recent", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def maker11():
    """MAKER-11: one press to build or opt into the tour, six framed steps through with A, then
    seen; the menu brings it back, Skip ends it (tests/maker14_tour.gd)."""
    import gdtest
    code, out = gdtest.run("maker14_tour", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def rend03r():
    """REND-03R: with smooth motion on, Keen riding a Bounder (Keen 4 level 2) or a lift (level 5) is drawn
    the same distance above it in every picture, between refreshes too (tests/rend03_ride.gd)."""
    import gdtest
    code, out = gdtest.run("rend03_ride", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def rend01r():
    """REND-01R: the draw list drawn at 1x is the card's picture on every recorded session. Each session
    runs with --compare_lists (tests/list_compare.gd: every picture shown held against the list of the
    refresh the card took, composed with the data's images; a window over the play is the list with the
    window's rectangle from the card; pictures no list makes set aside): Keen 1-3's TIME-V1 recordings and
    level sessions (REPLAY-V1/V2/V3), Keen 4-6's boot recordings (TIME-G4/5/6, REPLAY-G6's demo) and every
    level session (REPLAY-G4/5/6's verified ones and the others), Keen Dreams' level sessions and boots
    (both releases), and every screen case (SCR-01). Every picture from a list must match and every window
    be right; the game is left alone: the verified sessions still match their recordings with the lists on,
    and the others (not yet matched to the end, their scores reported) show the same pictures as a run
    without the lists. The totals per game and per corpus are printed."""
    from concurrent.futures import ThreadPoolExecutor
    tag = _tag("rend01r")
    jobs = []
    for game, case, seconds in TIME_V1_CASES:
        jobs.append(("TIME-V1", game, case, lambda g=game, c=case, s=seconds: _rend01r_vort(g, c, s, tag)))
    for corpus, game, levels in (("REPLAY-V1", "keen1", REPLAY_V1_LEVELS), ("REPLAY-V2", "keen2", REPLAY_V2_LEVELS),
                                 ("REPLAY-V3", "keen3", REPLAY_V3_LEVELS)):
        for case in levels:
            jobs.append((corpus, game, case, lambda g=game, c=case: _rend01r_vort(g, c, 120, tag)))
    for game in ("keen4", "keen5", "keen6"):
        jobs.append((f"TIME-G{game[-1]}", game, "boot", lambda g=game: _rend01r_boot(g, tag)))
    verified = {"keen4": REPLAY_G4_LEVELS, "keen5": REPLAY_G5_LEVELS, "keen6": REPLAY_G6_LEVELS}
    for game in ("keen4", "keen5", "keen6"):
        for case in sorted(p.name[:-len(".port.json")] for p in (Path(__file__).parent / "cases" / game).glob("level*.port.json")):
            corpus = f"REPLAY-G{game[-1]}" if case in verified[game] else "level sessions (G)"
            jobs.append((corpus, game, case, lambda g=game, c=case, v=case in verified[game]: _rend01r_galaxy(g, c, v, tag)))
    for game in ("kdreams", "kdreams193"):
        if not (common.config()["game_data"] / game).exists():
            continue
        for case in sorted(p.stem for p in (Path(__file__).parent / "cases" / game).glob("level*.json")
                           if not p.name.endswith(".port.json")):
            jobs.append(("REPLAY-D", game, case, lambda g=game, c=case: _rend01r_dreams(g, c, tag)))
        jobs.append(("boot (D)", game, "boot", lambda g=game: _rend01r_dreams_boot(g, tag)))
    import screen_case
    for game in ("keen1", "keen2", "keen3", "keen4", "keen5", "keen6", "kdreams", "kdreams193"):
        for case in screen_case.cases(game):
            jobs.append(("SCR-01", game, case, lambda g=game, c=case: _rend01r_screen(g, c, tag)))
    started = time.time()
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda job: (job[0], job[1], job[2], *job[3]()), jobs))
    keys = ("shown", "compared", "match", "differ", "windows", "windows_ok", "windows_part", "window_px", "skipped")
    by_game, by_corpus, why, empty = {}, {}, {}, []
    worst = common.PASS
    for corpus, game, case, code, note, lists in results:
        for table, k in ((by_game, game), (by_corpus, corpus)):
            row = table.setdefault(k, {"cases": 0, **{x: 0 for x in keys}})
            row["cases"] += 1
            for x in keys:
                row[x] += int(lists.get(x, 0))
        for w, n in lists.get("why", {}).items():
            why[w] = why.get(w, 0) + n
        bad = []
        if not lists:
            bad.append("no counts (the run did not finish)")
            code = max(code, common.COULD_NOT_RUN)
        elif lists["differ"] or lists["windows_ok"] != lists["windows"]:
            bad.append(f"{lists['differ']} of {lists['compared']} pictures differ from their lists, "
                       f"{lists['windows'] - lists['windows_ok']} of {lists['windows']} windows wrong")
            code = max(code, common.FAIL)
        if lists and not lists["compared"] and not lists["windows"]:
            empty.append(f"{game} {case}")    # nothing from a list: no coverage, said so
        if corpus == "SCR-01" and ": FAIL" in note:
            print(f"  {corpus} {game} {case}: (its own check against the recording fails: SCR-01's to fix) {note}")
        if code != common.PASS or bad:
            print(f"  {corpus} {game} {case}: {common.NAMES[code]}: {'; '.join(bad + [note])}")
        worst = max(worst, code)
    for title, table in (("game", by_game), ("corpus", by_corpus)):
        for k, row in table.items():
            print(f"  {title} {k}: {row['cases']} runs, {row['shown']} pictures shown; {row['compared']} from a "
                  f"refresh's list, {row['match']} match, {row['differ']} differ; {row['windows']} with a window "
                  f"over the play, {row['windows_ok']} right (compared outside the window: on average "
                  f"{100.0 * row['window_px'] / max(1, row['windows'] * 64000):.0f}% of the picture was under it); "
                  f"{row['skipped']} set aside")
    if empty:
        print("  compared nothing (every picture set aside; no coverage from these): " + ", ".join(empty))
    print("  set aside: " + ", ".join(f"{w} {n}" for w, n in sorted(why.items(), key=lambda x: -x[1])))
    for corpus, game, case, code, note, _lists in results:
        if corpus in ("level sessions (G)", "REPLAY-D", "boot (D)", "SCR-01") and code == common.PASS:
            print(f"  ({corpus}, not held to its recording) {note}")
    print(f"  {len(results)} runs in {time.time() - started:.0f} s")
    return worst


def _rend01r_vort(game, case, seconds, tag):
    """A Keen 1-3 recording with the lists compared: (code: its timing score, held; note; counts)."""
    code, lines, out = _timing_run(game, case, seconds, ("--compare_lists=1",), tag)
    return code, "; ".join(lines), _lists(out)


def _rend01r_boot(game, tag):
    """A Keen 4-6 boot recording with the lists compared, held to TIME-G's measure (and REPLAY-G6's demo)."""
    import galaxy_boot_score
    out = galaxy_boot_score.run_port(game, f"{game}_boot_a", 75, tag=tag, timer_offset=TIME_G_RUNS[game].get("timer_offset"),
                                     extra=("--compare_lists=1",))
    code, line = _time_g_judge(game, out)
    if game == "keen6" and out is not None:
        demo, dline = _replayg6_demo(galaxy_boot_score.score(out, "keen6_boot_a", 1317))
        code, line = max(code, demo), line + "; " + dline
    return code, f"{game} boot: {line}", _lists(out) if out else {}


def _same_frames(a, b):
    """REND-01R: two runs of the port wrote the same pictures for the same refreshes (their frames.json):
    None, or where they part."""
    fa = json.loads((Path(a) / "frames.json").read_text(encoding="ascii"))["frames"]
    fb = json.loads((Path(b) / "frames.json").read_text(encoding="ascii"))["frames"]
    for i, (x, y) in enumerate(zip(fa, fb)):
        if x[2:] != y[2:]:
            return f"picture {i} ({x[2]} refreshes, {x[3][:8]} with the lists; {y[2]}, {y[3][:8]} without)"
    if len(fa) != len(fb):
        return f"picture {min(len(fa), len(fb))} (with the lists {len(fa)} pictures, without {len(fb)})"
    return None


def _left_alone(code, note, with_lists, plain):
    """REND-01R, a session not held to a recording: the run with the lists and the one without (folders of
    frames, None if that run failed) wrote the same pictures. (code, note)."""
    if with_lists is None or plain is None or not (Path(plain) / "frames.json").exists():
        return max(code, common.COULD_NOT_RUN), note + "; the run without the lists failed"
    parted = _same_frames(with_lists, plain)
    if parted:
        return max(code, common.FAIL), note + f"; the game played differently with the lists on, from {parted}"
    return code, note + "; the same pictures without the lists"


def _rend01r_galaxy(game, case, verified, tag):
    """A Keen 4-6 level session with the lists compared: a verified one held to its recording (REPLAY-G); another
    to its run finishing and showing the same pictures as a run without the lists (its score reported)."""
    code, line, out = _galaxy_run(game, case, tag, compare=True)
    lists = _lists(out)
    if verified:
        return code, line, lists
    if code == common.FAIL:
        code = common.PASS    # (the score is the session's own, not held here)
    pcode, _pline, pout = _galaxy_run(game, case, tag + "_plain")
    code, line = _left_alone(code, line, out if lists else None, pout if pcode != common.COULD_NOT_RUN else None)
    return code, line, lists


def _rend01r_dreams(game, case, tag):
    """A Keen Dreams level session (REPLAY-D, in progress: its score reported, not held) with the lists compared,
    and run again without them: the same pictures. A session that warps to a map v1.00 lacks ends with the
    original's refusal ('Tried to load a non existant map!'), the run's own end (may_exit)."""
    import dreams_case
    spec = json.loads((Path(__file__).parent / "cases" / game / f"{case}.json").read_text(encoding="utf-8"))
    work = Path(common.config()["oracle_runs"]).parent / "port_runs"
    extra = ("--may_exit=1",) if spec.get("may_exit") else ()
    outs = []
    for name, more in ((f"dcase_{game}_{case}_{tag}", ("--compare_lists=1",)), (f"dcase_{game}_{case}_{tag}_plain", ())):
        out = work / name
        code, log = dreams_case.run_port(game, case, dreams_case.case_keys(game, case), out, extra=extra + more)
        # (the original's own Quit is printed as an engine error: with may_exit the run's end, not a broken run)
        finished = code == common.PASS or (spec.get("may_exit") and "RESULT: PASS" in log)
        outs.append(out / game if finished and (out / game / "frames.json").exists() else None)
    if outs[0] is None:
        return common.COULD_NOT_RUN, f"{game} {case}: the port's run failed", {}
    j, note, n, *_ = dreams_case.score(game, case, outs[0].parent)
    code, line = _left_alone(common.PASS, f"{game} {case}: {j} of {n} pictures ({note})", outs[0], outs[1])
    return code, line, _lists(outs[0])


def _rend01r_dreams_boot(game, tag):
    """A Keen Dreams release from its start through the title demo (its boot recording's length; the start-up
    screens' keys drm_boot's own) with the lists compared, and run again without them: the same pictures."""
    import gdtest
    import shutil
    seconds = json.loads((Path(__file__).parent / "cases" / game / "boot.json").read_text(encoding="utf-8"))["seconds"]
    outs = []
    for name, more in ((f"dboot_{game}_{tag}", ["--compare_lists=1"]), (f"dboot_{game}_{tag}_plain", [])):
        out = Path(common.config()["oracle_runs"]).parent / "port_runs" / name
        shutil.rmtree(out, ignore_errors=True)
        code, _ = gdtest.run("drm_boot", [f"--only={game}", f"--seconds={seconds}", f"--out={out.as_posix()}", *more],
                             timeout=900.0, quiet=True)
        outs.append(out / game if code == common.PASS else None)
    if outs[0] is None:
        return common.COULD_NOT_RUN, f"{game} boot: the port's run failed", {}
    code, line = _left_alone(common.PASS, f"{game} boot", outs[0], outs[1])
    return code, line, _lists(outs[0])


def _rend01r_screen(game, case, tag):
    """A screen case (SCR-01) with the lists compared, and run again without them: the same pictures (its own
    check against the recording, SCR-01's, reported)."""
    import screen_case
    lines = []
    screen_case.check(game, case, tag=tag, say=lines.append, more={"compare_lists": 1})
    port = screen_case.work_dir(game, case, tag) / "port"
    frames_at = port / game if (port / game).is_dir() else port
    plain = screen_case.work_dir(game, case, tag + "_plain") / "port"
    pcode, pframes, _ = screen_case.run_port(game, case, plain, say=lambda _line: None)
    note = next((line for line in lines if line.startswith(f"{game} ")), f"{game} {case}: no report")
    code, line = _left_alone(common.PASS, note, frames_at if (frames_at / "frames.json").exists() else None, pframes)
    return code, line, _lists(frames_at)


def replayv1():
    """Keen 1's level sessions (levels 2-16; Border Village is in TIME-V1)."""
    return _replay("keen1", REPLAY_V1_LEVELS)


def replayv2():
    """Keen 2's sixteen level sessions."""
    return _replay("keen2", REPLAY_V2_LEVELS)


def replayv3():
    """Keen 3's verified level sessions."""
    return _replay("keen3", REPLAY_V3_LEVELS)


# the verified ones; level 18 is the ending (no session). Sessions whose .port.json says "lock" are held
# under HARN-20's frame lock (the game's logic, not the frames' timing); the others are frame for frame.
REPLAY_G4_LEVELS = ["level01", "level02", "level04"]


def _galaxy_case(game, case):
    """One Galaxy level session (tools/galaxy_case.py): its fitted keys, timer phase and DOS clock."""
    code, line, _ = _galaxy_run(game, case)
    print("  " + line)
    return code


def _galaxy_run(game, case, tag=None, compare=False):
    """_galaxy_case's run: (galaxy_case's exit code: 0 every picture matched, 1 one differs, 2 the port's run
    failed; its last line; the run's folder). The folder is named for `tag` (this checkout's by default);
    with `compare` the port holds each picture against its draw list too (REND-01R: lists.json there)."""
    import galaxy_case
    tag = tag or _tag("regress")
    p = subprocess.run([sys.executable, "tools/galaxy_case.py", game, case, "--tag", tag,
                        *(["--compare-lists"] if compare else [])],
                       cwd=str(common.ROOT), capture_output=True, text=True, encoding="utf-8", errors="replace")
    lock = " [frame lock]" if galaxy_case.case_lock(game, case) else ""
    return p.returncode, (p.stdout.strip().splitlines() or ["(no output)"])[-1] + lock, galaxy_case.case_out(game, case, tag)


REPLAY_G5_LEVELS = ["level01", "level02", "level04", "level12"]    # the verified ones (15 is the high scores)


def replayg5():
    """Keen 5's verified level sessions (/TEDLEVEL n), as REPLAY-G4's."""
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda case: _galaxy_case("keen5", case), REPLAY_G5_LEVELS))
    return max(results)


REPLAY_G6_LEVELS = ["level04"]    # the verified ones, against the user's v1.0 (18 sessions)


# keen6_boot_a's first demo against the user's v1.0, from the first picture after the title: the
# pictures matched in order (deterministic play). Keen 6 plays by v1.4's rules (J-19), which part from
# v1.0's at picture 1336 (R_Walk's ledge step-back, DATA-01G6): a floor against regressions.
REPLAY_G6_DEMO_FLOOR = 192


def replayg6():
    """Keen 6's verified level sessions (/TEDLEVEL n) against the user's v1.0, as REPLAY-G4's, and the
    boot recording's demo held to its floor."""
    from concurrent.futures import ThreadPoolExecutor
    import galaxy_boot_score
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda case: _galaxy_case("keen6", case), REPLAY_G6_LEVELS))
    code, line = _replayg6_demo(galaxy_boot_score.run("keen6", "keen6_boot_a", 75, 1317, tag=_tag("regress")))
    print("  " + line)
    return max(results + [code])


def _replayg6_demo(r):
    """REPLAY-G6's measure of keen6_boot_a's demo (galaxy_boot_score from picture 1317): (code, line)."""
    if r is None:
        return common.COULD_NOT_RUN, "keen6 demo: the port's run failed"
    ok = r["matched"] >= REPLAY_G6_DEMO_FLOOR
    return (common.PASS if ok else common.FAIL,
            f"keen6 demo (v1.0): {r['matched']} of {r['pictures'] - 1317} pictures in order from the title "
            f"(floor {REPLAY_G6_DEMO_FLOOR})")


def mm01():
    """The original's memory manager, modelled (MM-01): the port's picture of its memory (the
    debug key F10-M, one pixel a paragraph) agrees block for block with the original's under
    DOSBox, after a level's load and after a death's restart (Keen 4, keen4_mem08b_a) and after
    a level's load (Keen 5, keen5_mem01_a)."""
    worst = 0
    for game, case in (("keen4", "mem08b"), ("keen5", "mem01")):
        p = subprocess.run([sys.executable, "tools/mm_oracle.py", game, case], cwd=str(common.ROOT),
                           capture_output=True, text=True, encoding="utf-8", errors="replace")
        for line in p.stdout.strip().splitlines()[-3:]:
            print("  " + line)
        worst = max(worst, p.returncode)
    return worst


def replayg4():
    """Keen 4's verified level sessions (/TEDLEVEL n): the opening's pictures in order, then from
    the fade-in every picture and its duration (galaxy_case.level_score)."""
    from concurrent.futures import ThreadPoolExecutor
    with ThreadPoolExecutor(max_workers=8) as pool:
        results = list(pool.map(lambda case: _galaxy_case("keen4", case), REPLAY_G4_LEVELS))
    return max(results)


def _dreams_test(name):
    import gdtest
    code, out = gdtest.run(name, [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def simd01a():
    """The Dreams library draws what the data says: every picture, masked picture, tile 8/16, sprite at
    every shift and the font drawn on the emulated card equal DreamsData's decode (BE, CA, VW)."""
    return max(_dreams_test("drm_parse"), _dreams_test("drm_vw_draw"))


def simd01b():
    """The Dreams refresh manager: a real map's tables, animated tile chains, origins, scrolling in every
    direction and the sprite lists as id_rf.c computes them."""
    return _dreams_test("drm_rf_check")


def simd01c():
    """The Dreams input and sound managers on the DOS machine: the 140 Hz timer and TimeCount, keys through
    INT 9, controls, demo playback, PC speaker and AdLib effects."""
    return _dreams_test("drm_io_check")


def simd01d():
    """The Dreams user manager: parameters, the random table and its seed, windows and printing, the
    start screens, config, saved game headers, high scores, gelib's buffered reads and ILBM unpacking."""
    return _dreams_test("drm_us_check")


def simd01e():
    """The Dreams actors: all 213 states as kd_keen.c, kd_act1.c and kd_act2.c define them (shapes, timing,
    moves, functions, links, both releases' DOS offsets) and the physics helpers on hand-worked cases."""
    return _dreams_test("drm_acts_check")


def simd01f():
    """Keen Dreams boots headless, v1.00 and v1.93: start-up, the text start screen, the title and the
    demo loop for 40 s of machine time without the program quitting."""
    import gdtest
    code, out = gdtest.run("drm_boot", [f"--out={Path('F:/KeenReworkWork/port_runs/drm_boot_regress').as_posix()}"],
                           timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "game time" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def simd01g():
    """Keen Dreams' story reader in the host, v1.93 and v1.00: Extras' Read Story & Game Tips shows the
    formatted story, PgDn another page, Escape the panel again with the game running."""
    import gdtest
    worst = 0
    for folder in ("kdreams193", "kdreams"):
        code, out = gdtest.run("simd01g_story", [f"--folder={folder}"], timeout=300.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line:
                print("  %s: %s" % (folder, line.strip()))
        worst = max(worst, code)
    return worst


def simg01a():
    """The Galaxy library layer draws what the data says: every tile, bitmap, sprite (all
    shifts) and a font string read back from the surface as GalData decodes them; VL_Present
    puts the scrolled window on the card; fades reach the palette registers (Keen 4, 5, 6)."""
    import gdtest
    code, out = gdtest.run("simg01a_draw", ["--games=keen4,keen5,keen6"], timeout=1800.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def simg01b():
    """The Galaxy refresh manager: on real maps of Keen 4, 5 and 6 the card shows exactly the map's
    tiles at the scroll position after repositioning and through smooth scrolling in six directions;
    a sprite placed, moved and removed leaves the map exact; animated tiles step."""
    import gdtest
    code, out = gdtest.run("simg01b_refresh", ["--games=keen4,keen5,keen6"], timeout=2400.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def simg01c1():
    """The Galaxy timer, sound and input layer on the machine: 70 tics a second at 140 Hz and at
    560 Hz with AdLib music; PC speaker and AdLib effects note for note; keys through the
    keyboard interrupt as states, scan codes, ASCII and controls; every demo plays back as its
    bytes say; recorded controls play back the same (Keen 4, 5, 6)."""
    import gdtest
    code, out = gdtest.run("simg01c_io", ["--games=keen4,keen5,keen6"], timeout=1800.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def simg01c2():
    """The Galaxy user manager: windows and frames, centred and running text, the random table,
    typed input through the keyboard, CONFIG round trip and defaults, empty saved-game slots
    (Keen 4, 5, 6)."""
    import gdtest
    code, out = gdtest.run("simg01c2_us", ["--games=keen4,keen5,keen6"], timeout=1800.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def _galaxy_demos(games):
    import galaxy_verify
    cfg = common.config()
    if not galaxy_verify.EXE.exists():
        galaxy_verify.build(cfg)
    rc = 0
    for g in games:
        for d in range(4):
            rc = max(rc, galaxy_verify.compare(cfg, g, d, False))
    return rc


def simg01d():
    """The Galaxy port's scripts (the declarations, the game core, the three episodes) all parse
    and every episode class instantiates."""
    import gdtest
    code, out = gdtest.run("galaxy_parse", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def simg01g():
    """Keen 4's four built-in demos: the port's per-frame state hash (ck_verify.c's: camera, random
    index, tics, game state, every object's fields) equals omnispeak's, built headless from
    omnispeak-ref, on every frame."""
    return _galaxy_demos(["keen4"])


def simg01h():
    """Keen 5's and Keen 6's built-in demos: per-frame state hash equal to omnispeak's on every frame."""
    return _galaxy_demos(["keen5", "keen6"])


def dist02():
    """Every source file carries the GPL notice; every game script names its reference."""
    r = subprocess.run([sys.executable, "tools/check_headers.py"], cwd=common.ROOT, capture_output=True, text=True)
    for line in r.stdout.splitlines()[-6:]:
        print("  " + line)
    return r.returncode


def simg01i():
    """The Galaxy control panel: the main card draws; selection, new game, the sound card,
    paddle war, load/save cards, options and key binding work as the C does; QUIT confirms
    (Keen 4, 5, 6)."""
    import gdtest
    code, out = gdtest.run("simg01i_menus", ["--games=keen4,keen5,keen6"], timeout=1800.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def timeg4():
    """Keen 4's boot against keen4_boot_a (a guard while TIME-G4 is in progress): exact to the
    refresh through the terminator and the title's fizzle (picture 1317), and from the title on at
    least 743 pictures in order with every duration equal except three named ones. Re-based
    2026-10-08 (evening) on the memory manager (MM-01) and the original's intro structure (the
    plaques loaded before the scroll), which moved the demo's tic waits onto another timer phase:
    the phase is 6000000 (a plateau 5.7M-6.45M). Named: 1318, the DEMO box's second countdown step
    (the original's 11 refreshes against 3-4 for its like; a one-off, probably MML_SortMem
    compacting memory, not seen in the manager's trace); 1321, a step a refresh off; 2065, the
    recording's last pictures (the story screen's reveal rows are within 4)."""
    return _time_g("keen4")


def timeg5():
    """Keen 5's boot against keen5_boot_a, to the parity standard (J-20): exact to the refresh through
    the terminator and the title (picture 1317, one-refresh slips that recover allowed), then the demo's
    pictures in order to its end; the ones not matched are one-refresh in-between pictures (at least
    810 of 867 matched)."""
    return _time_g("keen5")


def timeg6():
    """Keen 6's boot against keen6_boot_a (the user's v1.0), to the parity standard (J-20): every picture
    in order from the first to the demo's first frames (picture 1335), every duration within one
    refresh (the terminator intro's one-refresh pairs). The demo itself parts where v1.0's rules
    differ from v1.4's (J-19; REPLAY-G6 keeps its floor)."""
    return _time_g("keen6")


# TIME-G4/5/6: each boot recording's run (the timer's phase where it is fitted) and the picture its
# measure counts from
TIME_G_RUNS = {"keen4": {"timer_offset": 6000000, "frm": 1317}, "keen5": {"frm": 1317}, "keen6": {"frm": 0}}


def _time_g(game):
    import galaxy_boot_score
    out = galaxy_boot_score.run_port(game, f"{game}_boot_a", 75, tag=_tag("timeg"),
                                     timer_offset=TIME_G_RUNS[game].get("timer_offset"))
    code, line = _time_g_judge(game, out)
    print("  " + line)
    return code


def _time_g_judge(game, out):
    """TIME-G4/5/6's measure of a run of the game's boot recording (galaxy_boot_score, in `out`; None: the
    run failed): (code, line)."""
    import galaxy_boot_score
    if out is None:
        return common.COULD_NOT_RUN, f"{game} boot: COULD-NOT-RUN (the port's run failed)"
    r = galaxy_boot_score.score(out, f"{game}_boot_a", TIME_G_RUNS[game]["frm"])
    if game == "keen4":
        durs = [e for e in r["events"] if e[0] == "duration"]
        allowed = {1318, 1321, 2065}
        ok = r["exact"] >= 1317 and r["matched"] >= 743 and all(e[1] in allowed for e in durs)
        line = (f"exact to picture {r['exact']}; from 1317: {r['matched']} matched, {len(durs)} durations differ "
                f"(at {[e[1] for e in durs]})")
    elif game == "keen5":
        lost = [e for e in r["events"] if e[0] == "lost"]
        ok = r["exact"] >= 1317 and r["matched"] >= 810 and not lost
        line = (f"exact to picture {r['exact']}; from 1317: {r['matched']} of {r['pictures'] - 1317} in order"
                f"{'; lost at ' + str(lost[0][1]) if lost else ''}")
    else:
        early = [e for e in r["events"] if e[1] < 1336]
        skips = [e for e in early if e[0] != "duration"]
        worst = max([abs(e[2] - e[3]) for e in early if e[0] == "duration" and e[1] < 1317] or [0])
        ok = not skips and worst <= 1
        line = f"to picture 1335: {len(skips)} pictures out of order, durations within {worst} refresh"
    return (common.PASS if ok else common.FAIL), line


def shell01():
    """The main scene is the launcher: seven tiles, the right found / unsupported / missing status
    with no games, some and all, inside the window's width at 1280x720 and 480x800."""
    import gdtest
    code, out = gdtest.run("shell01_launcher", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def host01():
    """A game plays in real time: the engine on its own thread paced by the wall clock, frames to the
    screen side, keys to the game (Keen 4 quits through its own menu), a stop from outside ends it
    (Keen 1), the launcher starts a game from its tile and is back when it ends (Keen 2)."""
    import gdtest
    code, out = gdtest.run("host01_play", [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell02():
    """The launcher's title art (J-12): Keen 1's made by running its engine to the title, Keen 4's from
    PIC_TITLESCREEN, the cache reused, and the launcher shows art on found tiles only."""
    import gdtest
    code, out = gdtest.run("shell02_art", [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def menu01():
    """Keen 1-3's Options (MENU-01): with a player at the controls the title menu has an Options row
    and its window changes the settings (Mode, Display's Fullscreen) for that game only; headless, the
    menu is the original's."""
    import gdtest
    code, out = gdtest.run("menu01_vorticons", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def menu02():
    """Keen 4-6's Options (MENU-02): with a player at the controls CONFIGURE has a DISPLAY card and
    OPTIONS starts with MODE, and choosing their rows changes the settings for that game only;
    headless, the cards are the original's."""
    import gdtest
    code, out = gdtest.run("menu02_galaxy", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def cheat_read_points(folder):
    """CHEAT-01's rule: each `cheat_*` flag an engine declares with "# read in <Function>" is read only in
    that function, outside the shell's adapter (the part after "the shell's cheats" banner)."""
    import re
    root = Path(__file__).resolve().parent.parent
    sources = {}
    for f in sorted((root / folder).glob("*.gd")):
        text = f.read_text(encoding="utf-8")
        cut = text.find("the shell's cheats (CHEAT-01)")
        sources[f.name] = text if cut < 0 else text[:cut]
    flags = {}
    for name, text in sources.items():
        for m in re.finditer(r"^var (cheat_\w+): bool = false\s*# read in (\w+)", text, re.M):
            flags[m.group(1)] = m.group(2)
    bad = []
    for flag, where in flags.items():
        found = set()
        for name, text in sources.items():
            func = None
            for line in text.splitlines():
                m = re.match(r"^func (\w+)", line)
                if m:
                    func = m.group(1)
                if re.search(r"\b%s\b" % flag, line) and not line.startswith("var "):
                    found.add(func)
        if found != {where}:
            bad.append(f"{flag}: read in {sorted(map(str, found))}, declared for {where}")
    print(f"  {len(flags)} cheat flags, each read at its one named point" if not bad and flags else "  " + "; ".join(bad or ["no cheat flags found"]))
    return common.PASS if flags and not bad else common.FAIL


def cheat01():
    """The cheats (CHEAT-01/02), every game: each flag read at its one named point; Keen 4-6's CHEATS card,
    Keen 1-3's Cheats page and Dreams' Cheat keycap, greyed with no game; the effects in a level."""
    import gdtest
    code = max(cheat_read_points("godot/games/galaxy"), cheat_read_points("godot/games/vorticons"),
               cheat_read_points("godot/games/dreams"))
    runs = [("cheat01_galaxy", "objects", [f"--game=keen{n}"]) for n in (4, 5, 6)]
    runs += [("cheat01_vorticons", f"keen{n}:", [f"--game=keen{n}"]) for n in (1, 2, 3)]
    runs += [("cheat01_dreams", "creatures", [f"--folder={game}"]) for game in ("kdreams", "kdreams193")]
    for test, mark, args in runs:
        code2, out = gdtest.run(test, args, timeout=600.0, quiet=True)
        code = max(code, code2)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line or mark in line:
                print("  " + line.strip())
    return code


def rend01():
    """The draw list (REND-01), Keen 1-3: every gameplay picture drawn again from its refresh's list
    equals the card's; pictures with a window over the play are set aside (shown from the card)."""
    import gdtest
    code, out = gdtest.run("rend01_vorticons", ["--games=keen1,keen2,keen3"], timeout=2400.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "compared" in line:
            print("  " + line.strip())
    return code


def fix01():
    """The bug-fix toggles (FIX-01/02): the model (on by default, Classic off, Custom), and each fix's
    case built so far, off (the original) and on."""
    import gdtest
    code, out = gdtest.run("fix01_fixes", [], timeout=1500.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "lurch:" in line or "Earth scenes:" in line:
            print("  " + line.strip())
    return code


def shell12():
    """Keen 4-6 in the host with the default settings (SHELL-12): the first screens framed over the
    backdrop, the title demo drawn by the shell's view, wide, the engine told its extra tiles."""
    import gdtest
    code, out = gdtest.run("shell12_galaxy_view", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell14():
    """Keen Dreams in the host with the default settings (SHELL-14), v1.00 and v1.93: the text screens and
    the title framed over the backdrop (v1.00's title map a screen), a level drawn by the shell's view
    (DrmNativeView), wide, the engine told its extra tiles; the panel over it framed again; the Display
    page's View, Native resolution and Smooth motion rows shown."""
    import gdtest
    code, out = gdtest.run("shell14_dreams_view", [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell13():
    """Keen Dreams in the host (SHELL-13), v1.00 and v1.93: starts, its text start screen drawn by the
    shell in the frame, Enter on to the graphics screens, its files kept in user://saves/kdreams, stops."""
    import gdtest
    code, out = gdtest.run("shell13_dreams", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def menu07():
    """Keen 1-3's Keyboard Commands window can be left (MENU-07): any key but a digit closes it, as the C's
    do-while does; a digit then a key moves that action first."""
    import gdtest
    code, out = gdtest.run("menu07_keyboard", [], timeout=120.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return code


def ctrl01():
    """The controls model (CTRL-01): one set of keys and pad buttons for every game; a key given to one
    action taken from another, two at most, the fixed keys refused, clear and reset, kept in the settings
    file, the games' table of scan codes."""
    import gdtest
    code, out = gdtest.run("ctrl01_model", [], timeout=120.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def ctrl02():
    """The three engines' control readers with the player's bindings (CTRL-02): directions, jump, pogo,
    fire and status as bound, the pad's and touch screen's codes, Keen 4-6's two-button firing, Dreams'
    throw; no bindings, the original's keys."""
    import gdtest
    code, out = gdtest.run("ctrl02_readers", [], timeout=120.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def ctrl03():
    """Keen 1-3's Controls pages (CTRL-03), walked in Keen 1 with the keys and the pad: F3 the Keyboard
    page, a key caught for Jump (the game never sees it) and used at once, one taken from another action,
    Clear, Escape cancelling; F4 the Controller page with the pad alone; Reset to defaults."""
    import gdtest
    code, out = gdtest.run("ctrl03_vorticons", [], timeout=400.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return code


def ctrl04():
    """Keen 4-6's CONTROLS card (CTRL-04): in place of KEYBOARD and the joysticks, KEYBOARD's actions and
    keys, a key caught for Jump, ADD SECOND greyed with two, FIRE BUTTON (TWO-BUTTON FIRING's value)."""
    import gdtest
    worst = 0
    for game in ("keen4", "keen5", "keen6"):
        code, out = gdtest.run("ctrl04_galaxy", ["--game=" + game], timeout=600.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
                print("  %s: %s" % (game, line.strip()))
        worst = max(worst, code)
    return worst


def ctrl05():
    """Keen Dreams' Controls (CTRL-05): the control panel's keyboard and controller buttons open the
    Keyboard and Controller lists in the panel's box; a key caught for Jump, the Controller list walked with
    the pad alone, a button caught for Status."""
    import gdtest
    code, out = gdtest.run("ctrl05_dreams", [], timeout=400.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return code


def menu08():
    """Every game's main menu in the modern order (MENU-08): Keen 1-3's title menu and Extras, the pause
    menu (Escape in a game), its New Game and Load Game by the title; Keen 4-6's MAIN card, where in a game
    the pad's B or Start goes back to the game and the keyboard's Escape asks REALLY QUIT? (J-49)."""
    import gdtest
    worst = 0
    for test, extra in (("menu08_vorticons", []), ("menu08_galaxy", ["--game=keen4"]), ("menu08_galaxy", ["--game=keen5"]),
                        ("menu08_galaxy", ["--game=keen6"]), ("menu08_galaxy_pad", ["--game=keen4"]),
                        ("menu08_galaxy_pad", ["--game=keen5"]), ("menu08_galaxy_pad", ["--game=keen6"]),
                        ("menu08_dreams", [])):
        code, out = gdtest.run(test, extra, timeout=600.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
                print("  %s: %s" % (test, line.strip()))
        worst = max(worst, code)
    return worst


WALK_GAMES = "keen1,keen2,keen3,keen4,keen5,keen6,kdreams,kdreams193"


def _walk_out(name):
    """The walks' evidence folder (outside the repository: the notes name the games' own levels)."""
    out = common.config()["oracle_runs"].parent / name
    out.mkdir(parents=True, exist_ok=True)
    return out


def harn09():
    """The path walker (HARN-09, SCR-03's check): the real program from the launcher, every game driven by
    one device alone, the pad's, the keyboard's and the touch screen's (three walks at once): every Options
    row and the originals' functions, the bindings (SCR-06), then back to the launcher. Each function a
    device cannot complete is a failure, named with where the walk got stuck; the evidence is
    harn09_<device>/harn09_walk.json under the work folder (godot/tests/harn09_walk.gd)."""
    from concurrent.futures import ThreadPoolExecutor
    import gdtest

    def walk(device):
        out = _walk_out("harn09_" + device)
        code, text = gdtest.run("harn09_walk", ["--games=" + WALK_GAMES, "--device=" + device, "--out=" + str(out)],
                                timeout=5400.0, quiet=True)
        lines = [line.strip() for line in text.splitlines()
                 if line.startswith("WALK") or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line]
        return code, lines

    with ThreadPoolExecutor(max_workers=3) as pool:
        results = list(pool.map(walk, ("pad", "keys", "touch")))
    for code, lines in results:
        for line in lines:
            print("  " + line)
    return max(code for code, _ in results)


def scr08():
    """Mashing (SCR-08, HARN-09's mash walk): every game from the launcher, the pad's B, A and Start pressed
    at seeded random gaps of 15 to 50 ms through the title, a new game, a level's way in, a death and its way
    back, a level's end and the menus over the play: each loads the map or the level once, Keen 1-3's Keens
    Left, Keen 4-6's level box and Dreams' Loading box still come, and every game quits back to the
    launcher (one walk per engine at once; evidence harn09_mash_<engine>/harn09_mash.json)."""
    from concurrent.futures import ThreadPoolExecutor
    import gdtest

    def walk(part):
        name, games = part
        out = _walk_out("harn09_mash_" + name)
        code, text = gdtest.run("harn09_walk", ["--games=" + games, "--mash=1", "--out=" + str(out)],
                                timeout=3600.0, quiet=True)
        lines = [line.strip() for line in text.splitlines()
                 if line.startswith("WALK") or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line]
        return code, lines

    parts = (("vorticons", "keen1,keen2,keen3"), ("galaxy", "keen4,keen5,keen6"), ("dreams", "kdreams,kdreams193"))
    with ThreadPoolExecutor(max_workers=3) as pool:
        results = list(pool.map(walk, parts))
    for code, lines in results:
        for line in lines:
            print("  " + line)
    return max(code for code, _ in results)


def scr04():
    """Keen 1-3's letter and digit questions answered by a pad (SCR-04): the pad's buttons fed through the host
    in Keen 1 answer the title's Quit, F2's Sound, Save Game's nine positions and Overwrite, Leave this game and
    Continue Which Game, Reset every control and (D)os or (T)itle; the files saved and loaded checked; Extras'
    Help on the title and in a game; F4's Controller page and the pad's way to it; each question still
    answered by its letter or digit key; headless, the original's prompts. Keen 2 and 3: a save and load by
    the pad, and Quit to the title."""
    import gdtest
    worst = 0
    for extra in ([], ["--game=keen2", "--smoke=1"], ["--game=keen3", "--smoke=1"]):
        code, out = gdtest.run("scr04_vorticons", extra, timeout=900.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
                print("  %s: %s" % ((extra or ["--game=keen1"])[0][7:], line.strip()))
        worst = max(worst, code)
    return worst


def scr05v():
    """Keen 1-3's high-score names by the d-pad (SCR-05's Vorticons part): KEEN spelled by the pad and read
    back from SCORES.CKn in each game; in Keen 1 also typing unchanged and B ending as the original's Escape;
    headless, the original's Input."""
    import gdtest
    worst = 0
    for game in ("keen1", "keen2", "keen3"):
        code, out = gdtest.run("scr05v_names", ["--game=" + game], timeout=600.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
                print("  %s: %s" % (game, line.strip()))
        worst = max(worst, code)
    return worst


def save07():
    """Damaged manual saves and quicksaves must not overwrite a running game."""
    import gdtest
    code, out = gdtest.run("save07_validation", [], timeout=240.0, quiet=True)
    for line in out.splitlines():
        if any(s in line for s in ("FAIL", "checks", "ERROR", "COULD-NOT-RUN")):
            print("  " + line.strip())
    return code


def audio08():
    """AdLib notes keep time across gap refills, live volume changes and interruptions."""
    import gdtest
    code, out = gdtest.run("audio08_phrase", [], timeout=120.0, quiet=True)
    for line in out.splitlines():
        if any(s in line for s in ("Mixer:", "FAIL", "checks", "ERROR", "COULD-NOT-RUN")):
            print("  " + line.strip())
    return code


def audio06():
    """Keen 4-6's AdLib effects in Keen 1-3 (AUDIO-06): every table sound from Keen 4 and 5, and from Keen 5
    alone; an effect's writes and its sound through the chip; in Keen 1 a jump's effect, the speaker silent."""
    import gdtest
    code, out = gdtest.run("audio06_galaxy_sfx", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return code


def shell15():
    """The controller on the launcher (SHELL-15), with real controller events: the d-pad and stick move
    between tiles, A and Start start the focused game, B asks to quit, the quit box and the how-to page
    take the pad, a second controller too."""
    import gdtest
    code, out = gdtest.run("shell15_launcher_pad", [], timeout=400.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return code


def shell16():
    """The launcher's folder chooser (SHELL-16), Megarocket's own framed box in place of Godot's file
    dialog: opened, a made folder tree walked by keys, real controller events and the mouse, cancelled,
    the games found named, a folder added (saved and scanned), the export's choosers; at 1280x720 and
    1920x1080 no text cut off and ten rows of folders in view."""
    import gdtest
    code, out = gdtest.run("shell16_folder_chooser", [], timeout=400.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return code


def scr05g():
    """Keen 4-6 by the controller alone (SCR-05, SCR-03, MENU-02), real controller events to the host: the d-pad's
    letters (PadTextEntry) on their own; Keen 4's EXTRAS HELP walked by the pad, a game saved as KEEN typed with
    the d-pad (read back from the file), a high score's name KEEN by the d-pad (read back from CONFIG.CK4),
    REALLY QUIT? answered with A after Jump's buttons were cleared (the A held to open it no answer); Keen 6's
    creature question (J-04): not asked by default, and when shown a wrong answer passes; not asked for a new game
    from the menu in a game (J-43); B and Start on the main card in a game go back to it (J-49)."""
    import gdtest
    worst = 0
    for test, extra in (("scr05_pad_text", []), ("scr05_galaxy_pad", ["--game=keen4"]), ("scr05_keen6_creature", [])):
        code, out = gdtest.run(test, extra, timeout=900.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
                print("  %s: %s" % (test, line.strip()))
        worst = max(worst, code)
    return worst


def scr05d():
    """Keen Dreams by the controller alone (SCR-05, SCR-03), real controller events to the host: the panel's
    cursor moved with the d-pad; the help text read and left, Reset to defaults answered with A, a game begun,
    saved as KEEN typed with the d-pad (read back from the file), a high score's name KEEN by the d-pad (read
    back from KDREAMS.CFG)."""
    import gdtest
    code, out = gdtest.run("scr05_dreams_pad", [], timeout=900.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return code


def shell04():
    """The two-button reset (SHELL-04), real controller events to Keen 4 in the host: Back and Start held three
    seconds give the controller's buttons back their defaults (the game's controls and the settings file), in
    the menu and in play, said on screen; held one second, nothing; the second button down never reaches the
    game."""
    import gdtest
    code, out = gdtest.run("shell04_reset_chord", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return code


def perf01():
    """Keen 4-6's faster drawing (PERF-01): the screen's conversion into the card's planes, the surface copies,
    tiles, sprites, the intro's one-bit picture and the masked fill give byte for byte what the per-pixel loops
    gave, on random cases (the loops kept in the test as the reference)."""
    import gdtest
    code, out = gdtest.run("perf01_blits", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def secret01():
    """The Reveal secrets lists (SECRET-01): each game's godot/data/secrets/<game>.json well formed (ids
    unique, every entry with cells), and no item sprite Keen 4-6 hide under foreground (75% of its cell
    painted) left out of the list (harness/secrets_check.gd --misses)."""
    bad = []
    for game in ("keen1", "keen2", "keen3", "keen4", "keen5", "keen6"):
        doc = json.loads((common.ROOT / "godot" / "data" / "secrets" / f"{game}.json").read_text(encoding="utf-8"))
        ids = [e["id"] for es in doc["levels"].values() for e in es]
        if len(ids) != len(set(ids)):
            bad.append(f"{game}: an id twice")
        for es in doc["levels"].values():
            for e in es:
                if not e.get("cells") or any(len(c) != 4 or c[0] > c[2] or c[1] > c[3] for c in e["cells"]):
                    bad.append(f"{game} {e['id']}: cells")
        print(f"  {game}: {len(ids)} entries")
    cfg = common.config()
    for game in ("keen4", "keen5", "keen6"):
        p = subprocess.run([str(cfg["godot"]), "--headless", "--path", "godot", "--script", "res://harness/secrets_check.gd",
                            "--", f"--game_data={cfg['game_data']}", f"--game={game}", "--misses=1", "--cover=75"],
                           cwd=common.ROOT, capture_output=True, text=True, errors="replace", timeout=900)
        line = next((ln for ln in p.stdout.splitlines() if "hidden items in no entry" in ln and not ln.startswith("map")), "")
        print(f"  {game}: {line or 'no answer'}")
        if not line.startswith("0 "):
            bad.append(f"{game}: {line or 'no answer'}")
    for b in bad:
        print("  FAIL " + b)
    return common.PASS if not bad else common.FAIL


def secret01d():
    """The Reveal secrets list for Keen Dreams (SECRET-01D): godot/data/secrets/kdreams.json well formed
    (ids unique, every entry with cells), and no bonus item the game hides under a foreground tile drawn
    over Keen (75% of its cell painted) left out of it, on either release's maps (v1.00 and v1.93 share
    them; harness/secrets_check.gd --game=kdreams|kdreams193 --misses)."""
    bad = []
    doc = json.loads((common.ROOT / "godot" / "data" / "secrets" / "kdreams.json").read_text(encoding="utf-8"))
    ids = [e["id"] for es in doc["levels"].values() for e in es]
    if len(ids) != len(set(ids)):
        bad.append("kdreams: an id twice")
    for es in doc["levels"].values():
        for e in es:
            if not e.get("cells") or any(len(c) != 4 or c[0] > c[2] or c[1] > c[3] for c in e["cells"]):
                bad.append(f"kdreams {e['id']}: cells")
    print(f"  kdreams: {len(ids)} entries")
    cfg = common.config()
    for game in ("kdreams", "kdreams193"):
        if not (cfg["game_data"] / game).is_dir():
            print(f"  {game}: no game data, skipped")
            continue
        p = subprocess.run([str(cfg["godot"]), "--headless", "--path", "godot", "--script", "res://harness/secrets_check.gd",
                            "--", f"--game_data={cfg['game_data']}", f"--game={game}", "--misses=1", "--cover=75"],
                           cwd=common.ROOT, capture_output=True, text=True, errors="replace", timeout=900)
        line = next((ln for ln in p.stdout.splitlines() if "hidden items in no entry" in ln and not ln.startswith("map")), "")
        print(f"  {game}: {line or 'no answer'}")
        if not line.startswith("0 "):
            bad.append(f"{game}: {line or 'no answer'}")
    for b in bad:
        print("  FAIL " + b)
    return common.PASS if not bad else common.FAIL


def secret02():
    """The Reveal secrets cheat (SECRET-02), Keen 1-6: on the cheat rows, off at launch; on, the list's
    cells of the map on screen marked (Keen 4-6's foreground over them see-through); off, nothing."""
    import gdtest
    code, out = gdtest.run("secret02_reveal", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def harn23():
    """The Dreams port against ReflectionHLE frame by frame (HARN-23): one life on level 1 of each release,
    the game state's hash equal every play-loop frame (tools/dreams_trace.py; all levels: --level 1-16)."""
    worst = 0
    for game in ("kdreams", "kdreams193"):
        p = subprocess.run([sys.executable, "tools/dreams_trace.py", "--game", game, "--level", "1", "--runs", "2",
                            "--tag", _tag("harn23")],
                           cwd=common.ROOT, capture_output=True, text=True, errors="replace")
        for line in p.stdout.splitlines():
            if line.startswith(("level", "RESULT")):
                print(f"  {game}: {line.strip()}")
        worst = max(worst, p.returncode)
    return worst


def shell11():
    """The host's added controls (SHELL-11): one-button fire on Left Shift, the pad's X and triggers,
    Back for the status screen, F11 for fullscreen, the intro framed."""
    import gdtest
    code, out = gdtest.run("shell11_fire", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell05():
    """Settings persist, reset, survive damage value by value, per-game values win, and no
    simulation script reads them (A15)."""
    import gdtest
    code, out = gdtest.run("shell05_settings", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell09():
    """Every shell message says what happened and ends in a next step, on fixture errors; the log is
    written and the launcher shows its path."""
    import gdtest
    code, out = gdtest.run("shell09_messages", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell06():
    """In the host: focus loss pauses (the clock stops), mutes and lets go of held keys; focus back
    resumes with nothing made up; a 2 s stall is dropped but for one refresh."""
    import gdtest
    code, out = gdtest.run("shell06_focus", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell08():
    """In the host: the pad played with unplugged pauses with a prompt and lets go of its button; a key
    (not played) or plugging it back in goes on; another pad changes nothing."""
    import gdtest
    code, out = gdtest.run("shell08_pad", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def audio05():
    """Music and effects volume: exact scaling of scripted AdLib notes split by channel, the speaker as
    an effect, the saved volumes reaching a game, a game running under the dummy audio driver."""
    import gdtest
    code, out = gdtest.run("audio05_volume", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def and01():
    """The APK exports from this project (d2opl for arm64 and x86_64) and boots to the launcher on the
    emulator, sound chip loaded, no errors (tools/android_check.py; starts the emulator if needed)."""
    p = subprocess.run([sys.executable, str(Path(__file__).parent / "android_check.py")], capture_output=True, text=True,
                       encoding="utf-8", errors="replace", timeout=2400)
    for line in p.stdout.splitlines():
        if "FAIL" in line or "checks passed" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return p.returncode


def and02():
    """On the emulator: Keen 1's folder imported through the system picker, found, and played
    (tools/android_check.py --import, after AND-01's checks)."""
    p = subprocess.run([sys.executable, str(Path(__file__).parent / "android_check.py"), "--import"], capture_output=True,
                       text=True, encoding="utf-8", errors="replace", timeout=2400)
    for line in p.stdout.splitlines():
        if "FAIL" in line or "checks passed" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return p.returncode


def and02a():
    """The importer on the desktop: a folder, a damaged release, an export ZIP and manifest, retries,
    progress, re-import, the source untouched, the launcher's import page."""
    import gdtest
    code, out = gdtest.run("and02_import", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell10():
    """On the emulator: the launcher's export of all seven games imported in one pick, 7 of 7 found, and
    All seven games started by keyboard from its tile and drawing (tools/android_check.py --export)."""
    p = subprocess.run([sys.executable, str(Path(__file__).parent / "android_check.py"), "--export"], capture_output=True,
                       text=True, encoding="utf-8", errors="replace", timeout=3000)
    for line in p.stdout.splitlines():
        if "FAIL" in line or "checks passed" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return p.returncode


def shell10b():
    """The launcher's Export for Android button and page: off with no game, on with one and all, Enter
    opens it, a folder export of all seven with progress and results checks against its manifest, a ZIP."""
    import gdtest
    code, out = gdtest.run("shell10_button", [], timeout=400.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def and04():
    """On the emulator: Back closes a launcher page, reaches a game as Escape, and on the launcher sends
    the app to the background without quitting (tools/android_check.py --export --back)."""
    p = subprocess.run([sys.executable, str(Path(__file__).parent / "android_check.py"), "--export", "--back"],
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=3000)
    for line in p.stdout.splitlines():
        if "FAIL" in line or "checks passed" in line or "COULD-NOT-RUN" in line:
            print("  " + line.strip())
    return p.returncode


def and03a():
    """The touch controls: bounds at three screens (J-54: in each layout and size), each engine's Fire,
    Status's own code (J-50), and in the host on Keen 1 the touches delivered to the game as the keyboard's
    scan codes; hidden with a pad in use."""
    import gdtest
    code, out = gdtest.run("and03_touch", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def touch01():
    """The touch controls' settings and Status button (J-54, J-50), one game of each engine (Keen 1, Keen 4,
    Keen Dreams v1.93) in the host with real key, controller and touch events: the game's Touch page (Keen
    1-3's Options > Controls... > Touch..., Keen 4-6's CONFIGURE > TOUCH card, Dreams' Input keycap) moves
    Layout, Opacity, Size and Show with a pad by the keys and the controller, the game's own setting
    changes and the on-screen controls follow at once; with the keyboard's Status moved to Q the overlay's
    Status opens the status screen (OK, Enter, no longer does) and a key closes it."""
    import gdtest
    worst = 0
    for game in ("keen1", "keen4", "kdreams193"):
        code, out = gdtest.run("touch01_settings", ["--game=" + game], timeout=600.0, quiet=True)
        for line in out.splitlines():
            if "FAIL" in line or "checks" in line or "ERROR" in line or "COULD-NOT-RUN" in line:
                print("  %s: %s" % (game, line.strip()))
        worst = max(worst, code)
    return worst


def shell07():
    """One copy at a time: with a second process holding the lock the launcher waits; Enter starts it
    anyway; a stale lock is ignored; leaving removes the lock."""
    import gdtest
    code, out = gdtest.run("shell07_instance", [], timeout=300.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def simv02():
    """Every level of Keen 1, 2 and 3, the world maps, the status and ordering screens and the
    endings run to a time limit under scripted play without a script error."""
    import gdtest
    code, out = gdtest.run("simv02_levels", ["--games=keen1,keen2,keen3", "--seconds=12"], timeout=1800.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "ERROR" in line:
            print("  " + line.strip())
    return code


def shell10a():
    """Export for Android (core): the found games' release files, exactly, one folder per game,
    with a manifest; sources untouched; re-export keeps, repairs, refuses a damaged source;
    the ZIP both ways; the finder recognises what was exported."""
    import gdtest
    code, out = gdtest.run("shell10_export", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "every game" in line:
            print("  " + line.strip())
    return code


def save01v():
    """Keen 1's save file: the port saves on the world map in the same session as the
    original did in DOSBox (keen1_savetest_a) and writes the identical 92 bytes."""
    import gdtest
    import shutil
    from fit_keys import SCANCODES
    cfg = common.config()
    original = Path(cfg["oracle_runs"]) / "keen1_savetest_a" / "game" / "SAVED1.CK1"
    if not original.exists():
        print("  COULD-NOT-RUN: no oracle run keen1_savetest_a")
        return common.COULD_NOT_RUN
    case = json.loads((Path(__file__).parent / "cases" / "keen1" / "savetest.json").read_text())
    spec = ",".join(f"{t - 0.956 + 0.17:.4f}:{SCANCODES[k]}:{h}" for t, k, h in case["held"])
    save = Path(cfg["oracle_runs"]).parent / "port_runs" / "save01v"
    shutil.rmtree(save, ignore_errors=True)
    code, _ = gdtest.run("simv01_boot", ["--game=keen1", "--seconds=17", f"--out={save}_frames", f"--keys_after_intro={spec}",
                                         f"--save={save}"], timeout=600.0, quiet=True)
    mine = save / "SAVED1.CK1"
    if not mine.exists():
        print("  the port wrote no save")
        return common.FAIL
    same = mine.read_bytes() == original.read_bytes()
    print(f"  port {mine.stat().st_size} bytes, original {original.stat().st_size}: {'identical' if same else 'DIFFERENT'}")
    return common.PASS if same else common.FAIL


def harn05a():
    """The Vorticons determinism harness: two runs of the same inputs give the same state hash
    at every frame; a skipped random draw is reported at its frame; the hash covers the variables."""
    import gdtest
    code, out = gdtest.run("harn05_determinism", ["--seconds=18", "--plant=900"], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line:
            print("  " + line.strip())
    return code


def prep01():
    """PREP-01 (levels): every level of every game present read by the maker's reader for its
    engine, written back and read again: planes identical, and the written files byte-identical
    to the originals (each LEVELnn of Keen 1-3; the whole GAMEMAPS and MAPHEAD of Keen 4-6 and Dreams)."""
    import gdtest
    code, out = gdtest.run("prep01_levels", [], timeout=600.0, quiet=True)
    for line in out.splitlines():
        if "FAIL" in line or "checks" in line or "read," in line:
            print("  " + line.strip())
    return code


CHECKS = {
    "HARN-01a": (harn01a, "slow"),
    "HARN-03a": (harn03a, "fast"),
    "HARN-04a": (harn04a, "fast"),
    "HARN-12a": (harn12a, "fast"),
    "NATIVE-01": (native01, "fast"),
    "DATA-01V": (data01v, "fast"),
    "DATA-01G": (data01g, "slow"),
    "DATA-01D": (data01d, "fast"),
    "SIM-02": (sim02, "fast"),
    "DATA-02": (data02, "fast"),
    "SIM-V-01": (simv01, "fast"),
    "HARN-05a": (harn05a, "fast"),
    "TIME-V1": (timev1, "fast"),
    "SHELL-10a": (shell10a, "fast"),
    "SAVE-01V": (save01v, "fast"),
    "SIM-V-02": (simv02, "slow"),
    "SIM-G-01a": (simg01a, "slow"),
    "SIM-G-01b": (simg01b, "slow"),
    "SIM-G-01c1": (simg01c1, "slow"),
    "SIM-G-01c2": (simg01c2, "slow"),
    "DIST-02": (dist02, "fast"),
    "SHELL-01": (shell01, "fast"),
    "MENU-01": (menu01, "fast"),
    "MENU-02": (menu02, "fast"),
    "CHEAT-01": (cheat01, "fast"),
    "REND-01": (rend01, "slow"),
    "REND-03": (rend03, "slow"),
    "REND-03R": (rend03r, "slow"),
    "NATIVE-02": (native02, "fast"),
    "MAKER-04": (maker04, "slow"),
    "MAKER-05": (maker05, "slow"),
    "MAKER-06": (maker06, "slow"),
    "MAKER-07": (maker07, "slow"),
    "MAKER-08": (maker08, "slow"),
    "MAKER-09": (maker09, "slow"),
    "MAKER-10": (maker10, "slow"),
    "MAKER-11": (maker11, "slow"),
    "NATIVE-03": (native03, "fast"),
    "REND-01R": (rend01r, "slow"),
    "REND-04": (rend04, "slow"),
    "REND-01G": (rend01g, "slow"),
    "REND-01D": (rend01d, "fast"),
    "V15-06": (v1506, "fast"),
    "V15-01": (v1501, "fast"),
    "V15-05": (v1505, "fast"),
    "REND-09": (rend09, "fast"),
    "CHEAT-03": (cheat03, "fast"),
    "SAVE-02": (save02, "fast"),
    "SAVE-07": (save07, "fast"),
    "SAVE-06": (save06, "fast"),
    "MAKER-01": (maker01, "fast"),
    "MAKER-02": (maker02, "fast"),
    "MAKER-03": (maker03, "fast"),
    "V15-02": (v1502, "fast"),
    "V15-03": (v1503, "fast"),
    "REND-04G": (rend04g, "slow"),
    "REND-04D": (rend04d, "fast"),
    "FIX-01": (fix01, "slow"),
    "SHELL-05": (shell05, "fast"),
    "SHELL-06": (shell06, "slow"),
    "SHELL-07": (shell07, "fast"),
    "SHELL-08": (shell08, "slow"),
    "AUDIO-05": (audio05, "slow"),
    "AND-01": (and01, "slow"),
    "AND-02": (and02, "slow"),
    "SHELL-10": (shell10, "slow"),
    "AND-04": (and04, "slow"),
    "SHELL-09": (shell09, "fast"),
    "SHELL-11": (shell11, "fast"),
    "SHELL-12": (shell12, "fast"),
    "SHELL-13": (shell13, "fast"),
    "SHELL-14": (shell14, "fast"),
    "HARN-23": (harn23, "slow"),
    "MENU-07": (menu07, "fast"),
    "PERF-01": (perf01, "fast"),
    "CTRL-01": (ctrl01, "fast"),
    "CTRL-02": (ctrl02, "fast"),
    "CTRL-03": (ctrl03, "fast"),
    "CTRL-04": (ctrl04, "fast"),
    "CTRL-05": (ctrl05, "fast"),
    "MENU-08": (menu08, "fast"),
    "AUDIO-06": (audio06, "fast"),
    "AUDIO-08": (audio08, "fast"),
    "SHELL-15": (shell15, "fast"),
    "SHELL-16": (shell16, "fast"),
    "SCR-05G": (scr05g, "fast"),
    "SCR-05D": (scr05d, "fast"),
    "SHELL-04": (shell04, "fast"),
    "SECRET-01": (secret01, "fast"),
    "SECRET-01D": (secret01d, "fast"),
    "SECRET-02": (secret02, "fast"),
    "AND-02a": (and02a, "fast"),
    "SHELL-10b": (shell10b, "fast"),
    "AND-03a": (and03a, "fast"),
    "TOUCH-01": (touch01, "fast"),
    "SCR-04": (scr04, "fast"),
    "SCR-05V": (scr05v, "fast"),
    "HOST-01": (host01, "slow"),
    "SHELL-02": (shell02, "slow"),
    "SIM-G-01d": (simg01d, "slow"),
    "SIM-G-01g": (simg01g, "slow"),
    "SIM-G-01h": (simg01h, "slow"),
    "SIM-G-01i": (simg01i, "slow"),
    "SIM-D-01a": (simd01a, "fast"),
    "SIM-D-01b": (simd01b, "fast"),
    "SIM-D-01c": (simd01c, "fast"),
    "SIM-D-01d": (simd01d, "fast"),
    "SIM-D-01e": (simd01e, "fast"),
    "SIM-D-01f": (simd01f, "slow"),
    "SIM-D-01g": (simd01g, "fast"),
    "TIME-G4": (timeg4, "slow"),
    "TIME-G5": (timeg5, "slow"),
    "TIME-G6": (timeg6, "slow"),
    "REPLAY-G4": (replayg4, "slow"),
    "MM-01": (mm01, "slow"),
    "REPLAY-G5": (replayg5, "slow"),
    "REPLAY-G6": (replayg6, "slow"),
    "REPLAY-V1": (replayv1, "slow"),
    "REPLAY-V2": (replayv2, "slow"),
    "REPLAY-V3": (replayv3, "slow"),
    "PREP-01": (prep01, "fast"),
    "HARN-06": (harn06, "fast"),
    "HARN-06a": (harn06a, "slow"),
    "SCR-01V": (scr01v, "fast"),
    "SCR-01G": (scr01g, "slow"),
    "SCR-01D": (scr01d, "slow"),
    "HARN-09": (harn09, "slow"),
    "SCR-08": (scr08, "slow"),
}


def main():
    args = sys.argv[1:]
    fast = "--fast" in args
    full = "--full" in args
    ids = [a for a in args if not a.startswith("--")]
    if not ids:
        ids = [k for k, (_, kind) in CHECKS.items() if full or (fast and kind == "fast")]
    results = {}
    started = time.time()
    for unit in ids:
        if unit not in CHECKS:
            print(f"{unit}: no such check")
            results[unit] = common.COULD_NOT_RUN
            continue
        print(f"== {unit}")
        fn, _ = CHECKS[unit]
        try:
            results[unit] = fn()
        except Exception as error:      # a broken check proves nothing
            print(f"  check raised {type(error).__name__}: {error}")
            results[unit] = common.COULD_NOT_RUN
        print(f"{unit}: {NAMES[results[unit]]}")
    print(f"-- {len(results)} checks in {time.time() - started:.0f} s: "
          + ", ".join(f"{k} {NAMES[v]}" for k, v in results.items()))
    sys.exit(max(results.values(), default=common.COULD_NOT_RUN))


if __name__ == "__main__":
    main()
