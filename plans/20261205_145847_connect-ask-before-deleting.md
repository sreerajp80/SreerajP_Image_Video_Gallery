# Connect the "Ask before deleting" setting

**Status:** completed

## The issue

Settings → Safety has a switch called **Ask before deleting** (`confirmDestructive`,
default on). Its value is saved and shown, and `confirmDestructiveProvider` exists, but
no screen reads it. Turning it on or off changes nothing:

- The viewer's **Move to trash** never asks a second time.
- The batch bar's **Move to trash** never asks a second time.
- The batch bar's "Are you sure?" for new files and the vault always shows.
- The viewer's "Move to vault?" and the duplicate compare "Move N copies to the trash?"
  always show.

The tests only check that the value is saved, so they pass. Two ARB keys written for a
viewer trash question (`titleViewerTrashConfirm`, `bodyViewerTrashConfirm`) are unused.

## The rule after the fix

The switch controls only the extra question for actions **that can be undone**. Actions
that cannot be undone always ask, whatever the switch says (hard rule 4, and the
subtitle already says "Some warnings always appear").

| Action | Switch on (default) | Switch off |
|--------|---------------------|------------|
| Move to trash — viewer (after the choice sheet) | Asks "Move to trash?" (new) | No question; Undo snackbar, as now |
| Move to trash — batch bar (after the choice sheet) | Asks "Are you sure?" (new) | No question; Undo snackbar, as now |
| Batch convert / watermark / PDF (new files) | Asks, as now | No question |
| Batch move to vault | Asks, as now | No question |
| Viewer move to vault (original kept) | Asks, as now | No question |
| Duplicate compare: move the copies to the trash | Asks, as now | No question |
| Delete permanently (viewer, batch, trash screen) | Always asks (app or Android) | Always asks |
| Empty trash, vault delete, shred originals, discard edits, delete album | Always asks | Always asks |

**Behaviour change to note:** because the default is on, every user gets one new
question after picking "Move to trash" in the choice sheet. That is what the switch
promises ("Ask one more time before a delete"). Anyone who finds it slow can turn it off.

## Files to change

| File | Change |
|------|--------|
| `lib/core/domain/batch/batch_action_rules.dart` | `needsConfirmation(action, {required bool askFirst})`: returns false when `askFirst` is off; true for `moveToTrash` and file-touching actions when on. |
| `lib/widgets/batch/batch_action_bar.dart` | Read `confirmDestructiveProvider`; pass it to `needsConfirmation`. Drop the `confirmedBySheet` skip, so a trash move asks when the switch is on. Permanent delete is unchanged. |
| `lib/widgets/viewer/viewer_dialogs.dart` | New `confirmViewerMoveToTrash(context)`, using the existing `titleViewerTrashConfirm` / `bodyViewerTrashConfirm` keys. |
| `lib/screens/viewer/media_viewer_screen.dart` | `_moveToTrash` asks first when the switch is on. `_moveToVault` asks only when the switch is on. Update the doc comment that says "No extra confirmation". |
| `lib/screens/cleaner/duplicate_compare_screen.dart` | `_confirm` shows its dialog only when the switch is on. |
| `test/core/domain/batch/batch_action_rules_test.dart` | Cases for `askFirst` on and off. |
| `test/widgets/batch/batch_action_bar_test.dart` | Trash with switch on asks; with switch off goes straight to the Undo bar. Fix any test that expected no question with default settings. |
| `test/screens/viewer/media_viewer_screen_test.dart` | Trash with switch on shows "Move to trash?" (Cancel keeps the item); off moves at once. |
| `test/screens/compare/…` (the duplicate compare test, if present) | Dialog shown when on, skipped when off. |
| `docs/architecture.md` | One line on the confirm rule above, where delete flows are described. |

No new ARB keys, so no new Sanskrit to review. `confirmDestructiveProvider` stops being
dead code.

## Not in this plan

The other clean-ups from the 2026-12-05 review (7 unused ARB keys, the unused
`app_version.g.dart`, 11 dead members, stale doc lines, keystore name in docs) are
separate work. Two of the "unused" keys stop being unused with this change.

## Safety impact

Touches delete and trash flows only. No permission, storage, network or dependency
change. Irreversible deletes keep their confirmation in every case.

## Checks

`dart format .`, `flutter analyze` (zero issues), `flutter test` (all pass).
