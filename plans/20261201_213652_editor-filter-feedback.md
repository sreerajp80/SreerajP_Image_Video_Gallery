# Editor: show that a filter is being applied, and show it faster

**Status:** completed

## The issue

Reported by the user, then measured on the Redmi (Android 10) with a screenshot every second:

1. **No feedback.** A filter tile is highlighted at once, but the photo changes only 1–2 s later.
   Nothing on the screen says "working". `image_editor_screen.dart` shows `pixels ?? _lastPreview`
   (the last finished picture) and never uses `preview.isLoading`. So it looks broken.
2. **A second tap waits.** `EditorRenderWorker` draws one preview at a time and cannot stop one
   already running. A tap on Sepia while Mono is being drawn waits for Mono, then for itself:
   up to twice the wait.
3. **"Old result appears late".** Most likely the timing above: Mono's picture lands just as the
   user, thinking nothing happened, taps Sepia. In the test the final picture was always the newest
   filter; I could not make it stay on a wrong filter.

## The fix

### A. A busy sign (fixes 1)

- `EditorPreviewView` gets a new `isBusy` flag. When true, a small round spinner is shown in a
  corner of the photo (top right, over the photo, about 28 dp, with a soft dark circle behind it
  so it shows on light and dark photos). The old picture stays under it, so nothing blinks.
- The spinner has a screen-reader label "Applying edit" (new string `labelEditorApplying` in
  `app_en.arb`, `app_ml.arb`, `app_sa.arb`).
- `image_editor_screen.dart` sets `isBusy` while the preview is loading or while only the quick
  draft (below) is shown.

### B. A quick draft first, then the sharp picture (fixes 1 and 2)

- **Worker** (`editor_render_worker.dart`): at start-up it also keeps a small copy of the working
  photo, one third of the size (about 240 px on the Redmi, so about 1/9 of the pixels). Each request
  now runs in two steps, sent as two separate messages to the isolate:
  1. **draft**: render on the small copy, send it back at once;
  2. **final**: render on the normal working copy.
  Between the two steps the main side checks for a newer request. If there is one, the final step
  of the old request is **skipped** and the newer request's draft starts. So a quick second tap
  waits at most for one small draft, not a whole full render.
- `render(...)` returns a `Stream<RenderedPixels>` (draft, then final) instead of one `Future`.
  A request replaced by a newer one just ends its stream.
- **`RenderedPixels`** gets `isDraft` (true for the small one).
- **Provider** (`editor_providers.dart`): `editorPreviewProvider` becomes an autoDispose
  `StreamProvider` that passes on the worker's stream. The screen code that reads `.value`,
  `.hasError` and `.isLoading` stays the same.
- **Drawing:** `EditorPreviewView` already draws with `BoxFit.contain`, so the small draft is
  stretched to the same place on screen. It looks a little soft for a moment, then sharp.
- **Constant:** `AppConstants.editorDraftPreviewDivisor = 3`.
- **Save is not touched.** Save still renders from the full original.

Side benefit: dragging a slider will mostly show quick drafts while the finger moves and one sharp
picture when it stops, which should also feel smoother.

Honest downsides:
- The draft is visibly soft for a fraction of a second. I think that is far better than no change.
- A few edits are drawn in sizes relative to the photo (markup lines, watermark text). They are
  stored as fractions, so the draft should look the same, just softer. I will check markup and
  watermark on the phone.
- More moving parts in the worker. The tests below cover the skip logic.

## Files to change

- `lib/models/editor/rendered_pixels.dart` — `isDraft`
- `lib/services/editor/editor_render_worker.dart` — small copy, two-step jobs, skip rule, stream
- `lib/providers/editor_providers.dart` — `editorPreviewProvider` as a `StreamProvider`
- `lib/screens/editor/image_editor_screen.dart` — pass `isBusy`
- `lib/widgets/editor/editor_preview_view.dart` — the spinner
- `lib/core/constants/app_constants.dart` — `editorDraftPreviewDivisor`
- `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` — `labelEditorApplying` (+ generated files)
- Tests:
  - `test/services/editor/editor_render_worker_test.dart` — draft comes before final and is
    smaller; final has the full size; a newer request skips the older final; close ends streams.
  - `test/providers/editor_providers_test.dart` — preview provider gives draft then final.
  - `test/widgets/editor/editor_preview_view_test.dart` — spinner shown when `isBusy`, hidden
    when not, with its label.

## Security impact

None. No new permission, package, file or network use. Only in-memory preview drawing.

## Testing

1. `dart format`, `flutter analyze`, `flutter test`.
2. Dev debug build on the Redmi (Android 10) only. With timed screenshots: tap a filter → spinner at
   once, soft picture within about 0.3 s, sharp picture after. Tap Mono then quickly Sepia → ends
   on Sepia, without first waiting for Mono's sharp picture. Drag a Tune slider. Try Markup and
   Watermark to check the draft looks right.
3. Stop Gradle daemons after the build.
