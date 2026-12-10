import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/services/platform/share_service.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory cache;
  late ShareService service;

  setUp(() {
    cache = Directory.systemTemp.createTempSync('share_service_test');
    service = ShareService(cacheDirectory: () async => cache);
  });

  tearDown(() {
    if (cache.existsSync()) cache.deleteSync(recursive: true);
  });

  String shareFolder() => p.join(cache.path, ShareService.shareFolderName);

  test('writes the file into the share folder', () async {
    final file = await service.writeShareFile(
      bytes: Uint8List.fromList(<int>[1, 2, 3]),
      filename: 'scrubbed_photo.jpg',
    );

    expect(file, isNotNull);
    expect(p.dirname(file!.path), shareFolder());
    expect(file.readAsBytesSync(), <int>[1, 2, 3]);
  });

  test(
    'keeps only the name part, so the file cannot leave the folder',
    () async {
      for (final name in <String>[
        '../../escape.jpg',
        r'..\..\escape.jpg',
        '/abs/escape.jpg',
      ]) {
        final file = await service.writeShareFile(
          bytes: Uint8List.fromList(<int>[9]),
          filename: name,
        );

        expect(file, isNotNull, reason: name);
        expect(p.dirname(file!.path), shareFolder(), reason: name);
        expect(p.basename(file.path), 'escape.jpg', reason: name);
      }
      expect(
        File(p.join(cache.parent.path, 'escape.jpg')).existsSync(),
        isFalse,
      );
    },
  );

  test('refuses a name with no file part', () async {
    for (final name in <String>['', '.', '..']) {
      final file = await service.writeShareFile(
        bytes: Uint8List.fromList(<int>[9]),
        filename: name,
      );
      expect(file, isNull, reason: name);
    }
  });

  group('shareMediaUris', () {
    const channel = MethodChannel('test/share');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const uriService = ShareService(channel: channel);

    void answer(Future<Object?>? Function(MethodCall call) handler) {
      messenger.setMockMethodCallHandler(channel, handler);
    }

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<bool> shareTwo() => uriService.shareMediaUris(
      uris: <String>[
        'content://media/external/images/media/1',
        'content://media/external/video/media/2',
      ],
      mimeType: '*/*',
      chooserTitle: 'Share with',
    );

    test('sends the method and its arguments', () async {
      MethodCall? seen;
      answer((call) async {
        seen = call;
        return true;
      });

      expect(await shareTwo(), isTrue);
      expect(seen!.method, 'shareMediaUris');
      expect(seen!.arguments, <String, Object?>{
        'uris': <String>[
          'content://media/external/images/media/1',
          'content://media/external/video/media/2',
        ],
        'mimeType': '*/*',
        'chooserTitle': 'Share with',
      });
    });

    test('an empty list is not sent at all', () async {
      var calls = 0;
      answer((call) async {
        calls++;
        return true;
      });

      final opened = await uriService.shareMediaUris(
        uris: const <String>[],
        mimeType: 'image/*',
        chooserTitle: 'Share with',
      );
      expect(opened, isFalse);
      expect(calls, 0);
    });

    test('a platform error returns false instead of throwing', () async {
      answer((call) async => throw PlatformException(code: 'bad_uri'));

      expect(await shareTwo(), isFalse);
    });

    test('a missing plugin returns false instead of throwing', () async {
      expect(await shareTwo(), isFalse);
    });

    test('a null answer counts as not opened', () async {
      answer((call) async => null);

      expect(await shareTwo(), isFalse);
    });
  });
}
