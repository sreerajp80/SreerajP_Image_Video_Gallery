# Editor: drawing tools line up with the photo (Markup, Hide, Masks, Crop)

**Status:** completed

## The issue

Seen on the Redmi (Android 10):

1. **Markup:** a line drawn on screen is saved in a different place. The saved line is shorter
   and shifted towards the middle. Measured: finger from x = 150 to 550 px on a 720 px wide
   preview; the saved line runs from about 204 to 500 px.
2. **Crop:** the crop box and its grid cover the whole grey preview area (grid lines at 240 and
   480 px = thirds of 720), not the photo (shown from x = 93 to 626 px).
3. **Crop, after a drag:** the preview shows the photo already cropped (zoomed in), but the crop
   box is still drawn as if it sat on the whole photo. So the box is moved over a picture it does
   not belong to.

### Cause

- The preview draws the photo with `BoxFit.contain`, so the photo sits in a smaller rectangle
  inside the preview area (grey bars at the sides or top/bottom).
- The tool overlays — `CropOverlay`, `MarkupCanvas`, `RedactionCanvas` (Hide),
  `SelectiveMaskOverlay` (Masks) — fill the **whole** preview area (`StackFit.expand` in
  `editor_preview_view.dart`). Each one turns finger positions into 0–1 fractions of **that**
  area (`LayoutBuilder` → `constraints.maxWidth/Height`).
- The renderer uses those fractions on the **photo**. So with grey bars, everything lands in the
  wrong place: 150 / 720 = 0.21 of the width, and 0.21 of the photo is the 204 px seen.
- The numbers above match this exactly, so I am confident of the cause. Hide and Masks were not
  tried on the phone, but they use the same pattern, so they have the same bug.
- For (3): the preview always applies the crop (`applyGeometry`), even while the Crop tool is
  open, but the crop box is in the coordinates of the uncropped photo.

## The fix

1. **Overlay sits exactly on the photo** (`lib/widgets/editor/editor_preview_view.dart`):
   new parameter `photoAspectRatio`. The overlay is placed in
   `Center(child: AspectRatio(aspectRatio: photoAspectRatio, child: overlay))`. That box has
   exactly the size and place of the `BoxFit.contain` photo. The four overlays need no change:
   they already work in fractions of their own box, which is now the photo.
   - If the shape of the photo is not known yet (first seconds after opening), the overlay is not
     shown, so nothing can be drawn in the wrong place. In practice this is the same few seconds
     the photo is still loading.
2. **Which shape** (`lib/screens/editor/image_editor_screen.dart`): the shape of the picture on
   screen:
   - when an edited preview is shown: its width / height (a draft has the same shape);
   - otherwise: the working photo's size from the render worker (already turned upright).
3. **Crop shows the whole photo while the Crop tool is open** (`image_editor_screen.dart`):
   while the active tool is Crop, the preview is rendered with the crop box set to the full photo
   (rotate, flip, straighten and tilt still apply). The crop box is drawn on top of that whole
   photo. When you switch to any other tool, the cropped result is shown as today. This is how
   most phone editors work.
   - Save is not affected: it always uses the real session, crop included.

## Files to change

- `lib/widgets/editor/editor_preview_view.dart` — `photoAspectRatio`, overlay box
- `lib/screens/editor/image_editor_screen.dart` — work out the shape; uncropped preview in Crop
- Tests:
  - `test/widgets/editor/editor_preview_view_test.dart` — on a 400 × 400 area with a 2:1 photo,
    the overlay is 400 × 200 and starts at y = 100; with no known shape, no overlay.
  - A test that a drag in the markup canvas, placed this way, gives the right fractions (e.g. a
    tap at the photo's left edge → x = 0, not 0.13).
  - A small test for the "crop preview" rule (Crop tool → full crop box in the preview request;
    other tools → the real crop).

## Security impact

None. Only where touches are measured and what the preview shows.

## Testing

1. `dart format`, `flutter analyze`, `flutter test`.
2. Dev debug build on the Redmi (Android 10), on the green-wall photo (portrait, with grey bars):
   - Markup: draw a line from one corner of the photo to the other → the saved line lies under the
     finger line, end to end.
   - Crop: the grid sits on the photo edges; drag a corner → the whole photo stays visible with the
     box on it; switch to Tune → the cropped result shows.
   - Hide: draw a box over the router → the blur lands on the router.
   - Masks: move a mask → the effect follows the handle.
3. Stop Gradle daemons after the build.
