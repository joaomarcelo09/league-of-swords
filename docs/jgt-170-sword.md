# JGT-170: black clipped-tip sword

The staged [source sword](img/jgt-170/sword-source.png) is a 64×64 transparent image with pivot (32, 35). Its full pommel-to-tip span is 23 native pixels along the source axis, from row 30 through row 52 inclusive. Against the approved standing body's 54-pixel height, this is 42.6%. The [measurement proof](img/jgt-170/measurement-native.png) shows the source at native size and at 2×; the clip removes only one corner of the blade.

The separate [ready-pose sword](img/jgt-170/sword-ready.png) is drawn directly on the diagonal, rather than rotated at runtime. Its pivot is also (32, 35); a horizontal flip produces the left-facing variant. The diagonal pommel and tip centers are separated by 16 pixels in each axis (approximately 22.6 pixels along the axis).

The [four native-size composites](img/jgt-170/standing-native.png), [4× composites](img/jgt-170/standing-4x.png), [grip crops](img/jgt-170/grips-6x.png), and [west occlusion crop](img/jgt-170/west-occlusion-8x.png) use the approved JGT-167 standing bodies without changing them. North and south use the anatomical right hand; east is near-side; west places the weapon behind the body. The individual transparent composites are in `img/jgt-170/standing/`.

For these proofs, the hand positions are north (41, 38), south (22, 38), east (31, 38), and west (33, 38). Foreground hand pixels overlap the grip in the first three directions; the west body occludes the weapon. These positions and layers are proof-only and need integration with the eventual animation sockets in JGT-171. The original runtime weapon, grip mask, animation metadata, and gameplay remain unchanged.

Regenerate the staged images with `python tools/jgt_170_sword.py` and Pillow installed.
