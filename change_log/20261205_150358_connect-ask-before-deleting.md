# Connect the "Ask before deleting" setting

Implements [plans/20261205_145847_connect-ask-before-deleting.md](../plans/20261205_145847_connect-ask-before-deleting.md).

## What was wrong

The **Ask before deleting** switch in Settings → Safety was saved but never read.
Turning it on or off changed nothing.

## What changed

The switch now controls the extra question for actions that can be undone. Actions that
cannot be undone always ask, whatever it says (hard rule 4).

| File | Change |
|------|--------|
| `lib/core/domain/batch/batch_action_rules.dart` | `needsConfirmation` takes `askFirst`; returns false for every action when it is off. |
| `lib/widgets/batch/batch_action_bar.dart` | Reads `confirmDestructiveProvider` and passes it in. The old `confirmedBySheet` skip is gone, so a trash move asks again while the switch is on. Permanent delete is unchanged. |
| `lib/widgets/viewer/viewer_dialogs.dart` | New `confirmViewerMoveToTrash`, using the existing `titleViewerTrashConfirm` / `bodyViewerTrashConfirm` keys (they were unused). |
| `lib/screens/viewer/media_viewer_screen.dart` | Move to trash asks once more while the switch is on. Move to vault asks only while it is on. |
| `lib/screens/cleaner/duplicate_compare_screen.dart` | "Move N copies to the trash?" shows only while the switch is on. |
| `docs/architecture.md` | New row in §20 (Decisions And Tradeoffs) with the rule. |

### Tests

- `test/core/domain/batch/batch_action_rules_test.dart`: `askFirst` on and off.
- `test/widgets/batch/batch_action_bar_test.dart`: with the switch on, a trash move asks;
  Cancel runs nothing, Continue moves it. The older trash tests run with the switch off.
- `test/screens/viewer/media_viewer_screen_test.dart`: with the switch on, "Move to trash?"
  appears (Cancel keeps the photo, confirm moves it); off, it moves at once.

The duplicate compare screen has no screen test yet, so none was added for its one-line
change (the plan said "if present").

## Behaviour change

The switch is on by default, so every user now gets one more question after picking
"Move to trash" in the delete sheet. They can turn it off in Settings → Safety.

No new ARB keys, so no new Sanskrit to review.

## Checks

- `dart format .`: no changes.
- `flutter analyze`: no issues.
- `flutter test`: 2,726 passed (6 new).
