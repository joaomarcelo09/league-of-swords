# Layered player appearance

New Game and Continue use the complete 128px player renderer. The existing `-- --character-128` argument selects the same renderer. Pass `-- --character-legacy` to exercise the previous 64px renderer. The 128px flag takes precedence when both are present.

The layered renderer uses nearest sampling at a world scale of 0.625 with a (64, 120) ground anchor. It selects Default, Wayfarer, Workshop or Surveyor and updates armor and weapon art from the live equipment slots. Strike effects retain their original world size.

If a required 128px outfit layer or manifest is invalid, the game warns with the affected outfit and resource and tries the previous complete outfit. Further fallbacks are the previous default outfit, the stacked player sheets when the previous renderer is unavailable, and the diamond marker when no body art can be loaded. An invalid optional weapon uses the default blade. An invalid armor or outfit detail hides the complete armor overlay. These choices affect presentation only.

The images in `img/jgt-176` document the original candidate review. The town images use the camera zoom of that review. The combat images show a cinder bat and an active swing. The attack images isolate the third attack frame, and `grips.png` shows the first idle frame in south, north, east and west order at 2× source resolution. The current launch comparison uses the [JGT-22 verification procedure](../tools/verify_jgt22.md).
