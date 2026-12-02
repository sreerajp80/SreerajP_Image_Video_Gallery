# Editor: faster filters and filter pictures

Implements plan: `plans/20261201_204117_editor-filter-speed.md`

## What changed

### A. One long-lived render worker

- New `lib/services/editor/editor_render_worker.dart`. One isolate per editor session. It decodes
  the working copy once and keeps it. Each render sends only the edit (JSON) and gets raw pixels
  back. While a render runs, only the newest waiting request is kept; the ones in between resolve
  to null. A bad render does not end the worker. The worker closes with the editor.
- `lib/providers/editor_providers.dart` — new `EditorImageKey` (photo + working-copy size) and
  `editorRenderWorkerProvider`. `editorPreviewProvider` now returns `RenderedPixels` from the
  worker. The 120 ms wait before each render is removed (`editorPreviewDebounceMs` deleted): the
  newest-wins rule already stops fast slider moves from piling up.

### B. Raw pixels on screen

- New model `lib/models/editor/rendered_pixels.dart`.
- `lib/widgets/editor/editor_preview_view.dart` turns the pixels into a picture with
  `decodeImageFromPixels`, draws it with `RawImage`, keeps the old picture until the new one is
  ready, and frees old pictures. Before any edit, and while the compare button is held, the
  original is shown as before.

### C. Right-sized working copy

- `lib/screens/editor/image_editor_screen.dart` picks the working-copy size once, from the screen's
  short side in physical pixels, kept between 480 (`editorPreviewSmallestSide`, new) and 1080.
  On the test phone this is 720 px instead of 1080.

### D. Faster pixel work

- `lib/services/editor/pixel_buffer.dart` (new) — `rawRgbBytes` gives the plain 8-bit RGB/RGBA
  buffer when the image has one.
- `image_render_pipeline.dart` — the tone/filter loop walks that buffer directly (other formats
  keep the old per-pixel loop). The per-pixel maths moved into one `_PixelShader` class used by
  both loops, with integer clamping instead of `num.clamp`. New `renderImage` (all stages on a
  decoded image) and a fast `toRgba` (about 15 ms → 1 ms per render on the PC).
- `tone_adjustment_service.dart` — `applyColorInto` / `applyColorSanitizedInto` write into a
  reused buffer instead of making a list per pixel; `clampByte` helper. `applyColor` keeps its
  old behaviour for other callers.
- `hsl_service.dart` — same fast buffer loop, sharing one per-pixel function with the old loop.
- **Not done:** the selective-mask loop still uses the per-pixel iterator. It only runs when a
  mask exists, never for filters.

### E. Filter pictures

- `filterThumbnailsProvider` now makes the pictures from the gallery's cached thumbnail
  (`thumbnailProvider`), falling back to the original when there is none. The editor screen starts
  it as soon as it opens and keeps it for the whole session.

### Other

- `lib/widgets/editor/filter_preset_strip.dart` — the panel scrolls instead of drawing the
  strength slider over the tool bar in landscape (a problem the taller tiles from the first speed
  change caused).

### One change from the plan

- The plan said to add a timing log through `AppLogger`. That logger writes through
  `dart:developer`, which does not show in the phone's logcat, so it could not give numbers from
  the phone. Measurements were done instead with a benchmark script kept outside the repository
  (run on the PC) and with on-phone screen grabs. No timing code was added to the app.

## Measurements

PC, 13 MP test photo, per filter tap (median of 10):

| | Time |
|---|---|
| Before (new isolate, 1080 px, JPEG encode; Flutter's JPEG decode not counted) | about 117 ms |
| After, 1080 px | about 93 ms |
| After, 720 px (the test phone's size), raw pixels | about 38 ms |

Test phone (low-end, Android 10), from tap to the photo area changing, from screen grabs that
each take about 0.4 s, so these are rough:

- Before: about 0.9–1.4 s.
- After: Cool, Warm and Original changed before the first grab (under about 0.4–0.5 s);
  Vintage between 0.76 and 1.2 s.
- Filter pictures were already on screen when the Filters tab opened.

## Tests

- New `test/services/editor/editor_render_worker_test.dart` — raw pixels, the kept photo is not
  changed by a render, newest wins, unreadable photo fails to start, closed worker returns null.
- `test/services/editor/image_render_pipeline_test.dart` — the fast loop and the general loop give
  the same pixels for every filter; `toRgba` byte order.
- `test/providers/editor_providers_test.dart` — working-copy size, preview is raw pixels, nothing
  rendered before an edit, filter pictures from the gallery thumbnail and the fallback.
- `test/widgets/editor/editor_preview_view_test.dart` — updated for raw pixels.
- `flutter analyze`: no issues. `flutter test`: all 2679 tests pass.

## Not checked on the phone

- Save after these maths changes (covered by the pipeline tests, which compare exact pixels).
- A real two-finger pinch (covered by the widget test).
