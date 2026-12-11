import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/core/constants/app_constants.dart';
import 'package:in_sreerajp_imgvidgal/models/pick/pick_request.dart';
import 'package:in_sreerajp_imgvidgal/services/intent/pick_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(AppConstants.intentChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];
  const service = PickService();

  void answer(Object? Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return handler(call);
    });
  }

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('reads the pick request', () async {
    answer((_) => <String, Object?>{'kind': 'image', 'allowMultiple': true});

    final request = await service.getInitialPickRequest();

    expect(calls.single.method, 'getInitialPickRequest');
    expect(
      request,
      const PickRequest(kind: PickKind.image, allowMultiple: true),
    );
  });

  test('a normal start has no pick request', () async {
    answer((_) => null);
    expect(await service.getInitialPickRequest(), isNull);
  });

  test('a channel failure means a normal start', () async {
    answer((_) => throw PlatformException(code: 'boom'));
    expect(await service.getInitialPickRequest(), isNull);
  });

  test('finishPick sends the addresses and their types', () async {
    answer((_) => true);

    final done = await service.finishPick(
      uris: const <String>['content://media/external/images/media/5'],
      mimeTypes: const <String>['image/png'],
    );

    expect(done, isTrue);
    expect(calls.single.method, 'finishPick');
    expect(calls.single.arguments, <String, Object?>{
      'uris': <String>['content://media/external/images/media/5'],
      'mimeTypes': <String>['image/png'],
    });
  });

  test('finishPick with nothing chosen does not call Android', () async {
    answer((_) => true);
    expect(
      await service.finishPick(
        uris: const <String>[],
        mimeTypes: const <String>[],
      ),
      isFalse,
    );
    expect(calls, isEmpty);
  });

  test('a refused finishPick returns false instead of throwing', () async {
    answer((_) => throw PlatformException(code: 'bad_uri'));
    expect(
      await service.finishPick(
        uris: const <String>['content://media/external/file/5'],
        mimeTypes: const <String>['image/png'],
      ),
      isFalse,
    );
  });

  test('cancelPick calls Android and never throws', () async {
    answer((_) => throw PlatformException(code: 'not_picking'));
    await service.cancelPick();
    expect(calls.single.method, 'cancelPick');
  });
}
