# Player locomotion design

These exports extend the standing design in [JGT-162](jgt-162-player-design.md); they do not change the runtime player. Each action and direction has a horizontal body sheet in `assets/characters/player_design/locomotion/`. Frames are 64 × 64, ordered left to right, with the ground anchor at (32, 60). Use nearest-neighbor filtering. Idle has five 240 ms frames (1200 ms); walk has eight 100 ms frames (800 ms). At 4 tiles/s, a walk cycle covers 3.2 tiles.

`frames.json` defines each sheet and every frame's right-hand grip, sword rotation, back-to-front order, and visibility. Translate the separate `weapons/steel.png` and, when listed in the order, `weapons/grip.png` by `grip - weapon_pivot`. The sword is upright in every pose; the grip position supplies its small sway. West draws the sword before the body, which masks the far arm and handle. The other directions draw the foreground grip over the sword. Frame zero is the walk contact pose; retain cycle phase through turns.

The contact sheets show the body and sword together on a neutral background. The animated previews use nearest-neighbor 4× scaling; their frame delays match the authored loops.

| Direction | Idle contact | Idle preview | Walk contact | Walk preview |
| --- | --- | --- | --- | --- |
| North | [Sheet](img/jgt-163/idle-north.png) | [Preview](img/jgt-163/idle-north.gif) | [Sheet](img/jgt-163/walk-north.png) | [Preview](img/jgt-163/walk-north.gif) |
| South | [Sheet](img/jgt-163/idle-south.png) | [Preview](img/jgt-163/idle-south.gif) | [Sheet](img/jgt-163/walk-south.png) | [Preview](img/jgt-163/walk-south.gif) |
| East | [Sheet](img/jgt-163/idle-east.png) | [Preview](img/jgt-163/idle-east.gif) | [Sheet](img/jgt-163/walk-east.png) | [Preview](img/jgt-163/walk-east.gif) |
| West | [Sheet](img/jgt-163/idle-west.png) | [Preview](img/jgt-163/idle-west.gif) | [Sheet](img/jgt-163/walk-west.png) | [Preview](img/jgt-163/walk-west.gif) |
