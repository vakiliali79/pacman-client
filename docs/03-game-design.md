# 03 — Game Design Document (GDD)

Status: **Approved (review of 2026-12)**  ·  Working title: **Pacman Arena** (codename; see RISK-8 — the public title, hero and enemy designs must be original)

## 1. Vision

A fast, neon-lit maze chase for phones. Familiar "eat everything, avoid the hunters, turn the tables" core, rebuilt for **short competitive sessions with up to 8 players** and **endless procedurally generated mazes**.

Pillars:
1. **Instant readability** — one finger, four directions, glanceable state.
2. **Tension → reversal** — being hunted, then hunting.
3. **Every maze is new, every maze is fair** — generated, validated, symmetric in multiplayer.
4. **Skill decides competitive results** — server-authoritative, no pay-to-win.

## 2. Core loop

```
Enter maze → collect pellets (score) → evade ghosts → grab power orb → hunt ghosts / rivals
     ↑                                                                        │
     └──────────── clear maze → next (harder) level / match ends → rewards ───┘
```

Meta loop: play → XP & stats → account level → cosmetic unlocks → leaderboards / rating.

## 3. Entities

| Entity | Description |
|--------|-------------|
| **Pac** (player avatar) | Moves on the grid at constant speed; cannot stop (classic feel) except against a wall. Each player has an original design and a colour. |
| **Pellet** | +10. Optional slowdown on the tick after eating (`Ruleset.pellet_slow`, default 0). |
| **Power orb** | +50. Ghosts become *frightened* for `frightened_ticks`; in multiplayer the eater becomes **Charged**. |
| **Ghosts** (original designs) | AI hunters with personalities (see `07-ai-architecture.md`): **Stalker** (direct chase), **Ambusher** (targets ahead of you), **Flanker** (pincer with another ghost), **Drifter** (chases from afar, wanders up close). More types unlock at higher levels: **Warden** (guards power orbs), **Tracker** (follows your recent trail). |
| **Bonus items** | Original collectible set (e.g. gems/relics) appearing at a neutral tile when 30 % and 70 % of the level's items are eaten, for 9.5 s; value 100 × tier, tier = level number (max 8). |
| **Tunnels** | Wrap-around edges; ghosts move at 160 instead of 300 units/tick within 3 tiles of a wrapping edge. |
| **Ghost house** | Central spawn behind a gate only ghosts can pass. Ghosts leave one at a time on timers (ghost *i* after 3 s × *i*); eaten ghosts return as eyes, wait 1 s, and leave again. Levels without a house respawn eaten ghosts after 5 s. |

## 4. Controls (Android)

* **Swipe anywhere** (default): direction registered as soon as the finger travels `swipe_threshold` (default 18 dp) — no need to lift. Multiple swipes in one touch are allowed (zig-zag).
* **Virtual D-pad / joystick** (optional) with left- or right-hand placement and adjustable size/opacity.
* **Turn buffering:** a direction is remembered ~300 ms and executed at the next junction where it is valid. Removes the need for pixel-perfect timing and hides network latency.
* **Haptics:** light tick on power orb, strong on death (toggleable).
* Keyboard/gamepad supported for desktop debugging and Android TV/Chromebook.
* Pause (offline only), tap HUD menu.

*Phase 2 as built:* swipe anywhere (threshold 7/11/16 dp by sensitivity, default 11 dp) plus an optional bottom (portrait) or right-hand (landscape) D-pad that follows the finger's angle; both can be used together. Turn buffer 9 ticks (300 ms). A gold chevron ahead of the player shows the requested turn immediately. Vibration on death only (setting). Android back button and ESC/P pause; the game also pauses when the app loses focus.

## 5. Scoring (default Ruleset, tunable)

| Event | Points |
|-------|--------|
| Pellet | 10 |
| Power orb | 50 |
| Ghost eaten (chain within one power period) | 200 → 400 → 800 → 1600 |
| Bonus item | 100 × tier (tier grows with level) |
| Level clear | 1000 × level multiplier |
| *Multiplayer:* rival pac eaten while Charged | 500 + 10 % of the victim's **streak** (points scored since the victim's last death) |
| *Multiplayer:* death | the streak resets to 0 (banked score is kept); respawn after 3 s with 2 s spawn shield |
| Extra life (Classic) | every 10 000 points |

Contested pickups: when several pacs reach an item on the same tick, the one nearest the tile centre takes it; exact ties are decided by the simulation RNG.

Classic death: the pac respawns at its spawn after 3 s with no shield, and (single player) every ghost returns to the house.

Score is computed **only** by the simulation (`Simulation.award()`; every award emits a scoring event carrying its points, and the fuzzer checks score = sum of events); UI just displays it. All numbers live in `src/core/rules/ruleset.gd` (sim v2).

## 6. Game modes

| Mode | Players | Online/Offline | Summary | End condition | MVP? |
|------|---------|----------------|---------|----------------|------|
| **Classic Endless** | 1 | Offline (scores verifiable online) | Clear generated mazes level after level; 3 lives, extra life every 10 000. | Out of lives. | ✅ |
| **Daily Challenge** | 1 | Online-verified | Same seed for everyone that day; 1 ranked attempt + unlimited practice. | Out of lives. | ✅ |
| **Arena FFA** | 2–8 (humans and/or bots) | Both | Shared maze and pellets. Power orb makes you *Charged*: ghosts flee you and you can eat non-charged rivals. Respawns. | Timer (3 min default) or all pellets gone. Highest score wins. | ✅ |
| **Team Arena** | 2v2, 3v3, 4v4 | Both | FFA rules, team score, no friendly takedowns, shared power orb charge for 3 s to nearby teammates. | Timer / pellets. | Post-MVP |
| **Last Pac Standing** | 2–8 | Both | 1 life each (+1 per 3000 points banked), ghosts multiply every 30 s, maze shrinks (sealed corridors). | Last alive. | Post-MVP |
| **Skirmish** | 1 + 1–7 bots | Offline | Arena FFA / Team / LPS against AI with selectable bot difficulty. | Per mode. | ✅ (FFA) |
| **Private Match** | 2–8 | Online | Room code, host picks mode/size/bots; unranked. | Per mode. | Post-MVP |
| **Ghost Rush** (asymmetric: some players control ghosts) | 2–8 | Both | Experimental. | — | Later |

Queues: *Casual* (bot backfill allowed, no rating), *Ranked* (humans only, rating, seasonal leaderboard).

## 7. Levels & difficulty

* Every level is generated from `(run_seed, level_index)` — unlimited levels, nothing stored.
* Difficulty is a **deterministic curve** over level index (Classic) or a fixed band per queue (multiplayer). Parameters: ghost speed, frightened duration, ghost count and personality mix, AI tier, scatter/chase timings, maze size, loop density, corridor length, power orb count, bonus item value, "pressure" speed-up when few pellets remain.
* Every 5th level is a **variant level** (e.g. *Dark Maze* — limited vision radius; *Rush* — faster everything, double points; *Fragile* — sections seal after you pass). Variants are rule modifiers, so they also work in multiplayer playlists.
* **Dynamic difficulty adjustment (DDA)** in Classic Endless only (and not for Daily Challenge or any leaderboard-eligible run): ±1 band based on recent deaths/clear time. Runs with DDA active are flagged and ranked on a separate "assisted" board or excluded (decision: excluded by default).

Details: `06-level-generation.md`.

*Phase 2 as built (until the generator in Phase 3):* two hand-made original 21×24 portrait mazes alternate (A, B, A, …), each with a ghost house, a wrap tunnel and four power orbs. Difficulty presets (fixed rulesets, so replays stay verifiable):

| | Easy | Normal (= default ruleset) | Hard |
|---|---|---|---|
| Enemy speed / frightened / tunnel | 270 / 170 / 140 | 300 / 200 / 160 | 320 / 220 / 180 |
| Frightened time | 8 s | 5 s | 3 s |
| Enemy release | first after 2 s, then every 5 s | at once, then every 3 s | at once, then every 1.5 s |
| Classic lives | 5 | 3 | 3 |
| Bonus visible | 9.5 s | 9.5 s | 7 s |
| AI players | short danger radius, 25 % random turns | 8 % random turns | wider danger radius, hunts frightened enemies |

Classic allows 0–3 AI rivals sharing the maze (game over when the player is out of lives); Arena vs AI is a 3-minute free-for-all with 1–7 AI opponents.

## 8. Multiplayer design rules

* Maze size scales with player count (8 players ≈ 1.8× classic area); symmetric layouts (mirror for 2, rotational for 4, tolerance-balanced for 3/5–8).
* Ghost targeting spreads pressure across players (no ganging up on one player for long).
* Comeback mechanics: last place gets slightly earlier bonus item visibility; no rubber-banding of speed.
* Spawn shield 2 s, spawn points chosen to maximise distance from Charged rivals and ghosts.
* Disconnects: see `05-multiplayer-architecture.md` §8.

## 9. Progression & profile

* **Account level** from XP (match participation + performance, capped per day to discourage farming).
* **Stats:** matches, wins, top-3, pellets, ghosts eaten, rivals eaten, deaths, best Classic score, highest level reached, play time — per mode.
* **Cosmetics:** pac skins, trails, death effects, name plates (earned; monetisation TBD and never pay-to-win).
* **Achievements** (server-validated from match results).
* **Leaderboards:** Classic all-time & weekly (verified replays), Daily Challenge (daily reset), Ranked season rating, friends views.

## 10. Art & audio direction

* **Look:** dark backgrounds, neon outlines with soft glow, subtle CRT/scanline option, particle bursts, screen-space chromatic flash on power orb. Original characters with expressive simple shapes; each player colour distinct and colour-blind safe (shape/pattern accents too).
* **Readability over spectacle:** frightened ghosts must be readable in 100 ms; maze contrast ≥ 4.5:1.
* **Audio:** original synth soundtrack with dynamic layers (intensity rises with danger and pellet scarcity); original SFX. Nothing sampled from classic games.
* **Themes** per level band (palette + background) to show progression.

*Phase 2 placeholder identity (original, drawn in code):* deep navy background; maze in neon outline whose hue changes per level (blue, violet, mint, pink); the player is a teal rounded-square **drone** with a dark visor, one bright eye and a thruster flicker; rivals are drones in other colours; enemies are spiky rotating **mines** with one eye that looks where they move, turning into indigo wobbly blobs with a zig-zag mouth when frightened (flashing before they recover) and into a lone eye returning home when eaten; pellets are small diamonds, power orbs pulse with a rotating ring, the bonus item is a hexagonal gem. Effects: bursts, shock rings, score pop-ups, maze flash on level clear. Sounds are synthesized at startup from square/triangle/saw waves (no sampled audio).

## 11. UX flow

```
Splash → (first run: name + quick tutorial maze) → Main Menu
Main Menu: Play Solo ▸ [Classic | Daily | Skirmish]
           Play Online ▸ [Casual | Ranked | Private]
           Profile · Leaderboards · Settings
Online: Queue screen (cancel) → Match found → Connecting → Countdown → Match → Results (+XP, rating Δ) → Rematch / Menu
```

HUD: score, lives/respawn timer, level or match timer, minimap for large mazes, leader indicator, connection quality icon.

## 12. Session length targets

Classic level: 60–150 s. Arena match: 3 min. Matchmaking target: < 30 s (bots backfill casual after 20 s).

## 13. Out of scope for v1

Chat (except quick emotes), clans, user-made mazes, cross-play with desktop, ads/IAP implementation (designed later, cosmetic only).
