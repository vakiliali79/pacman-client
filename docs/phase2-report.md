# Phase 2 report: playable offline game

Branch `ccr-164bdcad-2r3scs` in both repositories; nothing merged to main,
nothing deployed. GitHub Actions is still blocked by the billing lock, so all
results come from local runs in the build container.

**60 FPS on the Xiaomi 2312DRA50G: PASS** (Adreno 710, Android 16). Classic
59.7 FPS, Arena 1 + 7 59.9 FPS, frame p95 16.67 ms in both; see §5. The swipe
counts in that run were wrong because of a performance-test instrumentation bug,
now fixed (§8). Still open: the battery, 20–30 min stability and manual
checklist results from the phone.

The simulation core is **unchanged**: `SIM_VERSION` is still 2, the golden
hashes (`sim_v2.json`) are identical, the 1 000-seed invariant fuzz is clean
and the Phase 1 device-test plan passes on the Phase 2 build.

## 1. Implemented

| Area | What was built | Where |
|---|---|---|
| Game loop | `GameSession`: fixed 30 Hz step fed from any frame rate (catch-up capped at 4 ticks/frame, then the game slows instead of jumping); READY → PLAYING → LEVEL_CLEAR → … → GAME_OVER; pause/resume (also on app background, Android back, ESC/P); restart (new seed, or same seed); automatic level transitions with a 2.2 s level-clear screen; every tick's input recorded; replay saved on game over, restart and quit (last 20 kept in `user://replays`) | `src/game/` |
| Levels | Two original 21×24 portrait mazes (house, gate, wrap tunnel, 4 power orbs, bonus tile), alternating per level; `LevelCatalog` names level *sets* (`classic:v1`) so the replay verifier rebuilds the same sequence | `src/levelgen/classic_mazes.gd`, `level_catalog.gd` |
| Difficulty | Easy / Normal / Hard ruleset presets (Normal is exactly the default ruleset); AI skill per difficulty; the verifier accepts presets only when allowed (leaderboards: Normal only) | `src/core/rules/difficulty.gd`, `SimpleBot.with_skill` |
| AI opponents | Classic: 0–3 AI rivals in the maze; Arena vs AI: 1–7 AI opponents, 3-minute free-for-all with placements. All AI players send ordinary input frames through the shared simulation | `GameSetup`, `SimpleBot` |
| Maze rendering | Neon wall outlines with rounded inner/outer corners and merged lines, gate bar, wall colour per level; drawn once per level into a texture | `src/view/maze_layer.gd`, `game_view.gd` |
| Items | Pellets in one MultiMesh (one draw call); pulsing power orbs with a rotating ring; hexagonal bonus gem with bobbing and expiry blink | `src/view/items_layer.gd` |
| Actors | Interpolated between ticks: late corners routed through the tile centre, immediate reversals, tunnel exits slide out one edge and in at the other, respawns snap. Player drone (visor, eye, thruster, squash, bite pulse, power ring, shield blink); enemy mines (rotating spikes, eye looking where they move, frightened blob with flash before recovery, eyes-only when eaten, bobbing in the house) | `src/view/actors_layer.gd`, `interp.gd` |
| Effects | Particle bursts, shock rings, score pop-ups, "+1 LIFE", maze flash on level clear, swipe ripple | `src/view/fx_layer.gd` |
| Controls | Swipe anywhere (7/11/16 dp threshold, several turns per touch), optional D-pad (follows the finger's angle, held direction), keyboard; gold chevron shows the requested turn in the same frame; vibration on death (setting) | `src/input/` |
| Screens | Main menu, Classic and Arena setup, settings (controls, swipe sensitivity, sound, vibration, FPS overlay, rotation), game screen with HUD (score, best / rank, level / time, lives), pause menu, level-clear banner, game-over / match-over screens with placements, performance test, device tests | `src/ui/` |
| Audio | 10 original sound effects synthesized at startup (square/triangle/saw); pellet blips on a dedicated voice; sound toggle | `src/audio/sfx.gd` |
| Android | Compatibility (GLES3) renderer, 60 FPS cap + V-Sync, portrait primary with landscape layout (auto-rotate setting), safe-area aware layout, low-processor mode in menus, pause and game over, screen kept on only while playing, VIBRATE permission only | `project.godot`, `export_presets.cfg` |
| Diagnostics | FPS overlay (fps, frame avg/p99/max, sim step, draw calls, memory, swipe→tick latency); performance test (Classic solo + Arena 1+7 on autopilot, 45 s each, synthetic swipes through the real input path) | `src/ui/diagnostics_overlay.gd`, `src/ui/perf_test.gd`, `src/diagnostics/perf_probe.gd` |

Decisions made under the execution rule (documented, not architectural):
* **Renderer:** Compatibility instead of Mobile (Vulkan). The game is pure 2D; Compatibility has less per-frame overhead on phones and runs on GLES3-only devices. One-line revert in `project.godot` if the phone run says otherwise.
* **Maze drawn to a texture** instead of the planned `ArrayMesh` + glow shader: same one-draw-call cost, antialiased, no shader.
* The Phase 0 `LocalSession` prototype scene was replaced by `GameSession` + `GameScreen`.

## 2. Screenshots

Rendered by `tools/ui/ui_flow.gd` under Xvfb with the Compatibility renderer (720×1280 portrait; 13 in landscape), files in `docs/images/phase2/`:

| | |
|---|---|
| ![](images/phase2/01_main_menu.png) Main menu | ![](images/phase2/02_classic_setup.png) Classic setup |
| ![](images/phase2/04_classic_ready.png) Ready | ![](images/phase2/05_classic_power_up.png) Power-up (frightened mines) |
| ![](images/phase2/06_classic_play_intent.png) Play, requested turn chevron | ![](images/phase2/07_pause_menu.png) Pause menu |
| ![](images/phase2/08_level_clear.png) Level clear | ![](images/phase2/09_level_2_maze_b.png) Level 2 (maze B) |
| ![](images/phase2/10_game_over.png) Game over | ![](images/phase2/11_arena_1v7_fps_overlay.png) Arena 1+7, FPS overlay |
| ![](images/phase2/12_arena_results.png) Match results | ![](images/phase2/03_settings.png) Settings |

![](images/phase2/13_landscape_classic_3_rivals.png)
Landscape, Classic with 3 AI rivals.

The FPS values visible in the overlay screenshot come from software OpenGL (llvmpipe) in the container and are not device data.

## 3. Test results (local)

| Suite | Result |
|---|---|
| Unit + integration + determinism (`tests/run_tests.gd`), x86_64 | **93 / 93 pass** (68 from Phase 1 + 25 new) |
| New: `level_catalog_test` (4) | mazes well-formed (no dead ends, items reachable, tunnel, bonus), set alternates, Normal = default ruleset, verifier presets |
| New: `game_session_test` (12) | same hashes at 60 Hz, 30 Hz, 144/90 Hz and jittery 4–63 ms frames (with and without scripted human input); ready; catch-up cap; pause/resume (no ticks, state and interpolation frozen, READY restored); restart (same seed = identical state; new seed); abandoned run saved; 4 level transitions with level-clear screens and alternating mazes; game over (replay verifies, END_LIVES); Arena full matches with 1 and 7 AI × 3 difficulties (everyone scores, replays verify); Classic with 3 rivals; held D-pad vs swipe input; 30-minute session with 49 game-overs and restarts (54 000 ticks, object count 1 756 → 1 756) |
| New: `view_input_test` (9) | straight / late-corner / reversal / tunnel / teleport interpolation, swipe threshold and multi-turn swipes, D-pad sectors and dead zone, HUD number format, sound synthesis |
| UI flow (`tools/ui/ui_flow.gd`) | **PASS**, 25 checks under Xvfb with screenshots (24 otherwise), 0 engine/script errors: menus, ready, play, real touch swipes in four directions (registered before the tick, applied on the next tick), D-pad press and release by a second finger, pause releases a held D-pad, D-pad ignores touches under a menu, pause, resume, restart, level clear → next level, game over → play again, Arena 1+7 to results, landscape layout |
| Invariant fuzz, 1 000 seeds, x86_64 | **0 violations** (550 800 ticks) |
| Exported pack (= APK scripts), device-test plan | x86_64 **pass**; ARM64 (qemu) **pass** (determinism vs `sim_v2.json`, replays, 50 fuzz seeds) |
| Go (`go vet`, `go test`) | pass (no backend code change) |
| Rendered soak (perf test, 2 × 4 min) and 2 × 60 s run with swipes, Xvfb | see §5 |

## 4. APK

`build/android/pacman-arena-phase2-debug.apk` (delivered as a file in the Claude conversation; not committed, check it against the SHA-256 in §7): 57.8 MB, debug-signed, `arm64-v8a` + `armeabi-v7a`, package `dev.codename.pacmanarena.proto`, version 0.2.0-phase2 (code 3), permissions: VIBRATE only. Build: `godot --headless --export-debug "Android" build/android/pacman-arena-phase2-debug.apk`.

## 5. Performance

### Real device (Xiaomi 2312DRA50G)

In-app **Performance test**, 45 s per run, build 0.2.0-phase2 (SHA-256 `36279312…5f52`). Results reported by the project owner; saved in `results/phase2/perf_Xiaomi_2312DRA50G.md`. Pass: ≥ 57 FPS average and frame p95 ≤ 20 ms in both runs.

| Run | FPS avg | Frame p95 | Frames > 25 ms | Verdict | Swipes measured |
|---|---|---|---|---|---|
| Classic solo | **59.7** | 16.67 ms | 0.15 % | **PASS** | 3 (instrumentation bug, §8) |
| Arena 1 + 7 | **59.9** | 16.67 ms | 0 % | **PASS** | 0 (instrumentation bug, §8) |

Both runs hold the display's 60 Hz with p95 exactly one vsync interval. The rendering work (draw-call batching, maze cached to a texture, MultiMesh pellets) is sufficient on the Adreno 710, and Arena with 8 players is no slower than Classic.

### Build container (not device data)

Draw calls per frame (Compatibility renderer, from the UI flow):

| Screen | Draw calls |
|---|---|
| Arena 1+7 before the render optimizations | 1 236 |
| Main menu / settings | 23–36 |
| Classic gameplay | 64–104 |
| Level clear | 46 |
| Game over / pause (with overlay) | 116–166 |
| Arena 1+7 | 152 |
| Landscape, Classic + 3 rivals, during effects | 257 |

Performance test under Xvfb with **llvmpipe software OpenGL** in the 4-core cloud container (debug build, 720×1280). This says the game loop and renderer hold 60 FPS without a GPU; **it is not device data**.

| Run | FPS avg | Frame p50 / p95 / p99 | Frame max | Frames > 25 ms | Draw calls avg | Static mem peak | Sim step avg / p99 | Swipes measured | Swipe → tick avg / max | Objects start → end |
|---|---|---|---|---|---|---|---|---|---|---|
| Classic solo, 240 s soak | 59.9 | 16.67 / 16.67 / 16.67 ms | 123 ms | 0.06 % | 49.5 | 44.9 MB | 0.125 / 0.247 ms | 0 (see note) | – | 1 687 → 1 696 |
| Arena 1+7, 240 s soak | 60.0 | 16.67 / 16.67 / 16.67 ms | 45.6 ms | 0.04 % | 76.5 | 45.1 MB | 0.249 / 0.524 ms | 0 (see note) | – | 1 718 → 1 730 |
| Classic solo, 60 s, after the touch fix | 60.0 | 16.67 / 16.67 / 16.67 ms | 20.5 ms | 0 % | 55.8 | 44.8 MB | 0.125 / 0.256 ms | 147 | 11.5 / 333 ms | 1 687 → 1 693 |
| Arena 1+7, 60 s, after the touch fix | 60.0 | 16.67 / 16.67 / 16.67 ms | 16.7 ms | 0 % | 78.5 | 44.9 MB | 0.244 / 0.498 ms | 149 | 9.2 / 283 ms | 1 716 → 1 724 |

Files: `results/phase2/soak_8min_xvfb_llvmpipe.json`, `results/phase2/perf_60s_xvfb_llvmpipe_touchfix.json`.

Note on touch: the soak found **0 swipes measured**. The game screen's root Control used the default `MOUSE_FILTER_STOP`, so it swallowed the touch (through Godot's emulated mouse) before `SwipeInput._unhandled_input` saw it. Fixed: the game screen and perf-test roots now ignore the mouse, and the D-pad reads raw `InputEventScreenTouch`/`Drag` in `_input` so a second finger works. The UI flow now drives real touch events through `Input.parse_input_event`. Swipe → tick averages 9–12 ms; the ~300 ms maxima are swipes made during the 1.5 s READY countdown, which wait for play to start. That is expected, not lag. The pre-fix soak frame-time figures remain valid: the fix only changes input routing.

Simulation cost is unchanged from Phase 1 (golden hashes identical); on the Xiaomi the Phase 1 device run passed its 1 ms step budget.

## 6. Remaining issues

1. ~~60 FPS on the Xiaomi~~: **verified**, 59.7 / 59.9 FPS (§5). Swipe-to-tick latency on the device still has to be measured with the fixed build 0.2.1-phase2.
2. The bots (`SimpleBot`) are weak: the autopilot loses a Classic game in ~37 s on average, so AI rivals are easy to beat on Normal and Hard. Real AI is Phase 4.
3. CI is still blocked; the new CI steps (UI flow, perf smoke) have never run on GitHub.
4. Only two hand-made mazes; procedural levels are Phase 3.
5. Battery drain and the 20–30 min stability session are not measured yet; steps in [`phase2-battery-stability.md`](phase2-battery-stability.md).
6. The touch latency measured is engine-side (event → tick); digitizer latency is not included. Touch on a real screen has been checked only through synthetic events since the routing fix; please confirm swipe and D-pad on the phone.
7. The APK is a 57.8 MB debug build with two ABIs; a release build will be smaller.
8. No tutorial or first-run screen yet; no music (sound effects only).

## 7. Final verification (before the device test)

Status at that point: ready for the real-device test (build 0.2.0-phase2). The device results are in §5 and the follow-up in §8. Phase 3 has not started.

### APK
| Check | Result |
|---|---|
| File | `pacman-arena-phase2-debug.apk`, 57 814 854 bytes |
| SHA-256 | `36279312aeef0c8f9d50ffcd5c52546a322287f40697529e09c6836a92e75f52` |
| Package / version | `dev.codename.pacmanarena.proto`, 0.2.0-phase2, versionCode 3 (Phase 1 was 2, so this installs as an update) |
| SDK | minSdk 24, targetSdk 36 (Android 16) |
| ABIs | `arm64-v8a` (Xiaomi 2312DRA50G) + `armeabi-v7a` |
| 16 KB page support | native libraries are aligned to 0x4000; `zipalign -c -P 16` passes |
| Signing | APK Signature Scheme v2 + v3, `apksigner verify` passes. Godot debug key, certificate SHA-256 `7795715557994a093cc15634a439baef6fbea184323c505cb80b551464a8f0cb`, the **same key as the Phase 1 APK**, so it updates in place |
| Permissions | VIBRATE only |
| Contents | no `docs/`, `tools/` or unit/integration tests inside; the Phase 1 device-test plan and its golden file are included on purpose |
| Launcher | `GodotAppLauncher` (MAIN/LAUNCHER). Orientation follows the sensor and respects the phone's rotation lock |

### Final code review: fixed
1. **Menu taps under the D-pad were swallowed.** The D-pad reads raw touches in `_input`, before the GUI, so a pause or game-over button lying over the pad area did not respond. The D-pad is now disabled while a menu is open.
2. **A held D-pad direction survived a pause**, so the drone kept going after Resume. Opening a menu now releases the pad.
3. **A lost touch release blocked the next swipe or D-pad press.** On an app switch Android may not send the release; the next touch was then ignored. A new press on the tracked finger is now accepted, and swipe tracking resets when the app loses focus.
4. **The start sound played twice on restart** (READY was announced twice). Fixed.
5. **Android Back:** it did nothing on the game-over screen, on the main menu and during the Performance test. Now it goes to the menu, leaves the app, and aborts the test, respectively.
6. **Battery:** the screen was kept awake on the pause and game-over menus. It is now kept awake only during play.

Each of 1–3 has a UI-flow check. Simulation code is untouched: golden hashes and replays are unchanged.

### Tests after the fixes
| Suite | Result |
|---|---|
| `tests/run_tests.gd` | 93 / 93 pass |
| UI flow, headless and Xvfb | PASS, 24 checks (25 with screenshots), 0 errors |
| Perf-test smoke (`--perf-seconds=3 --quit-after-perf`) | exit 0 (pass) |
| Exported APK | `apksigner verify`, `zipalign -P 16`, `aapt2 dump badging` all OK |

### Device testing
See [`phase2-device-checklist.md`](phase2-device-checklist.md). It covers the 60 FPS test, swipes, D-pad, pause/background, Classic and Arena, battery and stability.

## 8. Device follow-up: swipe instrumentation (build 0.2.1-phase2)

### Why Arena measured 0 swipes
The Performance test drives its own synthetic swipes every 0.4 s through the real input path (`Input.parse_input_event` → `SwipeInput` → `GameSession`). Its numbers come from those swipes, not from the player.

`Input.parse_input_event` takes **window (screen) coordinates**, like a real finger, but the test built its touches in **canvas coordinates** (the 720-wide game canvas). On the build container's 720 × 1280 Xvfb window the two are the same, so the bug did not show.

On the Xiaomi:
- The window is 1220 px wide, so the engine shrank every injected drag by 720 / 1220 = 0.59.
- The drag was 1.5 × the swipe threshold. After shrinking it reached only **0.89 × the threshold**, so `SwipeInput` recognised **none of them, in either mode**.
- The 3 swipes counted in Classic were not synthetic; they were most likely real finger contacts during the run.

Real swipes are not affected, because Android reports finger positions in window coordinates and the engine maps them to the canvas. Gameplay, input handling and the simulation core are unchanged.

### Fix
- `GameScreen._synthetic_swipe` maps the injected points through `get_viewport().get_final_transform()` (canvas → window), the same transform the engine applies to real touches.
- The test now reports each stage per run:
  - `swipes_injected`;
  - `swipes_recognized` (by `SwipeInput`);
  - `swipes_measured` (applied on a tick);
  - `swipe_check_pass`, plus a run-level `swipe_check_pass`.
- The check passes when every injected swipe is recognised and at least 70 % reach a tick. Swipes during READY or the level-clear banner merge into the next tick.
- The check is reported separately from the 60 FPS verdict, and the result screen shows a swipe line per run.

### Verification
| Check | Result |
|---|---|
| New UI-flow checks, run at the Xiaomi's 1220 × 2712 window (canvas → window scale 1.694) | **pass** in Classic and Arena (4 injected, 4 recognised, ≥ 3 applied) |
| Same checks with the old injection code | **fail** in both modes: 4 injected, **0 recognised**, 0 applied. This reproduces the device result |
| Perf test at 1220 × 2712, 30 s per run, Xvfb (`results/phase2/swipe_check_xvfb_1220x2712.json`) | Classic 80 / 80 / 78 (injected / recognised / applied), 12.3 ms avg; Arena 80 / 80 / 78, 11.9 ms avg. Max ~310 ms = swipes held during READY. The 48–50 FPS there is llvmpipe software rendering of a 3.3 MP window, **not device data** |
| `tests/run_tests.gd` | **93 / 93 pass** |
| UI flow | **PASS**, 26 checks headless (the 24 earlier checks + 2 new); 27 under Xvfb with screenshots (adds the landscape check) |

### Build 0.2.1-phase2
| Check | Result |
|---|---|
| File | `pacman-arena-phase2-debug.apk`, 57 814 854 bytes |
| SHA-256 | `f96bb75e3d6bea49b1dade0ac8835ecd24bd6e42f480dfdd8545e6d9be9e13ea` |
| Version | 0.2.1-phase2, versionCode 4: installs over 0.2.0-phase2 |
| ABIs / alignment | `arm64-v8a` + `armeabi-v7a`; `zipalign -c -P 16` OK |
| Signing | v2 + v3, same debug certificate (SHA-256 `7795715557994a093cc15634a439baef6fbea184323c505cb80b551464a8f0cb`) |
| Permissions | VIBRATE only |

Changed since 0.2.0-phase2: only the Performance test's synthetic swipes and its report. The game itself plays the same.

### Still to do on the device
1. Re-run **Performance test** on 0.2.1-phase2 and paste the report. Expected: `swipe_check_pass: true` in both runs, about 110–120 swipes injected and recognised per 45 s run, and FPS unchanged.
2. The battery and 20–30 min stability steps in [`phase2-battery-stability.md`](phase2-battery-stability.md).
3. The manual items of [`phase2-device-checklist.md`](phase2-device-checklist.md) (swipe, D-pad, pause/background, gameplay).
