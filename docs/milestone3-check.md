# Milestone 3 Check: Floor 1 systems

Milestone 3 turns floor 1 into a loop worth replaying: normal enemies respawn, kills give experience and levels, and XP, level and current HP are saved. Floor 1 is the only floor in scope.

## 1. New behaviour

| # | Behaviour | Where |
| :--- | :--- | :--- |
| 1 | A dead normal enemy returns at its spawn point after the `respawn_s` of its spawn, only while no living player is within `respawn_sight_radius` tiles of that point. Inside the radius the respawn waits at 0 until the player leaves. | `respawn_s` in `data/zones/floor1/*.json`; `respawn_sight_radius` in `data/balance.json`; `WorldSim.respawn_timers`, `_count_down_respawn_timers`, `_process_respawns`, `_player_watching_spawn`, `_respawn_entity` in `src/logic/sim/world_sim.gd` |
| 2 | Bosses (any entity flagged `boss`) never get a timer and never respawn. Boss defeat stays in `WorldState.bosses_defeated`; `GameSession` links it to `WorldSim.bosses_defeated`, so callers no longer wire it by hand. | `GameSession._init` (`src/logic/sim/game_session.gd`), `WorldSim` death handling and `spawn_zone_enemies` |
| 3 | Pending respawn timers are saved (`WorldState.respawn_timers`, shared by reference with the sim). After a reload a killed enemy stays dead for the rest of its timer; a reload no longer refreshes a room. | `src/logic/save/world_state.gd`, spawn code in `world_sim.gd` (`spawn_key`) |
| 4 | The level curve (levels 1 to 5, cumulative `xp_required`, `stat_gains`) and the XP of every floor 1 enemy, boss included, live in data. | `data/experience.json` |
| 5 | A kill by the player awards its XP; crossing a threshold raises the level and exactly the stats listed in the data, and emits one `level_up` event per level. The kill count (`killed_enemies`) is owned by the simulation. | `src/logic/sim/experience.gd`, `WorldSim._award_kill_xp` |
| 6 | XP, level and current HP round-trip through the save. A save without `hp` loads as full HP. | `CharacterState.capture_progress` / `restore_progress` (`src/logic/save/character_state.gd`), `GameSession.restore_character` |
| 7 | The HUD shows the level, an XP bar and a level-up banner, all read from logic state. | `src/view/hud.gd` |

## 2. End-to-end test

`test/integration/test_floor1_slice.gd` still plays the milestone 2 slice (town, boss, save/load, exit). Its harness now passes the `WorldState` to `GameSession`, captures progress on save and calls `restore_character` on load. Milestone 3 added these cases, all on the real floor 1 zone and data:

| Case | What it does | What it checks |
| :--- | :--- | :--- |
| Respawn | Kills the first normal enemy with the player at the town entry (far outside the sight radius) | Timer stored in `WorldState`; dead before `respawn_s`; alive afterwards at `spawn_pos` with full HP; timer consumed; one `enemy_respawned` event |
| Sight radius | Parks the player inside the radius (a spot no other enemy aggroes on), kills the enemy, runs past `respawn_s` | Still dead while watched; respawns right after the player moves away |
| XP and levels | Kills every normal floor 1 enemy | XP equals the sum of the data values; level follows the data curve; one `level_up` per level with the data gains; `max_hp`, `atk`, `defense` raised by exactly the listed amounts; `killed_enemies` matches |
| Saved HP | Kills enough enemies for level 2, hurts the player, saves, drops all objects, reloads | Current HP kept (no full heal); level, XP and stats restored without applying gains twice; timers saved and the killed enemies stay dead |

## 3. Test commands

```bash
tools/test.sh                              # whole suite (exit code is truth)
tools/test.sh test_respawn.gd              # respawn after respawn_s
tools/test.sh test_respawn_sight.gd        # respawn waits inside the radius
tools/test.sh test_boss_no_respawn.gd      # boss never respawns, also after reload
tools/test.sh test_respawn_save.gd         # timers survive save and reload
tools/test.sh test_experience.gd           # XP and level-ups from data
tools/test.sh test_progress_save.gd        # XP, level, HP round-trip; old saves load
tools/test.sh test_hud_xp.gd               # HUD level and XP bar
tools/test.sh test_floor1_slice.gd         # floor 1 slice (respawn, XP, saved HP)

test -f data/experience.json
test -f docs/milestone3-check.md
test -z "$(grep -rnE '^[^#]*(extends Node|get_tree|Input\.)' src/logic)"
```

## 4. Known gaps

- A damaged but living enemy returns at full HP after a reload (pre-existing); only dead-state persistence was in scope.
- Respawn timer keys use `#index` for spawns without an id. Reordering a chunk's `spawns` array shifts the keys, so a stale timer could apply to the wrong spawn. Acceptable for a data-driven index.
- Orphaned timers (spawn no longer in the data) persist harmlessly in the save.
- The HUD bottom column grew by a fixed 48 px for the level/XP rows; the spacing is a guess pending the restyle milestone.
- New test files of this milestone have no `.uid` files yet. Godot creates them on import; commit them the next time a local import runs.
- Balance: one full clear of the floor 1 chunk spawns (~594 XP) plus the boss (120) easily reaches the level 5 cap (280 needed). Tuning is left to a later milestone.
- The XP bar shows progress within the current level; the thresholds in the data are cumulative.
- The slice test sets up kills with `apply_damage` instead of the pilot, to stay fast and deterministic. Combat itself is covered by the boss fight case.
- The slice harness builds the sim from `floor1.json` (classic single zone), not the chunked floor, so chunk-keyed timers are covered by `test_respawn_save.gd` only.
- Still open from milestone 2: no floor 2 or zone transition, no out-of-range cast fail, `shadow_step` unbound.
