# Phase 6 — Graphics & visual identity: report

* Branch `phase6-visual-identity`, from the verified Phase 5 client commit `087c285`.
* Plan: `phase6-plan.md`.
* Assets and licences: `../assets/LICENSES.md`.

## What changed

**Visual identity.** A premium neon arcade look:
* deep navy and near-black grounds;
* electric blue, purple and magenta neon;
* gold kept for reward (score, power, victory);
* high-contrast type, Play for text and League Spartan for headings.
`Palette` holds the colours; the generator mirrors them.

| # | Deliverable | Where |
|---|-------------|-------|
| 1 | Player artwork and states: the "Volt" drone (tinted per player slot). Move (6-frame fin sweep and thruster), idle (bob, no flame), power (rotating aura with a flicker warning), shielded (blink), bite pulse, death (8-frame shatter) | `actors_layer.gd`, `player_*`, `power_aura_*` |
| 2 | Four distinct enemies: Spiker, Prism, Orbiter, Hexer. Each has a 6-frame loop, frightened and flash variants, a gaze eye, bob in the house, and eyes only when eaten | `enemy_*`, `eye_*` |
| 3 | Sprite sheets and atlases:<br>• one 1024 × 384 actor atlas (81 frames, mipmapped), frame map generated as GDScript (`atlas_frames.gd`);<br>• a 32 px pellet sprite for the pellet MultiMesh;<br>• a D-pad sheet | `assets/sprites`, `assets/ui/dpad.png` |
| 4 | Environment tileset and maze:<br>• floor variants, enemy-house pad, tinted wall interior, energy gate;<br>• neon walls with a hot core and a soft halo;<br>• per-level colour themes (blue, purple, magenta, cyan) | `assets/env/env.png`, `maze_layer.gd`, `game_view.gd` |
| 5 | Collectibles: glowing pellet, power orb (6 frames with a halo), 8 bonus gems with a glint | `items_layer.gd` |
| 6 | Main menu:<br>• pre-rendered neon arena backdrop;<br>• drifting light motes;<br>• neon wordmark;<br>• chase lane (drone and the four enemies) | `menu_backdrop.gd`, `main_menu.gd` |
| 7 | HUD: glass bar with a neon edge, timer/level pill, bold numerals with a glow, score pulse on gain, sprite life icons, neon D-pad | `hud.gd`, `dpad.gd` |
| 8 | Victory and defeat screens:<br>• victory: crown, gold title and border, confetti bursts;<br>• defeat: broken core, magenta title, falling ring.<br>Used for Classic (new best / game over), Arena (1st / other) and Large Arena results | `overlay.gd`, `game_screen.gd` |
| 9 | Effects, glow and feedback:<br>• sprite particles (glow and spark), shock rings, score pop-ups in the game font;<br>• maze warms up during power mode;<br>• level-clear flash, glow halos baked into sprites;<br>• theme panels with soft glow shadows | `fx_layer.gd`, `game_view.gd`, `ui_theme.gd` |
| 10 | Responsive layouts: captures at 9:16, 9:20, 3:4, 16:9 and 20:9 | `results/phase6/captures/` |
| 11 | Asset and licence documentation | `assets/LICENSES.md`, `assets/fonts/OFL-*.txt` |
| 12 | Android performance and texture memory (below) | this report |

**Unchanged:**
* simulation, AI, networking and online code: no file under `src/core`, `src/ai`, `src/net`, `src/online`, `src/game` or `src/levelgen` changed;
* replay format and determinism;
* the D-pad's input logic (drawing only);
* the existing layout code (portrait top bar, landscape side bar, safe area, camera).

## How it is built

* **Art pipeline.** `tools/art/gen_art.py` draws everything from geometry: 4× supersampling, premultiplied box downsampling, glow baked as blurred alpha.
  * Two runs give identical bytes (checked with md5).
  * Pillow and numpy are build-time only; the game ships the PNGs.
* **Drawing.** The layers keep their structure and call sites; primitives became `draw_texture_rect_region` from one atlas, so they batch.
  * Animation frames depend on view time only.
  * The death animation starts when the view sees a pac go from alive to dead. It never reads or writes simulation state beyond what the layer already read.
* **Maze.** The outline geometry is unchanged.
  * Floor tiles, the wall fill and the outlines are baked once per level into the existing maze texture.
  * The glow is the outlines rendered into 1/4 and 1/8 resolution viewports and scaled up with bilinear filtering. There is no shader; the per-frame cost is still one quad.
* **Fonts** are imported as MSDF: one atlas for every size, with outlines in the shader. With ordinary dynamic fonts the glyph caches for the large outlined headings took more than 20 MB of texture memory; MSDF brings this back to the baseline.
* **Menu battery.** The menus stay in low-processor mode. The backdrop and logo animate at no more than 30 fps and stop after 30 s without input; any touch restarts them.
* **No new runtime dependencies** and no new engine features: no shaders on the play field, no Light2D, no WorldEnvironment glow.

## Measurements

**How measured.**
* Tool: `tools/phase6/capture.gd`, real screens under Xvfb with OpenGL 3 (the Compatibility renderer, as on Android).
* Window sizes: `--resolution` at 9:16 (720 × 1280), 9:20 (1080 × 2400), 3:4 (1200 × 1600), 16:9 (1920 × 1080) and 20:9 (2400 × 1080).
* Baseline: the same tool run in a worktree of `087c285`.
* Counters: `RENDER_TOTAL_DRAW_CALLS_IN_FRAME` and `RENDER_TEXTURE_MEM_USED`.
* Gameplay counts only frames in the PLAYING phase with no menu open: 300 frames for Classic and Large Arena. In Arena the autopilot player is often eliminated early, so only 12–247 play frames were measured there.
* Results: `results/phase6/captures/<ratio>/metrics.json` and `results/phase6/baseline_087c285/<ratio>/metrics.json`.

These are host numbers: they compare the two builds, they are not phone FPS.

**Draw calls per frame** (baseline → Phase 6):

| Screen | 9:16 | 9:20 | 3:4 | 16:9 | 20:9 |
|--------|------|------|-----|------|------|
| Main menu | 28 → 19 | 27 → 19 | 28 → 19 | 28 → 19 | 28 → 19 |
| Classic | 62 → 17 | 64 → 19 | 62 → 19 | 64 → 18 | 64 → 19 |
| Arena | 92 → 25 | 89 → 28 | 92 → 26 | 90 → 27 | 86 → 28 |
| Large Arena | 134 → 57 | 117 → 58 | 121 → 58 | 116 → 57 | 116 → 60 |

Why there are fewer:
* the actors, items, effects and D-pad draw from shared atlases with no canvas transforms, so they batch;
* the maze, including its glow, stays one baked quad.

The end screens are static panels; one measured in Arena at 9:20 drew 53 calls (`tools/phase6/layer_cost.gd`).

**Texture memory, MB** (baseline → Phase 6; this includes the framebuffers and the maze bake, which grow with the window):

| Screen | 9:16 | 9:20 | 3:4 | 16:9 | 20:9 |
|--------|------|------|-----|------|------|
| Main menu | 8.2 → 15.9 | 23.3 → 28.7 | 17.4 → 23.5 | 16.7 → 24.7 | 20.7 → 28.7 |
| Classic | 18.7 → 19.0 | 35.4 → 32.0 | 27.5 → 26.7 | 29.4 → 34.8 | 33.3 → 38.7 |
| Arena | 19.6 → 19.4 | 37.5 → 32.1 | 32.1 → 28.9 | 34.0 → 38.9 | 37.9 → 42.8 |
| Large Arena | 24.7 → 24.8 | 43.1 → 38.2 | 35.3 → 32.5 | 42.9 → 48.5 | 46.8 → 52.4 |

What the numbers show:
* **Portrait gameplay** is the same or lower.
* **Landscape gameplay** is about 5–6 MB higher: the maze cells are larger, so the maze texture and its two glow bakes are larger.
* **The menu** is 5–8 MB higher, mostly the full-screen background (720 × 1280 RGBA, 3.5 MB).
* **The new images themselves** come to about 7.5 MB in VRAM: actor atlas with mipmaps 2.1, menu background 3.5, game background 0.9, D-pad 0.7, pellet and tileset 0.2. That is within the 12 MB budget.
* **The fonts are MSDF**, a single atlas for every size. With ordinary dynamic fonts the large outlined headings took more than 20 MB.

**Package:**
* the debug APK is 58.8 MB, against 58.1 MB for the Phase 5 build;
* package name, version and permissions are unchanged;
* the licence texts are inside (`assets/fonts/OFL-*.txt`, `assets/LICENSES.md`, added to the export include filters).

**Other bounds:**
* particles: at most 256 in play (FxLayer) and at most 256 on the end screens;
* menu animation: at most 30 fps, and it stops after 30 s idle;
* the maze bake runs once per level: two extra small viewports at 1/4 and 1/8 resolution.

**Fixes found while measuring:**
* MSDF fonts, after the first build used 20 MB more texture memory;
* the D-pad as sprites, which saved about 11 calls;
* pop-up text drawn outlines first, then fills;
* actor facing by mirror and transpose instead of canvas transforms;
* the capture tool counting only play frames. Before that fix, an early Arena game-over screen had been counted as gameplay.

## Tests

Run on the final code:

* **Full client suite: 217 passed, 0 failed.**
  * 213 existing tests: simulation, rules, AI, determinism goldens, replay round trip and tamper checks, Arena and Large Arena sessions, the presentation boundary, the view/input logic, the online service and menu, the client version.
  * 4 new tests in `tests/unit/art_test.gd`:
    * every frame the code draws exists inside the atlas;
    * the tileset, textures and fonts load;
    * the fonts have a fallback;
    * the palette sizes.
* **Generator:** `tools/art/gen_art.py` run twice gives identical PNGs (md5).
* **Facing check:** `tools/phase6/facing_check.gd` renders the drone facing right, left, down and up through `Art.draw_facing`. Checked by eye.
* **Android:**
  * `build/android/pacman-arena-0.5.0-phase6.apk` (preset "Android", debug) exports and verifies with `apksigner`;
  * `aapt2` shows package `dev.codename.pacmanarena.proto`, version 0.5.0 (10), permissions INTERNET and VIBRATE, as before;
  * SHA-256 `e7067125efb2f1f03c7e85a9e6d6ca2ee3683f1e0a1bede7a3095c61ba590cbc`.
* **Online:** no file under `src/online` changed. The online service and menu tests pass. The online screen picks up the new theme without code changes.
* **Captures:** 5 window sizes × (menu, three modes in play, two end screens per mode) in `results/phase6/captures/`. Before/after examples at 9:16 are in `results/phase6/baseline_087c285/9x16/`.

## Not verified / open

* **No phone run yet.** The FPS, frame pacing, GPU load and temperature of the new art on a real Android device are **not measured**. The numbers above are draw calls and texture memory on the host, which compare builds but are not phone performance.
* **Phone check, to be done by the user:**
  1. install the APK;
  2. play Classic, Arena and Large Arena for a few minutes each;
  3. check that the play field stays smooth (Settings → show FPS), that text is legible on the smallest screen, and that the menu animation stops after 30 s idle.
* **Title.** The wordmark text is still the codename "PACMAN ARENA" (`MainMenu.TITLE`). The public title is decided in the IP review (RISK-8).
* **Roadmap numbering.**
  * In `08-roadmap.md` this work belongs to Phase 9 ("Content & polish"); Phase 6 there is "Arena Server & online FFA".
  * Phase 9 is marked ∥ 6–8, so this order breaks no dependency. The numbering is the user's to reconcile.
  * No roadmap Phase 6–8 feature was built.
