# Megarocket 2.0.1

For Windows and Android, December 2026. The goal is still seven games from your own collection, with the original controls and timing available, and creative tools that feel at home in the games. No original game files are included. The work builds on 674736a. The existing [blueprint](BLUEPRINT.md) and [decision history](../BUILD_LEDGER.md) remain the design references.

## Try it

- On Windows, extract the entire portable ZIP to a writable folder. Keep the DLL and empty **Megarocket Data** directory beside the EXE. The portable build keeps your progress there. Back up an existing data directory before moving it. The Windows build is unsigned.
- On Android, the APK has the same signature and app ID as 2.0.0, so it updates an existing installation in place. Keep a backup before updating. If signatures differ, preserve your installed copy and its data. The app includes ARM64 and x86-64 libraries.
- The library shows which games are ready. Choose a missing game or **Add a folder** to look for more. To transfer your own games, choose **Export for Android** on Windows, copy **Megarocket Games** to the phone, then choose **Import games** and grant access to that folder. This transfers game files only. A swipe scrolls the library. Releasing a drag no longer launches a game.
- In **Keen Maker**, choose a game and **New level**, then **Let's build!**. Tap the four yellow marks, drag across them, or hold Enter or A and move right. The guide is a suggestion. It never writes tiles to your file. Start elsewhere to make your own layout. **Show me around** offers a six-step tour, also available from Menu.
- **Play** or F5 starts at the flag. **Try here** or P tests a small section without counting it as a full clear. **Edit** returns to the same draft and view. F12 and right-stick click also work when available. In the editor Ctrl+Z or right-stick click undoes a stroke. **Parts** opens the illustrated chooser. **Look** lets you drag the view. Drag strokes fill intervening cells, even when input events arrive far apart.
- **Keen's Closet** shows the outfit in several poses. Try a preset or Shuffle, Undo, or mix a swatch in Advanced. **Own** restores one part and **Wear in game** controls whether the game uses the outfit. Classic uses the EGA palette. The enhanced view supports RGB colours, including black. Choices are per game.
- In the cheat menus, highlight an option to see its effect. Use the arrows or D-pad to change it. Fixes include firing with infinite ammunition at zero and keeping cheat state consistent through loads. The options stay separate from ordinary play.

## What changed under the hood

### Sound and timing

The [October performance notes](notes/PERF_2026-10-12.md) described Android slow motion. The project already had an audio thread and a recovery buffer. When the simulated machine was late, the old mixer could keep the buffer fed by continuing its current chip state. A note could last too long even with zero reported skips. Counting buffer failures alone missed the audible error.

The Galaxy and Dreams AdLib effects now schedule their notes from the game's timer period. The mixer can finish an effect during a gap in gameplay updates. Stop and replacement events cancel outstanding notes. The game retains control over priorities and logic. Native code renders blocks on one chip, with separate gains for music and effects. The host avoids repeated texture uploads on unchanged frames. The simulation clock is not advanced to cover an audio shortfall.

The live test walks Keen left into a hazard in Keen 4 level 2 with music muted, then deliberately holds the engine thread for 450 ms about 100 ms into the death sound. The expected note interval is 100,016 frames at 49,716 Hz, about 2.012 seconds. Captures include the output blocks containing the first and last writes. The regression limit uses those two blocks as its timing allowance. This catches shorter delays than a fixed 200 ms margin would. These durations measure mixer output before the operating system, speakers and wireless transport.

| Runtime | Before, normal | Before, 450 ms hold | Updated, 450 ms hold |
| --- | ---: | ---: | ---: |
| Windows | 100,325 | 121,229 | 100,487 |
| Android x86-64 emulator | 105,400 | 128,046 | 100,192 |

All six captures reported **zero skips**. Under the forced stall the Android comparison went from 2.576 s to 2.015 s. The old code also took 2.120 s in the Android run without an injected stall. The comparison used development builds with mixer capture instrumentation. Both Android runs on the old code failed the episode registration check. The updated run passed it. The live test is complemented by exact sample comparisons under 45, 450 and 1,150 ms gaps for death, jump, shot, pickup and level completion, plus cancellation and volume tests. In one Android emulator run, rendering 149,400 frames took 52.82 ms one sample at a time and 25.10 ms in blocks. These numbers measure mixer work only. They are not frame rates or physical phone benchmarks.

Music and the PC speaker still follow the game clock. A severe stall may hold a speaker tone or interrupt music. Keep the updated sound library with the executable. Older libraries lack the new block and gain controls.

### Gameplay, saves and the host

- Shortened the Dreams display update scan and corrected its stopping condition. Both tested Dreams editions produced the same pictures and timestamps as the previous run. Reduced repeated Galaxy tile and draw work. On this Windows machine, the median time for the 30-second simulated Keen 4 case fell from 3.025 to 1.931 seconds over the same 6,312 simulated frames. That comparison excludes display and device performance.
- Galaxy now uses the loaded episode to select startup functions. Dreams runs its existing player setup directly. Exported bytecode can omit the source strings that the old setup checks searched for. The APK launch test now catches the skipped-patch warning and the live probe checks episode registration.
- Save writes stage a complete file before replacing the previous one. A stranded backup is recoverable. Failed writes report an error. Loaders validate more of the saved state before replacing live play, including compressed map planes, object data and Vorticons snapshots. Dreams quickloads restore the third plane correctly. Keep independent backups, especially when moving between builds.
- Focus loss, controller disconnects and touch releases clear held inputs. Simultaneous inputs for the same action remain active until the last one is released. Cleanup joins both workers even when the window closes during play or pause. Touch controls show a pressed state and leave more room for the score.

## Evidence and limits

The checks ran in batches as the changes landed. Changed areas were rerun, and both exported builds were tested separately. This is a regression pass on the available data, not a guarantee of perfect play on every device.

- 124 named checks passed in the project runner. The four device checks run together in the Android harness cover boot, system folder access, seven-game transfer and launch, and Android Back. The long menu walkthrough passed 715 keyboard, 710 gamepad and 670 touch checks. It used injected input, not a person with a physical controller. The first-run editor also had visual and scripted checks, with no child play study.
- 55 recorded level cases compared 28,806 matching gameplay pictures across Keen 1–6. Opening timing differences and occasional recovered one-refresh slips remain. In the boot tests, Keen 4 has three duration differences after picture 1,317. Keen 5 matches 810 of the next 867 pictures in order. The Keen 6 v1.0 demo matches 192 of 811 in order. Decision J-47 uses v1.4 behaviour with v1.0 data. These checks retain the project's existing tolerances. Dreams has separate gameplay and display checks, with less original recording coverage.
- The Closet diagnostic flags 110 frames for visual review across the eight data sets, including both editions of Dreams. Some poses break the expected top-to-bottom order. Unassigned pixels keep their original colour. This diagnostic counts uncertain classifications, not confirmed visual defects.
- Six orderly play and pause shutdowns released the audio playback object. Four of nine abrupt process exits logged a playback object still held at the final mixer tick. All nine exited without a deadlock. No artificial shutdown delay was added.
- The Android checks ran on an x86-64 emulator using host graphics. Direct ARM hardware, thermal throttling, the reported map tearing on the Galaxy S26 Ultra, physical controls, the final audio driver and Bluetooth still need a device pass. Compare the same level on speakers and Bluetooth, test a pause and resume, and play long enough to warm the device. Record note duration as well as skip counts.

## Repeat the checks

Use the project's configured Godot 4.7.2, export templates, developer-owned game folders, reference recordings and native libraries. See the [build instructions](../README.md). Representative commands from the source root follow.

~~~
python tools/regress.py AUDIO-05 AUDIO-06 AUDIO-08 SAVE-07 SHELL-06 HOST-01
python tools/regress.py V15-03 V15-06 MAKER-06 MAKER-11 CHEAT-01 CHEAT-03
python tools/regress.py REPLAY-V1 REPLAY-V2 REPLAY-V3 REPLAY-G4 REPLAY-G5 REPLAY-G6
python tools/regress.py TIME-G4 TIME-G5 TIME-G6 SIM-D-01g HARN-09
python tools/regress.py DIST-02 HARN-12a
~~~

For the live Windows probe, run the Godot executable with these arguments and a real audio device. The WAV is for private listening with your game files.

~~~
--path godot --rendering-method gl_compatibility --script res://tests/audio09_death.gd -- --game_data=game_data_absolute_path --wav=output_absolute_path.wav
~~~

The Android tools use the disposable **megarocket_test** AVD. The import suite clears the app's storage there. The sound probe uses a separate temporary package and removes it afterwards. It writes the mixer capture to **build/android/checks/death.wav**.

~~~
python tools/android_check.py --import --export --back
python tools/android_death.py
~~~
