# Editor: make filters and filter pictures fast on low-end phones

**Status:** completed

## The issue

After the first speed fix (`plans/20261201_195835_editor-zoom-and-fast-filters.md`), the owner
reports on the low-end test phone:

1. Applying a filter is still slow.
2. The filter pictures on the strip take a long time to appear.

What the code does today, for **every** filter tap or slider move:

1. `compute(...)` starts a **new** background isolate (a separate Dart worker).
2. The 1080 px preview JPEG is copied into it and **decoded again** in plain Dart.
3. Every pixel is changed through the `image` package's per-pixel iterator (`for (final pixel in
   image)`), which costs several method calls per pixel.
4. The result is **encoded to JPEG** in plain Dart, copied back, and then Flutter **decodes that
   JPEG again** to show it.

Only step 3 is the real work, and even that is slower than it needs to be. Steps 1, 2 and 4 are
repeated on every tap.

The preview is also 1080 px on its long side, which is bigger than the photo area on a 720 px
wide phone, so the phone does more work than the screen can show.

Filter pictures:

- They wait for the 1080 px working copy, which takes a few seconds to make on the test phone,
  before they can even start.
- They are made only when the Filters tab opens, and thrown away when the user leaves the tab, so
  they are made again each time.

## The fix

### A. One long-lived render worker (biggest win)

- New `EditorRenderWorker` (`lib/services/editor/editor_render_worker.dart`). When the editor
  opens it starts **one** isolate, sends it the working copy **once**, and the isolate decodes it
  **once** and keeps it.
- Each render after that sends only the edit (a small JSON string, plus the watermark logo bytes
  only when the logo changes). The worker copies its kept image, runs the same
  `ImageRenderPipeline` stages, and sends back **raw pixels** (no JPEG encode).
- "Newest wins": if more edits arrive while it is busy, only the latest one is rendered next. The
  in-between ones are skipped, so fast slider moves never pile up.
- The worker is closed when the editor closes.

### B. Show raw pixels directly

- The preview widget turns the raw pixels into a picture with Flutter's
  `decodeImageFromPixels` and draws it with `RawImage`. No JPEG decode step.
- Hold-to-compare keeps working; the original is shown from the working copy as today.

### C. Right-size the preview

- The working copy's long side is set from the real photo area on screen (its size in physical
  pixels), kept between 480 and 1080 px. On the test phone that is about 720 px: roughly half the
  pixels of today.

### D. A faster pixel loop

- `applyToneAndFilter` (and the HSL and mask passes, which use the same slow iterator) work
  directly on the image's byte buffer for normal 8-bit RGB/RGBA photos, using the same lookup
  tables. Other image formats keep the current code path, so nothing breaks for them.
- The maths does not change, so the existing pipeline tests must still pass unchanged. A new test
  checks the fast path and the old path give the same pixels.

### E. Filter pictures that are ready at once and stay ready

- Made from the gallery's own small thumbnail (`thumbnailProvider`, already cached for the
  timeline), not from the working copy, so they do not wait for the big decode.
- Started as soon as the editor opens, in the background, and kept for the whole editor session,
  so opening the Filters tab again is instant.

## Files to change

- `lib/services/editor/editor_render_worker.dart` (new)
- `lib/services/editor/image_render_pipeline.dart` — raw-pixel result; fast byte loop
- `lib/services/editor/hsl_service.dart`, `lib/services/editor/selective_mask_service.dart` — fast byte loop
- `lib/providers/editor_providers.dart` — worker provider tied to the editor's life; preview uses
  it; thumbnails from `thumbnailProvider`, kept alive for the session
- `lib/widgets/editor/editor_preview_view.dart` — draw raw pixels
- `lib/screens/editor/image_editor_screen.dart` — pass the photo area size; start thumbnails early
- `lib/core/constants/app_constants.dart` — `editorPreviewMinSide` reuse (480), worker timeouts
- Tests: `test/services/editor/editor_render_worker_test.dart` (new: renders, newest-wins,
  closes), `test/services/editor/image_render_pipeline_test.dart` (fast path = old path),
  provider and widget tests updated.

## Security impact

None. No new permission, package, network or file. The worker is an in-app Dart isolate.

## How I will measure

Before changing anything, add a short timing log (debug only, through `AppLogger`, no photo data)
around a filter render on the test phone, to record the "before" number. Then compare after. The
goal is a filter tap showing in well under half a second on the test phone. Honest note: I expect a
large gain from A–C, but I cannot promise the exact number on this phone until it is measured.

## Testing

1. `flutter analyze`, `flutter test`, `dart format .`.
2. Profile build on the **Redmi only**: time a filter tap before/after; open Filters, leave, open
   again; slider drag stays smooth; hold-to-compare; Save still full size.
3. Stop Gradle daemons. Do not change the phone's rotation settings.

## Not in this plan

- Making Save itself faster (about 25 s on the test phone for a 13 MP photo).
- A GPU (shader) based preview. It would be the fastest, but it is a much bigger change and the
  tone curves and masks would need to be rewritten as shaders.
