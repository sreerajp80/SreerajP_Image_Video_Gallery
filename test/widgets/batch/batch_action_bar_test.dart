import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:in_sreerajp_imgvidgal/core/routing/app_router.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/album_summary.dart';
import 'package:in_sreerajp_imgvidgal/models/media_item.dart';
import 'package:in_sreerajp_imgvidgal/models/tag.dart';
import 'package:in_sreerajp_imgvidgal/providers/album_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/selection_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/tag_providers.dart';
import 'package:in_sreerajp_imgvidgal/repositories/tag_repository.dart';
import 'package:in_sreerajp_imgvidgal/models/batch/batch_action.dart';
import 'package:in_sreerajp_imgvidgal/models/batch/batch_options.dart';
import 'package:in_sreerajp_imgvidgal/models/batch/batch_outcome.dart';
import 'package:in_sreerajp_imgvidgal/models/media/delete_confirm_info.dart';
import 'package:in_sreerajp_imgvidgal/models/media/media_delete_result.dart';
import 'package:in_sreerajp_imgvidgal/providers/media_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/batch_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/trash_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/settings_providers.dart';
import 'package:in_sreerajp_imgvidgal/widgets/batch/batch_action_bar.dart';
import 'package:in_sreerajp_imgvidgal/core/l10n/sanskrit_fallback_delegates.dart';

import '../../services/media/fake_media_store_channel.dart';

class FakeTagRepo implements TagRepository {
  final List<Tag> tags;

  FakeTagRepo({List<Tag>? initialTags})
    : tags = List<Tag>.from(initialTags ?? <Tag>[]);

  @override
  Future<List<Tag>> getAllTags() async => List<Tag>.unmodifiable(tags);

  @override
  Future<Tag> findOrCreateTag(String name, {int? colorValue}) async {
    final existing = tags
        .where((t) => t.name.toLowerCase() == name.trim().toLowerCase())
        .firstOrNull;
    if (existing != null) return existing;

    final created = Tag(
      id: 'tag_${tags.length + 1}',
      name: name.trim(),
      colorValue: colorValue ?? 0xFF123456,
      dateCreated: DateTime.now(),
    );
    tags.add(created);
    return created;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

MediaItem _sampleItem(String id) => MediaItem(
  id: id,
  path: '/storage/$id.jpg',
  displayName: '$id.jpg',
  mediaType: MediaType.image,
  mimeType: 'image/jpeg',
  size: 1024,
  dateAdded: DateTime(2026),
  dateModified: DateTime(2026),
);

/// Returns a fixed outcome instead of running a real batch.
class _FakeBatchController extends BatchController {
  final BatchOutcome outcome;

  _FakeBatchController(super.ref, this.outcome);

  @override
  Future<BatchOutcome?> run({
    required BatchAction action,
    required List<MediaItem> items,
    BatchOptions options = const BatchOptions(),
  }) async => outcome;
}

/// Counts how many batches were started.
class _CountingBatchController extends BatchController {
  int runs = 0;

  _CountingBatchController(super.ref);

  @override
  Future<BatchOutcome?> run({
    required BatchAction action,
    required List<MediaItem> items,
    BatchOptions options = const BatchOptions(),
  }) async {
    runs++;
    return BatchOutcome(action: action);
  }
}

/// Records what Undo asked to restore.
class _FakeTrashController extends TrashController {
  final List<List<String>> restored;

  /// Gets one entry per permanent delete asked for.
  final List<int> deletes;

  _FakeTrashController({
    required super.ref,
    required this.restored,
    List<int>? deletes,
  }) : deletes = deletes ?? <int>[];

  @override
  Future<void> restoreItems(List<String> ids) async => restored.add(ids);

  @override
  Future<MediaDeleteResult> deleteItems(List<MediaItem> items) async {
    deletes.add(items.length);
    return MediaDeleteResult(
      deleted: items.length,
      overwritten: 0,
      failed: 0,
      secure: false,
    );
  }
}

void main() {
  /// Picks "Delete permanently" for one selected item, with [info] as the
  /// answer to "will Android ask?". Stops before any app dialog is answered.
  Future<List<int>> startPermanentDelete(
    WidgetTester tester,
    DeleteConfirmInfo info,
  ) async {
    final item = _sampleItem('photo1');
    final channel = FakeMediaStoreChannel()..deleteInfo = info;
    final deletes = <int>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedMediaProvider.overrideWith((ref) async => [item]),
          mediaStoreChannelProvider.overrideWithValue(channel),
          trashControllerProvider.overrideWith(
            (ref) => _FakeTrashController(
              ref: ref,
              restored: <List<String>>[],
              deletes: deletes,
            ),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(bottomNavigationBar: BatchActionBar()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(InkWell, 'Delete'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('delete_choice_permanent')),
    );
    await tester.pumpAndSettle();
    return deletes;
  }

  testWidgets('permanent delete skips the app dialog when Android will ask', (
    tester,
  ) async {
    final deletes = await startPermanentDelete(
      tester,
      const DeleteConfirmInfo(
        systemConfirmsDelete: true,
        manageMediaSupported: true,
        manageMediaGranted: false,
      ),
    );
    expect(find.byType(AlertDialog), findsNothing);
    expect(deletes, <int>[1]);
  });

  testWidgets(
    'permanent delete shows the app dialog when Android will not ask',
    (tester) async {
      final deletes = await startPermanentDelete(
        tester,
        const DeleteConfirmInfo(
          systemConfirmsDelete: false,
          manageMediaSupported: true,
          manageMediaGranted: true,
        ),
      );
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(deletes, isEmpty);

      // Cancel: nothing is deleted.
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(deletes, isEmpty);
    },
  );

  /// Picks "Move to trash" for one selected item. [askFirst] is the "Ask
  /// before deleting" setting; most tests turn it off to reach the result.
  Future<List<List<String>>> runTrash(
    WidgetTester tester,
    BatchOutcome outcome, {
    bool askFirst = false,
  }) async {
    final restored = <List<String>>[];
    final item = _sampleItem('photo1');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          confirmDestructiveProvider.overrideWithValue(askFirst),
          selectedMediaProvider.overrideWith((ref) async => [item]),
          batchControllerProvider.overrideWith(
            (ref) => _FakeBatchController(ref, outcome),
          ),
          trashControllerProvider.overrideWith(
            (ref) => _FakeTrashController(ref: ref, restored: restored),
          ),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(bottomNavigationBar: BatchActionBar()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(InkWell, 'Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('delete_choice_trash')));
    await tester.pumpAndSettle();
    return restored;
  }

  testWidgets('"Ask before deleting" on: a trash move asks once more', (
    tester,
  ) async {
    await runTrash(
      tester,
      const BatchOutcome(
        action: BatchAction.moveToTrash,
        succeededIds: <String>['photo1'],
      ),
      askFirst: true,
    );

    expect(find.text('Are you sure?'), findsOneWidget);
    expect(find.text('1 item moved to trash'), findsNothing);

    // Cancel: nothing runs.
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Are you sure?'), findsNothing);
    expect(find.text('1 item moved to trash'), findsNothing);
  });

  testWidgets('"Ask before deleting" on: Continue moves to the trash', (
    tester,
  ) async {
    await runTrash(
      tester,
      const BatchOutcome(
        action: BatchAction.moveToTrash,
        succeededIds: <String>['photo1'],
      ),
      askFirst: true,
    );

    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpAndSettle();
    expect(find.text('1 item moved to trash'), findsOneWidget);
  });

  testWidgets('a clean trash shows an Undo bar instead of the sheet', (
    tester,
  ) async {
    final restored = await runTrash(
      tester,
      const BatchOutcome(
        action: BatchAction.moveToTrash,
        succeededIds: <String>['photo1'],
      ),
    );

    expect(find.text('1 item moved to trash'), findsOneWidget);
    expect(find.text('Finished'), findsNothing);
    final bar = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.persist, isFalse);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(restored, <List<String>>[
      <String>['photo1'],
    ]);
  });

  testWidgets('a trash with a failure still shows the result sheet', (
    tester,
  ) async {
    await runTrash(
      tester,
      const BatchOutcome(
        action: BatchAction.moveToTrash,
        failedIds: <String>['photo1'],
      ),
    );

    expect(find.text('1 item moved to trash'), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });
  testWidgets(
    'BatchActionBar Add tags button opens BatchTagPickerSheet even when no tags exist',
    (tester) async {
      final fakeRepo = FakeTagRepo();
      final item = _sampleItem('photo1');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedMediaProvider.overrideWith((ref) async => [item]),
            tagRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: const MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(bottomNavigationBar: BatchActionBar()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tags live in the More sheet, not the bar.
      expect(find.widgetWithText(InkWell, 'Add tags'), findsNothing);
      await tester.tap(find.widgetWithText(InkWell, 'More'));
      await tester.pumpAndSettle();

      final addTagsFinder = find.widgetWithText(ListTile, 'Add tags');
      expect(addTagsFinder, findsOneWidget);

      // Tap "Add tags"
      await tester.tap(addTagsFinder);
      await tester.pumpAndSettle();

      // The sheet should open with "Add a new tag" input and "No tags yet"
      expect(find.text('Choose tags'), findsOneWidget);
      expect(find.text('No tags yet'), findsOneWidget);
      expect(find.text('Add a new tag'), findsOneWidget);
    },
  );

  testWidgets(
    'BatchActionBar Remove tags displays SnackBar when no tags exist',
    (tester) async {
      final fakeRepo = FakeTagRepo();
      final item = _sampleItem('photo1');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedMediaProvider.overrideWith((ref) async => [item]),
            tagRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: const MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(bottomNavigationBar: BatchActionBar()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(InkWell, 'More'));
      await tester.pumpAndSettle();

      final removeTagsFinder = find.widgetWithText(ListTile, 'Remove tags');
      expect(removeTagsFinder, findsOneWidget);

      await tester.tap(removeTagsFinder);
      await tester.pumpAndSettle();

      // Should show SnackBar with 'No tags yet'
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('No tags yet'), findsOneWidget);
    },
  );

  testWidgets(
    'BatchActionBar Add to album opens album picker with create button when empty',
    (tester) async {
      final item = _sampleItem('photo1');

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedMediaProvider.overrideWith((ref) async => [item]),
            virtualAlbumsProvider.overrideWith((ref) async => <AlbumSummary>[]),
          ],
          child: const MaterialApp(
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(bottomNavigationBar: BatchActionBar()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final addToAlbumFinder = find.widgetWithText(InkWell, 'Add to album');
      expect(addToAlbumFinder, findsOneWidget);

      await tester.tap(addToAlbumFinder);
      await tester.pumpAndSettle();

      // Sheet opens showing "Choose an album", empty message and "New album" button
      expect(find.text('Choose an album'), findsOneWidget);
      expect(find.text('You have no albums yet'), findsOneWidget);
      expect(find.text('New album'), findsOneWidget);
    },
  );

  testWidgets('BatchActionBar shows the quick actions and More in the bar', (
    tester,
  ) async {
    final item = _sampleItem('photo1');

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedMediaProvider.overrideWith((ref) async => [item]),
        ],
        child: const MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(bottomNavigationBar: BatchActionBar()),
        ),
      ),
    );
    await tester.pumpAndSettle();

    for (final label in <String>[
      'Send to a device',
      'Share',
      'Add to album',
      'Delete',
      'More',
    ]) {
      expect(
        find.widgetWithText(InkWell, label),
        findsOneWidget,
        reason: label,
      );
    }
    expect(find.widgetWithText(InkWell, 'Convert'), findsNothing);
    expect(find.byType(ListView), findsNothing);

    await tester.tap(find.widgetWithText(InkWell, 'More'));
    await tester.pumpAndSettle();

    for (final label in <String>[
      'Add to favourites',
      'Convert',
      'Watermark',
      'Add tags',
    ]) {
      expect(
        find.widgetWithText(ListTile, label),
        findsOneWidget,
        reason: label,
      );
    }
  });

  testWidgets('Move to vault opens the vault first when it is not unlocked, '
      'and moves nothing if the user backs out', (tester) async {
    final item = _sampleItem('photo1');
    _CountingBatchController? controller;
    final router = GoRouter(
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(bottomNavigationBar: BatchActionBar()),
        ),
        GoRoute(
          path: kRouteVault,
          builder: (_, _) => const Scaffold(body: Text('vault gate')),
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedMediaProvider.overrideWith((ref) async => [item]),
          batchControllerProvider.overrideWith(
            (ref) => controller = _CountingBatchController(ref),
          ),
        ],
        child: MaterialApp.router(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(InkWell, 'More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to vault'));
    await tester.pumpAndSettle();

    // The vault gate, not the "are you sure?" dialog: nothing can go in
    // before the vault exists and is open.
    expect(find.text('vault gate'), findsOneWidget);
    expect(find.text('Are you sure?'), findsNothing);

    router.pop();
    await tester.pumpAndSettle();

    expect(find.text('Are you sure?'), findsNothing);
    // No batch ran (the controller was never even needed).
    expect(controller?.runs ?? 0, 0);
  });
}
