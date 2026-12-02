import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/services/media/video_controller_opener.dart';
import 'package:video_player/video_player.dart';

/// A controller that never touches the platform: [initialize] succeeds or
/// throws as told, and [dispose] is recorded.
class _FakeController extends VideoPlayerController {
  final bool fails;
  bool disposed = false;

  _FakeController({required this.fails, required super.viewType})
    : super.asset('test.mp4');

  @override
  Future<void> initialize() async {
    if (fails) throw StateError('start failed');
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    // Never initialized, so this only frees the listener list; no platform
    // call is made.
    await super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final source = VideoSource.contentUri(
    Uri.parse('content://media/external/video/media/1'),
  );

  late List<_FakeController> made;

  /// An opener whose texture and platform-view controllers fail as told.
  VideoControllerOpener openerWhere({
    required bool textureFails,
    bool platformViewFails = false,
  }) {
    return VideoControllerOpener(
      create: (source, viewType) {
        final controller = _FakeController(
          viewType: viewType,
          fails: viewType == VideoViewType.textureView
              ? textureFails
              : platformViewFails,
        );
        made.add(controller);
        return controller;
      },
    );
  }

  setUp(() => made = <_FakeController>[]);

  test('a working texture player is used as it is', () async {
    final opener = openerWhere(textureFails: false);

    final controller = await opener.open(source);

    expect(controller.viewType, VideoViewType.textureView);
    expect(made, hasLength(1));
    expect(opener.usesPlatformView, isFalse);
  });

  test('a texture player that cannot start falls back to the platform view, '
      'and the failed one is disposed', () async {
    final opener = openerWhere(textureFails: true);

    final controller = await opener.open(source);

    expect(controller.viewType, VideoViewType.platformView);
    expect(made, hasLength(2));
    expect(made.first.disposed, isTrue);
    expect(opener.usesPlatformView, isTrue);
  });

  test('once needed, the platform view is used straight away', () async {
    final opener = openerWhere(textureFails: true);
    await opener.open(source);
    made.clear();

    final second = await opener.open(source);

    expect(second.viewType, VideoViewType.platformView);
    expect(made, hasLength(1));
  });

  test('a clip that plays neither way fails, with both players disposed, '
      'and nothing is remembered', () async {
    final opener = openerWhere(textureFails: true, platformViewFails: true);

    await expectLater(opener.open(source), throwsA(isA<StateError>()));

    expect(made, hasLength(2));
    expect(made.every((c) => c.disposed), isTrue);
    expect(opener.usesPlatformView, isFalse);
  });

  test('openFile opens a file source', () async {
    VideoSource? seen;
    final opener = VideoControllerOpener(
      create: (source, viewType) {
        seen = source;
        return _FakeController(fails: false, viewType: viewType);
      },
    );

    await opener.openFile('/data/user/0/app/files/vault/work.mp4');

    expect(seen?.filePath, '/data/user/0/app/files/vault/work.mp4');
    expect(seen?.contentUri, isNull);
  });
}
