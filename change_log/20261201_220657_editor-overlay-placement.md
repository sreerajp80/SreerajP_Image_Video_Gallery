# Editor: drawing tools line up with the photo

Implements plan: `plans/20261201_215912_editor-overlay-placement.md`

## What changed

- `lib/widgets/editor/editor_preview_view.dart`
  - New `photoAspectRatio`. The tool overlay (Crop, Markup, Hide, Masks) is now placed in
    `Center(AspectRatio(...))`: the same box `BoxFit.contain` gives the photo. So the overlays
    measure touches in fractions of the photo, not of the whole preview area with its grey bars.
    The four overlay widgets themselves did not change.
  - While the shape is unknown, the overlay is not shown.
  - When no preview pixels are given, the photo itself is shown instead of an old kept picture
    (which could have the wrong shape after switching between Crop and another tool).
- `lib/core/domain/editor/editor_preview_rules.dart` — new, pure:
  - `previewSessionFor`: with the Crop tool open, the preview leaves out the crop box (turns,
    flips, straighten and tilt still apply), so the whole photo is shown with the box on it.
  - `aspectRatio`: the shown preview's shape, else the working photo's (from the render worker).
- `lib/screens/editor/image_editor_screen.dart` — uses both rules; keeps the last preview only for
  the same mode (whole vs cropped); the compare button and busy spinner follow the preview session.

**One change from the plan:** the two rules were put in a small pure class in
`core/domain/editor/` (not in the screen), so they could be unit tested.

## Tests

- `test/core/domain/editor/editor_preview_rules_test.dart` — new: crop box left out only with the
  Crop tool open (turn kept); shape from the shown preview, else the photo, else null.
- `test/widgets/editor/editor_preview_view_test.dart` — a 2:1 photo in a 400 × 400 area puts the
  overlay at 400 × 200 from y = 100; a 1:2 photo at 200 × 400 from x = 100; no overlay while the
  shape is unknown; a markup drag from the photo's left edge to its right edge gives x = 0 → 1.
- `flutter analyze`: no issues. `flutter test`: all 2708 pass.

## Checked on the test phone (Redmi, Android 10), dev debug build, green-wall photo

Gradle daemons stopped after the build.

| Test | Result |
|---|---|
| Crop grid | **Pass**: grid edges on the photo (x ≈ 95–625), lines at thirds of the photo |
| Crop drag | **Pass**: whole photo stays visible, box moves in, outside darkened |
| Switch Crop → Tune | **Pass**: the cropped result shows |
| Markup line, corner to corner | **Pass**: one line, exactly under the finger path (before: two lines) |
| Hide (blur) box over the router | **Pass**: the blur lands exactly in the dragged box |
| Masks | Not tested on the phone (same overlay box, covered by the placement test) |

## Found but not changed

- The Hide panel says "1 areas hidden" (plural for one).
- Markup lines in the rendered picture look slightly jagged compared with the live stroke
  (the renderer draws without smoothing). Cosmetic.
