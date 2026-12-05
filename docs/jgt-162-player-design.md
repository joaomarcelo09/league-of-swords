# Default player standing design

These are design assets, not runtime replacements. `assets/characters/player_design/standing/` contains independently drawn north, south, east and west bodies. `weapons/steel.png` is the separate sword; `weapons/grip.png` is a foreground right-hand overlay. The existing player appearance and shared layout remain in use.

## Frame contract

Each source is a transparent 64 × 64 PNG at one source pixel per world pixel. The body occupies y=5–59; its feet-centered ground anchor is (32, 60), measured from the top-left pixel corner, with +x right and +y down. Place that anchor at the actor's ground position and sort by that position. On the existing centered sprite convention this corresponds to offset (0, -2), before any parent positioning. Use nearest-neighbor filtering, no mipmaps, and integer pixel placement. The tile size is 32 × 32. Keep this canvas and anchor for future action/direction frames; add transparent padding only if an action requires it, adjusting the anchor accordingly.

The steel sword and grip use the same 64 × 64 canvas. The sword is authored pointing up at 0°; its pivot and grip are (32, 35), its tip is at y=9 and its pommel ends at y=39. Its 31-pixel length is 56% of the 55-pixel standing body. Position the sword by matching its pivot to the pose's grip. No runtime rotation is needed for these standing examples.

| Direction | Right-hand grip | Rotation | Back-to-front order | Visibility |
| --- | --- | --- | --- | --- |
| North | (42, 39) | 0° | body, sword, grip | Sword screen-right; foreground hand covers handle. |
| South | (22, 39) | 0° | body, sword, grip | Sword screen-left; foreground hand covers handle. |
| East | (40, 39) | 0° | body, sword, grip | Near arm and sword in front; foreground hand covers handle. |
| West | (44, 39) | 0° | sword, body | Far arm and sword pass behind the torso; body provides the occlusion mask. |

Coordinates refer to the pose canvas; translate the weapon and grip by `grip - (32, 35)`. A replacement sword must use the same pivot or provide its own pivot metadata. Future angled poses should use authored pixel rotations and a foreground hand mask as needed, not interpolated rotation. This contract does not implement equipment swaps or animation.

## Palette

Upper-left light: outline `#171923`; hair `#20232d`, `#343946`, `#4a5260`; skin `#b76f55`, `#df9b73`, `#f3bb8d`; shirt `#292d36`, `#404550`; pants `#333843`, `#515663`; boots `#1c222d`, `#38434e`; steel `#70808a`, `#9babb1`, `#c4ced0`, `#edf3e8`.

## Visual review

- [Current player at default zoom](img/jgt-162/current-player.png) is a playable capture from `tools/screenshot.sh` at 1× camera zoom.
- [Scale comparison](img/jgt-162/scale-comparison.png) is a 1:1 crop of that capture. Left to right: north, south, the existing player, east, west, and an existing ash stalker frame. The new poses and enemy are composited onto the capture for comparison; they are not gameplay screenshots. The tiled ground remains at native size.
- [Standing grips at 4×](img/jgt-162/standing-4x.png) uses nearest-neighbor enlargement over a checkerboard; the checkerboard shows the full 64 × 64 frame and its transparent padding. Left to right: north, south, east, west.
