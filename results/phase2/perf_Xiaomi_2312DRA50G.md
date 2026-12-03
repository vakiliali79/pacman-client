# Phase 2 performance test: Xiaomi 2312DRA50G (user-reported)

Device: Xiaomi 2312DRA50G, Adreno 710 GPU, Android 16. Build: 0.2.0-phase2 (code 3), APK SHA-256
`36279312aeef0c8f9d50ffcd5c52546a322287f40697529e09c6836a92e75f52`. In-app **Performance test**, 45 s per run.
Results were reported by the project owner; the raw JSON was not attached.

| Run | FPS avg | Frame p95 | Frames > 25 ms | 60 FPS verdict | Swipes measured |
|---|---|---|---|---|---|
| Classic solo | 59.7 | 16.67 ms | 0.15 % | PASS | 3 |
| Arena 1 + 7 | 59.9 | 16.67 ms | 0 % | PASS | 0 |

Overall: **PASS** (≥ 57 FPS average and frame p95 ≤ 20 ms in both runs).

The swipe counts are wrong because of an instrumentation bug, not a gameplay or input bug. The synthetic swipes were injected in canvas coordinates, but Android reads them as screen coordinates. At 1220 px against the 720-px canvas, each drag reached only 0.89× the swipe threshold, so none was recognised. The 3 in Classic were most likely real finger contacts during the run. Fixed after this run (see `docs/phase2-report.md` §8); the next build reports injected / recognised / applied counts.
