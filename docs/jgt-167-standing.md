# Standing body study

The four body-only PNGs in `docs/img/jgt-167/standing/` are staged artwork. They are not wired into the game; publish them only with the corresponding finished recovery and body set. The shipped standing images remain the baseline. `tools/jgt_167_standing.py` reproduces the images and review sheets from the repository root using Pillow.

[Palette](img/jgt-167/palette.png) · [Proportion proof](img/jgt-167/proportions.png) · [Native-size, enlarged, and sword comparison](img/jgt-167/comparison.png)

Each cell is 64×64, with visible pixels from y=6 through y=59, a sole boundary and ground anchor at (32, 60), and four transparent rows below it. The comparison uses nearest-neighbor enlargement and the unchanged idle frame 0 sword, grip mask, pivot, position and draw order from `locomotion/frames.json`. The staged bodies are independent drawings, including separate east and west profiles.

The frozen east grip is at (40, 39), while the visible near hand is around (31, 39); the west socket is at (44, 39), while the near hand is around (33, 39). Both profiles therefore show a visibly detached sword or grip. North and south place the frozen grip over the hand but need review alongside the eventual recovery set. These are integration conflicts, not permission to change the frozen attachment or publish the staged bodies.

Landmarks in the proof use pixel boundary coordinates, so segment lengths are differences between y coordinates. The anatomical crown is estimated under the hair, the chin under hair or at the jaw, the waist at the shirt hem, and the crotch at the pants split; profile and rear landmarks are inferred from the shared pose. A pixel of landmark uncertainty is significant at this scale. Standing height for these ratios is crown to soles and excludes projecting hair; visible height including spikes is 54 px.

| Measurement | Shipped | Staged | Change |
| --- | ---: | ---: | ---: |
| Crown / chin / waist / crotch / soles, y | 13 / 28 / 42 / 50 / 60 | 12 / 23 / 36 / 40 / 60 | — |
| Crown to chin | 15 px | 11 px | -26.7%; target -10–15% |
| Chin to waist | 14 px | 13 px | -7.1%; target +10% torso |
| Chin to crotch | 22 px | 17 px | -22.7% |
| Crotch to soles | 10 px | 20 px | +100% |
| Crown to soles | 47 px | 48 px | +2.1% |
| Leg share, crotch to soles / crown to soles | 21.3% | 41.7% | +95.8% relative; target +15–20% |
| Anatomical head heights | 3.13 | 4.36 | target 4–4.5 |

The percentage targets cannot all be met by these landmark estimates at the fixed ground anchor while prioritizing the approved head ratio. The recorded departures make that tradeoff explicit. The profiles have intentionally narrow overlapping legs and arms, and their silhouette and facial details should be checked again when the attachment and matching recovery artwork are integrated.
