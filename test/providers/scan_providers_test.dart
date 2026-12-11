import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/models/scan/wifi_credentials.dart';
import 'package:in_sreerajp_imgvidgal/providers/media_providers.dart';
import 'package:in_sreerajp_imgvidgal/providers/scan_providers.dart';
import 'package:in_sreerajp_imgvidgal/services/media/tool_image_stager.dart';
import 'package:in_sreerajp_imgvidgal/services/scan/image_scan_service.dart';
import 'package:in_sreerajp_imgvidgal/services/scan/intent_channel.dart';

import '../helpers/fake_tool_staging.dart';

/// Finds one QR code and records which file it was given.
class _FakeDecoder implements BarcodeImageDecoder {
  final List<String> paths = <String>[];
  final List<bool> fileExisted = <bool>[];

  @override
  Future<List<RawBarcode>> decodeFile(String path) async {
    paths.add(path);
    fileExisted.add(File(path).existsSync());
    return const <RawBarcode>[RawBarcode('hello', format: 'QR_CODE')];
  }
}

/// Records every call instead of reaching Android.
class _FakeIntentChannel implements IntentChannel {
  final List<String> calls = <String>[];
  bool acceptWifi = true;

  @override
  Future<void> copyToClipboard(
    String text, {
    String label = '',
    bool isSensitive = false,
  }) async {
    calls.add('copy:$text:$isSensitive');
  }

  @override
  Future<void> openUri(String uri) async => calls.add('open:$uri');

  @override
  Future<bool> suggestWifiNetwork(WifiCredentials credentials) async {
    calls.add('suggest:${credentials.ssid}');
    return acceptWifi;
  }

  @override
  Future<void> openWifiSettings() async => calls.add('settings');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeIntentChannel intents;
  late ProviderContainer container;

  setUp(() {
    intents = _FakeIntentChannel();
    container = ProviderContainer(
      overrides: <Override>[intentChannelProvider.overrideWithValue(intents)],
    );
  });

  tearDown(() => container.dispose());

  ScanActionRunner runner() => container.read(scanActionRunnerProvider);

  test('copy passes the sensitive flag through', () async {
    await runner().copy('secret', isSensitive: true);

    expect(intents.calls, <String>['copy:secret:true']);
  });

  test('open hands the link to the intent channel', () async {
    await runner().open('https://example.org');

    expect(intents.calls, <String>['open:https://example.org']);
  });

  test(
    'Wi-Fi is only suggested; the user still picks it in settings',
    () async {
      intents.acceptWifi = false;

      final accepted = await runner().connectWifi(
        const WifiCredentials(ssid: 'Home'),
      );

      expect(accepted, isFalse);
      expect(intents.calls, <String>['suggest:Home', 'settings']);
    },
  );

  test('the scan controller starts empty and resets to empty', () {
    container.listen(imageScanControllerProvider, (_, _) {});
    final notifier = container.read(imageScanControllerProvider.notifier);

    expect(container.read(imageScanControllerProvider).value, isNull);
    notifier.reset();
    expect(container.read(imageScanControllerProvider).value, isNull);
  });

  group('scanning a gallery picture', () {
    late Directory directory;
    late FakeStagingChannel staging;
    late _FakeDecoder decoder;
    late ProviderContainer scanContainer;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('scan_providers_test');
      staging = FakeStagingChannel(directory);
      decoder = _FakeDecoder();
      scanContainer = ProviderContainer(
        overrides: <Override>[
          toolImageStagerProvider.overrideWithValue(
            ToolImageStager(channel: staging),
          ),
          imageScanServiceProvider.overrideWithValue(
            ImageScanService(decoder: decoder),
          ),
        ],
      );
      scanContainer.listen(imageScanControllerProvider, (_, _) {});
    });

    tearDown(() async {
      scanContainer.dispose();
      if (await directory.exists()) await directory.delete(recursive: true);
    });

    test('the reader gets a working copy, which is then deleted', () async {
      await scanContainer
          .read(imageScanControllerProvider.notifier)
          .scan(stagingTestPhoto());

      final outcome = scanContainer.read(imageScanControllerProvider).value!;
      expect(outcome.hasCodes, isTrue);
      // The picture's own path is never handed to the reader.
      expect(decoder.paths, staging.madePaths);
      expect(decoder.fileExisted, <bool>[true]);
      expect(await File(staging.madePaths.single).exists(), isFalse);
    });

    test('a picture that cannot be copied is a failed scan', () async {
      staging.fail = true;

      await scanContainer
          .read(imageScanControllerProvider.notifier)
          .scan(stagingTestPhoto());

      final state = scanContainer.read(imageScanControllerProvider);
      expect(state.hasError, isFalse);
      expect(state.value!.decoderFailed, isTrue);
      expect(decoder.paths, isEmpty);
    });

    test('a missing item is a failed scan', () async {
      await scanContainer.read(imageScanControllerProvider.notifier).scan(null);

      expect(
        scanContainer.read(imageScanControllerProvider).value!.decoderFailed,
        isTrue,
      );
      expect(staging.stagedUris, isEmpty);
    });
  });
}
