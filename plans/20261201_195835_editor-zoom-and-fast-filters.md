# Editor: pinch-to-zoom, faster filters, filter previews with the original

**Status:** completed

## The issue

The owner reported three things about the photo editor:

1. The photo in the editor cannot be zoomed in or out with a pinch.
2. Filters take a long time to apply.
3. It would be better to see a preview of each filter, next to the original photo.

What the code does today:

- `lib/screens/editor/image_editor_screen.dart` shows the preview with a plain `Image.memory`.
  There is no `InteractiveViewer` around it, so a pinch does nothing. The viewer screen and the
  compare screens already use `InteractiveViewer`; the editor never got one.
- Every preview render (`editorPreviewProvider` in `lib/providers/editor_providers.dart`) sends
  the **full original file** to `ImageRenderPipeline.render`. That method:
  1. decodes the whole photo with the pure-Dart `image` package (a 50 MP phone photo is
     50 million pixels, decoded without hardware help),
  2. runs crop, redaction, masks, tone, filter, markup and watermark on **every** pixel of it,
  3. only at the very end shrinks the result to 1080 px.
  So each filter tap does a full-resolution decode and a full-resolution pixel loop, just to
  show a 1080 px picture. This is the main reason filters feel slow. A 1080 px image has about
  1.2 million pixels — about 40 times less work than a 50 MP one.
- The filter strip (`lib/widgets/editor/filter_preset_strip.dart`) is text chips only. A code
  comment even says "which the strip's thumbnails are showing", but there are no thumbnails.
- There is no way to compare the edit with the original photo.

## The fix

### A. Faster previews (the main fix)

1. Add `editorPreviewSourceProvider` (in `editor_providers.dart`). Once per editor session it
   decodes the original **one time** in a background isolate, shrinks it so the longest side is
   `editorPreviewMaxSide` (1080), and keeps those small bytes.
2. `editorPreviewProvider` renders from these small bytes instead of the full original. The
   full original is still used for **Save**, so the saved file keeps full quality.
3. Add a small `ImageRenderPipeline.prepareSource(bytes, maxSide)` method (decode + shrink +
   encode as high-quality JPEG; PNG if the photo has transparency), and run it through
   `compute` like the render.

Why this is safe: crop rects, markup points, stroke widths, text size, watermark size and blur
radius are all stored as fractions of the image size, not fixed pixels. So a 1080 px preview looks
the same as the full-size save, only smaller. One small difference: the blur radius has a
minimum of 2 px and a maximum of 40 px, so very strong blur may look a little different in the
preview than in the saved file. This is the same kind of gap every phone editor has.

### B. Filter previews with the original

1. Add `filterThumbnailsProvider`: from the small source, it makes a tiny (about 160 px) copy
   and renders **each filter once** on it in a background isolate. Result: one small image per
   filter. It is computed once when the Filters tool is opened, not on every tap.
2. `FilterPresetStrip` shows each filter as a small square picture with its name under it (the
   "Original" tile is the photo itself). The selected one gets a coloured border. Each tile keeps
   its label, so screen readers still work.
3. Add a **"Hold to see original"** button on the preview (an eye / compare icon, bottom right
   of the photo). While the user holds it, the preview shows the original photo; on release it
   shows the edit again. It works in every tool, not only Filters. Icon-only, so it gets a
   localized tooltip.

### C. Pinch-to-zoom

1. Wrap the preview image in an `InteractiveViewer` (min scale 1, max scale 5), with a
   `TransformationController` owned by the screen state.
2. Zoom is turned on for the tools that have **no drawing layer** on the photo: Tune, Filters,
   Watermark. For Crop, Markup, Redact and Masks, one-finger drags already mean "draw" or "move
   the crop box", so zooming there would fight with those gestures. When the user switches to one
   of those tools, the zoom resets to 1×.
3. Double-tap toggles between 1× and 2.5× (same as the viewer).
4. The zoom level is kept when a new preview render arrives (the image size on screen does not
   change, so the zoom stays on the same spot).

Honest note: zoom while drawing (markup, redaction) would also be useful, but it needs the
drawing layers to map points through the zoom. That is a bigger change; I suggest it as a later
step, not now.

### D. Text (all three languages)

New ARB keys in `app_en.arb`, `app_ml.arb`, `app_sa.arb` (with `@` descriptions in English):

- `tooltipEditorHoldOriginal` — "Hold to see original"
- `labelA11yFilterPreview` — screen-reader label for a filter tile, e.g. "{name} filter"

Malayalam and Sanskrit text will be written using the language pack glossary. **The Sanskrit
text needs your review**, as the rules say.

## Files to change

- `lib/screens/editor/image_editor_screen.dart` — `InteractiveViewer`, zoom controller, hold-to-compare button.
- `lib/providers/editor_providers.dart` — `editorPreviewSourceProvider`, `filterThumbnailsProvider`, preview uses small source.
- `lib/services/editor/image_render_pipeline.dart` — `prepareSource` + background entry point; thumbnail render helper.
- `lib/widgets/editor/filter_preset_strip.dart` — picture tiles instead of text chips.
- `lib/core/constants/app_constants.dart` — `editorFilterThumbSide` (160), editor max zoom.
- `lib/l10n/app_en.arb`, `lib/l10n/app_ml.arb`, `lib/l10n/app_sa.arb` — two new keys; then `flutter gen-l10n`.
- `test/services/editor/image_render_pipeline_test.dart` — tests for `prepareSource` (shrinks, keeps aspect ratio, small photo untouched, bad bytes throw `ImageRenderException`).
- `test/providers/` — test that the preview uses the small source and that thumbnails are made once per filter.
- `test/widgets/editor/` — filter strip shows one tile per filter and calls back on tap.

## Security impact

None. No new permission, no new package, no network, no new file written. The original photo
is still never changed; Save still writes a new copy.

## Testing

1. `flutter analyze`, `flutter test`, `dart format .`.
2. Install the **dev** flavor on the **Redmi test phone only**. Open a large camera photo,
   check: pinch zoom in Tune/Filters/Watermark, zoom resets in Crop, filter tiles appear,
   tapping a filter is quick, "hold to see original" works, Save still gives a full-size file.
3. The personal phone is not used for testing.
4. Stop Gradle daemons after the build.

## Not in this plan (noticed in passing)

- The crop / markup layers take the size of the whole preview box, while the photo is drawn
  "fit inside" that box. If the photo's shape is different from the box, the drawing layer may not
  line up with the photo edges. I will check this on the Redmi during testing and tell you; any
  fix would be a separate plan.
