import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:in_sreerajp_imgvidgal/core/routing/app_router.dart';

/// An address that matches no route must land on the timeline, never on
/// go_router's built-in "Page Not Found" page.
///
/// This is the safety net behind the manifest's `flutter_deeplinking_enabled`
/// = false. Before that line, an "open with" link such as
/// `content://media/external/images/media/123` reached the router as the path
/// `/external/images/media/123` and showed the error page.
void main() {
  GoRouter buildProbe(String initialLocation) {
    return GoRouter(
      initialLocation: initialLocation,
      onException: goHomeOnUnknownRoute,
      routes: <RouteBase>[
        GoRoute(
          path: kRouteTimeline,
          builder: (context, state) => const Text('timeline'),
          routes: <RouteBase>[
            GoRoute(
              path: 'media-viewer/:id',
              builder: (context, state) =>
                  Text('viewer ${state.pathParameters['id']}'),
            ),
          ],
        ),
      ],
    );
  }

  Future<GoRouter> pumpRouter(WidgetTester tester, String initial) async {
    final router = buildProbe(initial);
    await tester.pumpWidget(
      ProviderScope(child: MaterialApp.router(routerConfig: router)),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('a MediaStore-style path at launch lands on the timeline', (
    tester,
  ) async {
    await pumpRouter(tester, '/external/images/media/123');

    expect(find.text('timeline'), findsOneWidget);
    expect(find.textContaining('Page Not Found'), findsNothing);
  });

  testWidgets('a file-manager-style path later lands on the timeline', (
    tester,
  ) async {
    final router = await pumpRouter(tester, kRouteTimeline);

    router.go('/tree/primary%3ADCIM/document/primary%3ADCIM%2Fa.jpg');
    await tester.pumpAndSettle();

    expect(find.text('timeline'), findsOneWidget);
    expect(find.textContaining('Page Not Found'), findsNothing);
  });

  testWidgets('a real route still opens its screen', (tester) async {
    await pumpRouter(tester, mediaViewerPath('42'));

    expect(find.text('viewer 42'), findsOneWidget);
  });
}
