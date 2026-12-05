# Android device testing (Phase 1 and 2)

The Android debug build contains a **Device tests** screen. It runs the same
code that the desktop test suite runs:

| Stage | What it checks |
|---|---|
| Determinism | The 5 `DeterminismSuite` scenarios (22 000+ ticks). Every tick's full-state hash chain, checkpoints, final hashes and scores must equal `tests/determinism/golden/sim_v2.json`, which is packed into the APK. |
| Replays | Each scenario recorded as a replay v1 and re-verified by `ReplayVerifier`. |
| Fuzz | The first 200 (quick) or 1 000 (extended) seeds of the invariant fuzzer. |
| Benchmark | `SimBenchmark`: one 8-pac + 8-ghost FFA match. `Simulation.step()` p50/p90/p99/max over 1 800 ticks, measured separately for bot and scripted inputs, plus controller and state-hash cost. Budget: step p99 ≤ 1 000 µs. |

The report (JSON) is saved to the app's private storage
(`files/device_results.json`), printed to logcat as `DEVICE_RESULT {...}`,
and **copied to the clipboard**.

## Build the APK

Needs Godot 4.7.2, its export templates, an Android SDK (platform-tools,
build-tools 35, platform 35) and a JDK (17 or 21).

```sh
godot --headless --import
godot --headless --export-debug "Android" build/android/pacman-arena-phase2-debug.apk
```

The APK holds `arm64-v8a` and `armeabi-v7a` code, is signed with the debug
key, has **no INTERNET permission**, and its package is
`dev.codename.pacmanarena.proto` (min Android 7.0, API 24).

## Option A: phone only (no computer)

1. Copy the APK to the phone and open it (allow "install unknown apps" for
   the app that opens it).
2. Start **Pacman Arena (codename)** → **Device tests** → **Quick** (main menu, small button at the bottom).
3. Keep the screen on until `RESULT:` appears (a few minutes).
4. The JSON report is on the clipboard: paste it into the chat or a file.

## Option B: USB + adb (automated)

Enable *Developer options → USB debugging*, connect the phone, then:

```sh
tools/android/run_device_tests.sh                       # quick: 200 fuzz seeds
tools/android/run_device_tests.sh build/android/pacman-arena-phase2-debug.apk extended
```

The script installs the APK, starts the tests automatically (debug builds
allow `run-as`, which writes an autorun marker), waits for the report,
pulls it to `results/phase1/device_<model>.json` and prints a summary. Exit
code 0 means determinism, replays and fuzz all passed.

## Performance test (Phase 2)

Main menu → **Performance test**. It plays two real game screens on
autopilot, with the full rendering, effects and HUD pipeline:

| Run | What | Length |
|---|---|---|
| `classic_solo` | Classic, Normal, player only | 3 s warm-up + 45 s |
| `arena_1v7` | Arena, Normal, player + 7 AI opponents | 3 s warm-up + 45 s |

Per run it reports average FPS, frame-time p50/p95/p99/max, the share of
frames over 25 ms (1.5 frames at 60 Hz), simulation step time, CPU process
time per frame, draw calls and peak static memory. The report is shown on
screen, **copied to the clipboard**, saved to `files/perf_results.json` and
printed to logcat as `PERF_RESULT {...}`. Pass: ≥ 57 FPS average and frame
p95 ≤ 20 ms in both runs.

* Phone only: run it from the menu, keep the screen on, paste the report.
* With adb: `tools/android/run_perf_test.sh` (saves
  `results/phase2/perf_<model>.json`).

For a manual check while playing, turn on **Settings → FPS overlay**.

## Same plan on desktop / emulated CPUs

The exported scripts can be run outside Android with the matching Linux
export template (same compiled scripts as in the APK):

```sh
godot --headless --export-pack "Android" build/android/phase1-android.pck
cp ~/.local/share/godot/export_templates/4.7.2.stable/linux_debug.arm32 build/exported/phase1.arm32
cp build/android/phase1-android.pck build/exported/phase1.pck
QEMU_LD_PREFIX=/usr/arm-linux-gnueabihf qemu-arm-static build/exported/phase1.arm32 --headless -- --device-tests --fuzz=20
```

or from source: `godot --headless -s tools/device/run_device_tests.gd -- --fuzz=200`.

## Device-specific limitations

* **Benchmarks under qemu are not performance data**: emulated CPUs run
  10–50× slower. Only real-device numbers count against the 1 ms budget.
* The debug APK carries the debug engine (larger, slightly slower than a
  release export). Phase 1 budget numbers come from the debug build, so the
  release build will be at least as fast.
* Thermal throttling and big.LITTLE core scheduling make phone numbers vary
  between runs; run the benchmark twice and keep the screen on.
* The FPS cap is 60 with V-Sync. On 90/120 Hz screens the game still renders
  at 60 FPS (battery); the frame-time numbers are against 16.7 ms.
* Frame times under Xvfb/llvmpipe (software OpenGL) in the build container
  are **not** device data; only draw calls, CPU time and object counts from
  those runs are meaningful.
* No Android emulator was available in the build environment (no KVM), and
  the 32/64-bit ARM runs here use qemu-user with the Linux templates; they
  exercise the same compiled scripts and integer semantics but not Bionic or
  the Android build of the engine.
