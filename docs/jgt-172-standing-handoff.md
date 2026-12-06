# Standing poses and sword attachments

The four poses are staged in `assets/characters/player_design/staged_standing/`; they are not referenced by runtime code. The artwork was redrawn using generated directional bodies informed by `char-style.png` and the frozen preview, then composed with separate swords and hand overlays. The frozen preview itself is not included as a production layer.

Each direction has editable `body`, `sword` and `hand` PNG layers and a flattened composite, all 128 × 128 with hard alpha. The metadata lists each layer, its socket, sword pivot, and back-to-front order. Coordinates use the top-left as (0, 0), with x right and y down. The sword layers are already positioned in canvas coordinates; align their listed pivot with the socket if repositioning them. The hand image contains the pixels that cover the handle; for east, the left hand and sword are on the far side and the body provides the occlusion, so the hand overlay is not drawn. South, north and west draw the hand above the sword. The weapon is held in the character's left hand: screen-right from the front and screen-left from the back.

The standing bodies occupy 108 source pixels vertically and end at the common ground line y=120. Place source anchor (64, 120) at the actor origin and draw at scale 0.5, corresponding to the existing world anchor (32, 60). Use nearest sampling without mipmaps. The sword's pommel-to-tip centerline is approximately 48 source pixels, or 44.5% of standing height, and points about 45 degrees down and out. Its tip is clipped.

After editing any layer or metadata, rebuild the flattened composites and proofs with:

```sh
uv run --no-project --with pillow python tools/gen_jgt_172_standing.py
```

Review `docs/img/jgt-172/game-zoom.png` and `enlarged.png` at 100%; their order is south, north, east, west. The checkerboard and ground line appear only in the proofs. Verify the four 128 × 128 source layers and composites retain alpha values 0 and 255, feet align with the ground line, the left hand sits on the handle in each view, and the far-side east sword is occluded by the body. The previews are composites, not gameplay captures.
