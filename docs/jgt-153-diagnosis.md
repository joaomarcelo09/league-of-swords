# JGT-153 diamond hand-in investigation

Build: unchanged outdoor route at `6cf373b84e00c58cd3b131103a1d389c8cf2e741`, Godot `4.7.2.stable.official.ed1daf0bf`, Linux/Xvfb and software rendering. The run used an isolated, empty Godot data directory; the preserved worktree and existing saves were not modified. No local tests were run under independent-team policy.

## Observed fresh-game attempt

1. Import the project and launch the game with the pinned Godot binary. Startup reports `ItemDB.register_item: weapon stats missing 'weapon_damage'`.
2. Choose New World, walk within range of Merchant Tavi, and right-click her. The normal merchant panel opens with the ruin request and an enabled Accept quest button.
3. Click Accept quest. The panel displays “The diamond is guarded in the ruin outside the city.” and a disabled “Hand over diamond” button. The isolated version-1 world save records `diamond_quest: seeking`, `bosses_defeated: []`, and an empty inventory (`next_uid: 1`).

Expected after defeating the guardian and returning: Tavi accepts the diamond, consumes it, sets the flag to `completed`, and awards one equippable Ruin Sword. Guardian victory and hand-in were not reached in this fresh attempt. The disabled button before a diamond is acquired is expected. No affected save or representative pre-change seeking and diamond-held saves were supplied or found in the default Godot user data location. The complete route and guardian award therefore remain unverified.

## Observed constructed diamond-held hand-in

Using the same unchanged build and isolated version-1 seeking save produced by normal quest acceptance, exit the game and edit only the isolated save: set `bosses_defeated` to `["floor1_ruin_guardian"]`, insert `quest_diamond` UID `1` owned by `character:char_1`, and set `next_uid` to `2`. This is a constructed representative state, not an actual guardian victory or a pre-change save. Resume normally, right-click Tavi, click the enabled “Hand over diamond” button, close the panel, and right-click Tavi again.

Observed: the panel stayed on “The diamond is guarded in the ruin outside the city.” with “Hand over diamond” enabled after the click and after reopening. The isolated save file still contained `diamond_quest: seeking`, diamond UID `1` owned by `character:char_1`, no sword, and the constructed guardian defeat flag; this disk inspection does not independently prove that the game saved after the click. The Xvfb window was forcibly closed afterward. The expected result was a completed quest, consumed diamond, and one sword. This reproduces the hand-in symptom through normal NPC interaction for the constructed state; no actual guardian entity ID was observed. The persistent owner is `character:char_1`; code inspection indicates the live player is spawned first as entity `1`, so the live owner is `character:1`. The enabled button independently confirms the panel found a diamond under its active owner, but the live owner value was not directly instrumented.

The first observed failing boundary is the click-to-hand-in transition: the button was enabled but the quest did not advance. Code inspection identifies the missing sword definition guard as the likely precise boundary; without runtime instrumentation it is not an independently observed internal branch.

## Evidence from code inspection

The startup error has a specific consequence for hand-in: `data/items.json` defines `ruin_sword` as a weapon with only `stats.atk`, while `ItemDB.validate_item` requires a positive `stats.weapon_damage`. `ItemDB.register_item` rejects the definition. The runtime startup error confirms this validation failed, but the error itself does not name the item; inspection ties the invalid definition to `ruin_sword`. In `MerchantPanel._on_quest_pressed`, a seeking player with a diamond still returns without consuming it or updating the flag if `item_db.has_item("ruin_sword")` is false. The seeking panel enables the button solely based on `_diamond_uid()`, so this predicts an enabled button that silently does nothing when the diamond is owned by the active player. This is the likely explanation for the observed constructed-state hand-in failure; the internal guard was not instrumented.

The normal path is right-click `PlayerInput.npc_to_interact` (requiring range), `Main._on_npc_interact`, then `HUD.open_merchant`, which passes the current inventory, `character:<player.id>`, and `world.quest_flags` to the panel. The guardian's guaranteed `quest_diamond` loot is picked up for a living player as `character:<entity.id>` in `WorldSim`; the panel searches precisely its supplied owner. `Main` transfers inventory between persistent character ownership and live entity ownership for saves and reloads. `GameSession._spawn_in_zone` rebuilds the world on door travel, so owner and flag continuity should also be captured when testing the actual route rather than assumed.

`test/unit/test_floor1_ruin.gd` creates a simulation and panel directly, supplies the owner and flags explicitly, defeats the guardian with direct damage, and refreshes the panel directly. It does not exercise the right-click, HUD wiring, or travel/rebind path. It constructs `ItemDB` from the same data, so its expected successful hand-in also requires the sword definition to register; its result was not executed or inferred as passing.

## Remaining verification

In the playtest environment, repeat the fresh route through guardian victory and normal Tavi hand-in, then repeat from representative pre-change version-1 seeking and diamond-held saves and the affected save if obtainable. Record build and save provenance; quest flag, guardian spawn and entity IDs, diamond UID and owner, active player owner, item DB sword availability, and panel label/button enabled state immediately before and after clicking. Capture the first observed failure and whether the diamond is consumed or the flag changes. In team CI, run `tools/test.sh test/unit/test_floor1_ruin.gd`, interaction/travel and inventory/save coverage, and `tools/test.sh` with pinned Godot 4.7.2 and GUT 9.7.1. Do not treat this investigation as a fix.
