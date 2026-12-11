import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/l10n/sanskrit_fallback_delegates.dart';
import 'package:in_sreerajp_imgvidgal/l10n/generated/app_localizations.dart';
import 'package:in_sreerajp_imgvidgal/models/media/media_permission_status.dart';
import 'package:in_sreerajp_imgvidgal/models/pick/pick_request.dart';
import 'package:in_sreerajp_imgvidgal/models/timeline_group.dart';
import 'package:in_sreerajp_imgvidgal/providers/media_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/pick_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/timeline_providers.dart';
import 'package:in_sreerajp_imgvidgal/repositories/media_repository.dart';
import 'package:in_sreerajp_imgvidgal/screens/timeline/timeline_screen.dart';
import 'package:in_sreerajp_imgvidgal/services/intent/pick_service.dart';
import 'package:in_sreerajp_imgvidgal/services/media/media_permission_service.dart';

class _FakeMediaRepository extends Fake implements MediaRepository {}

class _FakeMediaPermissionService extends Fake
    implements MediaPermissionService {}

class _QuietScanController extends MediaScanController {
  _QuietScanController()
    : super(
        repository: _FakeMediaRepository(),
        permissionService: _FakeMediaPermissionService(),
      );

  @override
  Future<void> scan({bool incremental = false}) async {}
}

class _RecordingPickService extends PickService {
  int cancels = 0;

  @override
  Future<void> cancelPick() async => cancels++;
}

Widget _app({
  required PickRequest? request,
  required _RecordingPickService service,
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: [
      mediaPermissionStatusProvider.overrideWith(
        (ref) async => MediaPermissionStatus.granted,
      ),
      mediaScanControllerProvider.overrideWith((ref) => _QuietScanController()),
      timelineDataProvider.overrideWith(
        (ref) async => const TimelineData.empty(),
      ),
      mediaRepositoryProvider.overrideWithValue(_FakeMediaRepository()),
      pickRequestProvider.overrideWithValue(request),
      pickServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const TimelineScreen(),
    ),
  );
}

void main() {
  testWidgets('pick mode shows the pick bar instead of the normal one', (
    tester,
  ) async {
    final service = _RecordingPickService();
    await tester.pumpWidget(
      _app(
        request: const PickRequest(kind: PickKind.image),
        service: service,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Choose a photo'), findsOneWidget);
    expect(find.text('Drishya'), findsNothing);
    expect(find.byIcon(Icons.search), findsNothing);
    expect(find.byIcon(Icons.picture_as_pdf_outlined), findsNothing);
  });

  testWidgets('the title follows the kind asked for', (tester) async {
    final service = _RecordingPickService();
    await tester.pumpWidget(
      _app(
        request: const PickRequest(kind: PickKind.video),
        service: service,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Choose a video'), findsOneWidget);
  });

  testWidgets('X cancels the pick', (tester) async {
    final service = _RecordingPickService();
    await tester.pumpWidget(
      _app(
        request: const PickRequest(kind: PickKind.any),
        service: service,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Cancel'));
    await tester.pump();

    expect(service.cancels, 1);
  });

  testWidgets('a normal start shows the normal bar', (tester) async {
    final service = _RecordingPickService();
    await tester.pumpWidget(_app(request: null, service: service));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.search), findsOneWidget);
    expect(find.text('Choose a photo'), findsNothing);
  });

  for (final entry in <Locale, String>{
    const Locale('ml'): 'ഫോട്ടോ തിരഞ്ഞെടുക്കുക',
    const Locale('sa'): 'चित्रं चीयताम्',
  }.entries) {
    testWidgets('the pick bar is translated (${entry.key})', (tester) async {
      final service = _RecordingPickService();
      await tester.pumpWidget(
        _app(
          request: const PickRequest(kind: PickKind.image),
          service: service,
          locale: entry.key,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
    });
  }
}
