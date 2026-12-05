# Phase 2 device-testing checklist

Build: `pacman-arena-phase2-debug.apk`, version 0.2.2-phase2 (code 5).
Target: Xiaomi 2312DRA50G, Android 16.
Before you start:
- charge the phone above 50 %;
- close other apps;
- turn battery saver off;
- turn on **Settings → Show FPS overlay** in the game.

Report each item as **pass**, **fail** (with what happened) or **skipped**. The performance report is copied to the clipboard; paste it back as is.

## 1. 60 FPS performance test
| # | Step | Expected |
|---|---|---|
| 1.1 | Main menu → **Performance test**. Keep the screen on and do not touch it (about 2 min). | Two frame-rate runs (Classic solo, Arena 1 + 7), then two short input runs. **No taps or ripples appear at any point.** It ends with **PERFORMANCE: PASS** and **INPUT PIPELINE: OK** |
| 1.2 | Paste the report (it is copied to the clipboard) | `runs`: `fps_avg` ≥ 57 and `frame_ms_p95` ≤ 20 in both. `input_runs`: `swipe_check_pass: true` and `mouse_clicks_seen: 0` in both |
| 1.3 | Play Classic for 2 min with the FPS overlay on | FPS stays at about 60; no visible hitches when pellets, power orbs or deaths happen |
| 1.4 | Start the Performance test again and press **Back** during the run | It returns to the main menu |

## 2. Swipe responsiveness and multi-turn swipes
Settings → Controls: **Swipe** (the D-pad is hidden).

| # | Step | Expected |
|---|---|---|
| 2.1 | Short swipes in each direction | The drone turns at the next junction. The gold arrow (queued turn) appears as you swipe |
| 2.2 | Swipe just before a corner ("late cornering") | The turn is taken, not lost |
| 2.3 | Swipe opposite to the current direction | Instant reversal |
| 2.4 | One continuous drag: left, then up, without lifting | Both turns register (multi-turn) |
| 2.5 | Swipe sensitivity: try Low, Medium and High | Each needs a shorter swipe than the last; no accidental turns on taps |
| 2.6 | Tap the pause button, then the pause-menu buttons | Taps work; no turn triggered |

## 3. D-pad controls
Settings → Controls: **Swipe + D-pad**.

| # | Step | Expected |
|---|---|---|
| 3.1 | Hold each arm | The drone keeps going that way; the arm lights up |
| 3.2 | Slide your finger between arms without lifting | The direction follows the finger |
| 3.3 | Hold the D-pad with one finger and swipe on the maze with another | Both work |
| 3.4 | Hold the D-pad, press the pause button (or Back) | Pause menu opens; after Resume, the drone is not stuck in the old direction |
| 3.5 | Open the pause menu, tap a button that sits over the D-pad area (game over menu with 8 rows in Arena) | The button responds |
| 3.6 | Rotate to landscape (Settings → rotation on) | HUD on the left, D-pad on the right, everything reachable |

## 4. Pause / resume and background behaviour
| # | Step | Expected |
|---|---|---|
| 4.1 | Pause button → Resume | The game continues exactly where it stopped |
| 4.2 | Android **Back** during play / in the pause menu | Opens the pause menu / resumes |
| 4.3 | Back on the game-over screen; Back on the main menu | Goes to the main menu; leaves the app |
| 4.4 | During play press **Home**, wait 30 s, reopen | The game is paused; Resume works; no crash |
| 4.5 | Pull down the notification shade during play | The game pauses |
| 4.6 | Lock the screen during play, unlock | Paused; Resume works |
| 4.7 | Pause menu → **Restart**; pause menu → **Main menu** | New game starts at READY; back on the menu |
| 4.8 | Receive a call or alarm during play (optional) | Paused, no crash |

## 5. Classic and Arena gameplay
| # | Step | Expected |
|---|---|---|
| 5.1 | Classic, Normal, 0 rivals: play a full game until game over | Score rises on pellets/orbs; enemies chase; frightened enemies can be eaten; lives drop on death; GAME OVER screen with score and best |
| 5.2 | Clear a level (Easy helps) | "LEVEL 1 CLEAR" banner with bonus, then level 2 on the second maze |
| 5.3 | Tunnel at the side of the maze | Smooth wrap to the other side |
| 5.4 | Classic with 3 AI rivals on Hard | Rivals move and score; game ends when you are out of lives |
| 5.5 | Arena vs AI, 7 bots | Match timer counts down; MATCH OVER shows placements |
| 5.6 | Game over → **Play again** | A new game starts; the best score is kept after restarting the app |
| 5.7 | Sound and vibration on/off in Settings | Sound effects play / stop; the phone vibrates on death only when enabled |
| 5.8 | Watch the AI pacs in Arena (7 bots, each difficulty) and Classic with 3 rivals | No AI pac stops or shuttles back and forth in one spot, including in the two bottom pockets of the Arena maze. Arena matches end within seconds once the bots have eaten everything (known, see the report §9) |

## 6. Battery usage and stability
Detailed procedure (phone-only and adb variants): [`phase2-battery-stability.md`](phase2-battery-stability.md).

| # | Step | Expected |
|---|---|---|
| 6.1 | Note the battery %, play Classic continuously for **10 min** (brightness ~50 %), note the battery % again | Report the drop (rough target: ≤ 3 % per 10 min) and whether the phone gets warm |
| 6.2 | Leave the game on the pause menu for 5 min | The phone stays cool; the screen turns off after the system timeout (it is kept awake only during play) |
| 6.3 | 20–30 min mixed session (menus, restarts, both modes) | No crash, no slowdown, FPS still about 60 at the end |
| 6.4 | Optional, with USB: `tools/android/run_perf_test.sh` | Writes `results/phase2/perf_<model>.json` |
| 6.5 | Optional: Main menu → **Device tests** | Determinism / replay / fuzz PASS as in Phase 1 |

## What to send back
- The pasted performance report from 1.2.
- Pass / fail for each row, with notes for any failure.
- The battery drop from 6.1.
- Screenshots or a screen recording of anything that looks wrong.
