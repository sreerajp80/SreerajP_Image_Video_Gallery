# Editor: busy spinner and quick draft preview

Implements plan: `plans/20261201_213652_editor-filter-feedback.md`

## What changed

- `lib/services/editor/editor_render_worker.dart`
  - At start-up the isolate also keeps a small copy of the working photo (one third per side). No
    small copy when its longest side would be under 64 px.
  - Each request runs in two steps sent as two messages: **draft** (small copy), then **sharp**
    (working copy). After the draft, if a newer request is waiting, the sharp step is skipped and the
    newer request's draft starts.
  - New `renderSteps(...)` returns a `Stream<RenderedPixels>` (draft, then sharp). A replaced
    request's stream simply ends. `close()` ends all streams.
  - `render(...)` is kept as a helper that returns only the sharp picture (null if skipped).
- `lib/models/editor/rendered_pixels.dart` — `isDraft`.
- `lib/providers/editor_providers.dart` — `editorPreviewProvider` is now an autoDispose
  `StreamProvider` that passes on `renderSteps`.
- `lib/screens/editor/image_editor_screen.dart` — `isBusy` = something is edited, no error, and the
  preview is loading or only the draft is in.
- `lib/widgets/editor/editor_preview_view.dart` — `isBusy` shows a 36 dp spinner on a dark round
  backing at the top right of the photo, over the old picture. Screen-reader label "Applying edit"
  (live region).
- `lib/core/constants/app_constants.dart` — `editorDraftPreviewDivisor = 3`,
  `editorDraftPreviewMinSide = 64`.
- `lib/l10n/app_en.arb`, `app_ml.arb`, `app_sa.arb` — `labelEditorApplying` (+ generated files).
  The Malayalam and Sanskrit texts are my translations; please check them.

**Changes from the plan:**
- `render()` was kept (now built on `renderSteps()`) instead of being replaced, so its callers and
  tests did not all need rewriting.
- Added `editorDraftPreviewMinSide`, so tiny photos skip the pointless draft step.

## Tests

- `editor_render_worker_test.dart` — draft first (100 × ~67 for a 300 × 200 photo) then sharp
  (300 × 200); a newer request skips the older one's sharp step; tiny photo and `draftDivisor: 1`
  give only the sharp picture; after close the stream is empty. The old "several waiting requests"
  test now expects the first request to be null too (its sharp step is skipped by design).
- `editor_providers_test.dart` — the preview gives a draft (side / 3) and then the sharp picture.
- `editor_preview_view_test.dart` — spinner and its label shown when busy; none when not.
- `flutter analyze`: no issues. `flutter test`: all 2696 pass.

## Checked on the test phone (Redmi, Android 10), dev debug build

Gradle daemons stopped after the build.

- **Spinner:** shows at once after a tap, over the old picture, and goes away when the sharp
  picture is in. Seen for filters and for the Exposure slider.
- **Skip rule:** Mono → then Sepia and Vintage tapped quickly: a brownish draft with the spinner,
  then the sharp Vintage about 2 s after the taps. It did not wait for Sepia's sharp picture.
- **First edit after opening:** about 4 s before the first change (the worker is still loading the
  photo). The spinner now shows during this time, so it no longer looks broken.
- **Not measured:** how fast the draft alone appears. Each phone screenshot takes about 1.5 s, and
  Mono was fully done by the second one. Note: this is a debug build, which runs Dart much slower
  than the release build.

## Found but not changed

- **Markup lines land in the wrong place.** On a portrait photo with grey bars at the sides, the
  line drawn on screen and the line rendered into the photo differ: the rendered one is shorter and
  shifted. The numbers fit the touch position being measured against the whole preview box
  (720 px wide) instead of the photo inside it. Seen in the sharp picture, whose code path this
  change did not touch, so very likely an older bug. Needs its own plan.
- The editor reopens on the last tool used (here Tune), not on Crop. Probably intended; noting it
  because it can surprise.
