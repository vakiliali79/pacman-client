# Phase 2: battery and 20–30 minute stability procedure

Device: Xiaomi 2312DRA50G. Build: 0.2.1-phase2 (versionCode 4).

There are two ways to run this:
- **A**, phone only: needs nothing but the phone.
- **B**, with adb: adds exact numbers.

Do A at least. B is optional.

## Before you start (both)
1. Charge to **80–90 %**, then unplug. Charging distorts the drain figure, so leave the cable out during A1 and A2. Method B may stay on USB only for the commands; unplug in between.
2. Settings:
   - Battery saver **off**.
   - Brightness about **50 %**, auto-brightness **off**.
   - Wi-Fi on; mobile data as usual.
   - Do Not Disturb **on**, so calls don't interrupt.
3. Close other apps (recent apps → clear all). Let the phone rest for 2 min.
4. In the game: Settings → **Show FPS overlay: on**. Sound and vibration as you normally play.

## A. Phone only

### A1. Battery: 10 minutes of continuous play
1. Note the **battery %** and the time.
2. Main menu → **Classic** → Normal, 0 rivals. Play continuously for **10 minutes**.
   - Press **Play again** after each game over.
   - Hold the phone normally.
3. At 10:00, note the **battery %** and the **FPS** shown at that moment.
4. Note whether the back of the phone is cool, warm or hot.
5. Optional: Settings → Battery → app usage → **Pacman Arena (codename)**. Note its share and its "screen on" time.

Target: **≤ 3 % per 10 min** at 50 % brightness, and FPS still about 60 at the end. Mild warmth is fine; heat that makes the FPS drop is not.

### A2. Idle on the pause menu: 5 minutes
1. Start a game and press **pause**. Note the battery %.
2. Do not touch the phone for 5 minutes.
3. Expected: the screen turns off by the system timeout. The game keeps the screen on only while you are actually playing.
4. Unlock. Expected: still paused. Press **Resume**; play continues normally.
5. Note the battery % (expected drop: ≈ 0–1 %).

### A3. Stability: 20–30 minute mixed session
Play without restarting the app, in this order. Note the time at each step.

| Step | Duration | What to do |
|---|---|---|
| 1 | 5 min | Classic, Normal, 0 rivals, swipe only. Play to game over at least once, then **Play again** |
| 2 | 5 min | Classic, Hard, 3 rivals, with the D-pad (Settings → Controls → Swipe + D-pad) |
| 3 | 4 min | Arena vs AI, 7 bots, until MATCH OVER; then **Play again** once |
| 4 | 3 min | Interruptions during play: **Home** for 30 s and back; pull down the notification shade; lock and unlock; rotate to landscape and back (rotation on in Settings) |
| 5 | 3 min | Pause menu → Restart ×3; pause → Main menu → start again ×3; **Back** on the game-over screen and on the main menu (this leaves the app; reopen it from the launcher, which counts as a restart, so note it) |
| 6 | 5 min | Classic, Easy: try to clear levels 1–3 (level-clear banner, the maze alternates) |
| 7 | 2 min | Main menu → **Performance test**; let it finish; note the PASS lines |

Pass criteria:
- No crash or freeze, and no "app isn't responding".
- No audio crackle or lost sound after the interruptions.
- FPS about 60 in step 7, the same as at the start; no slowdown that grows over time.
- Controls respond the same at minute 25 as at minute 1.
- Settings and the best score are still there after reopening the app.

Report back:
- Battery % at the start and end of A1 and A2, and the thermal note.
- Pass/fail for each A3 step, with what happened on any failure.
- The Performance test report from step 7 (it is copied to the clipboard; paste it).

## B. With adb (optional, exact numbers)
`PKG=dev.codename.pacmanarena.proto`, phone connected with USB debugging on.

```sh
PKG=dev.codename.pacmanarena.proto
adb install -r pacman-arena-phase2-debug.apk
adb shell dumpsys batterystats --reset              # start a clean battery record
adb shell dumpsys battery | grep -E "level|temperature"   # level %, temperature in 0.1 °C
adb shell dumpsys meminfo $PKG | grep -E "TOTAL PSS|TOTAL RSS"  # memory, after the app is open
adb logcat -c
# unplug, play A1/A3, plug back in, then:
adb shell dumpsys battery | grep -E "level|temperature"
adb shell dumpsys meminfo $PKG | grep -E "TOTAL PSS|TOTAL RSS"   # should not grow steadily
adb shell dumpsys batterystats $PKG > batterystats_phase2.txt    # per-app power estimate
adb logcat -d -s godot:E AndroidRuntime:E > errors_phase2.txt    # crashes and engine errors (should be empty)
adb logcat -d | grep -E "ANR in $PKG|FATAL EXCEPTION" || echo "no ANR / crash"
```

`tools/android/run_perf_test.sh` runs the Performance test over adb and saves `results/phase2/perf_<model>.json`.

Pass criteria for B:
- The memory figure (TOTAL PSS) at the end is within about **±15 %** of the reading taken after the first game started.
- `errors_phase2.txt` contains no `FATAL` and no script errors.
- The battery temperature stays below about **42 °C**.

Send the four files or their numbers: the two battery readings, the two meminfo readings, `batterystats_phase2.txt` and `errors_phase2.txt`.
