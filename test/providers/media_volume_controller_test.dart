import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_sreerajp_imgvidgal/providers/viewer_providers.dart';
import 'package:in_sreerajp_imgvidgal/services/device/screen_settings_service.dart';

/// Records volume calls instead of reaching Android.
class FakeScreenSettingsService implements ScreenSettingsService {
  double phoneVolume;
  bool failVolume;
  final List<double> setCalls = <double>[];

  FakeScreenSettingsService({this.phoneVolume = 0.5, this.failVolume = false});

  @override
  Future<double> getVolume() async {
    if (failVolume) throw StateError('no audio service');
    return phoneVolume;
  }

  @override
  Future<void> setVolume(double value) async {
    if (failVolume) throw StateError('no audio service');
    setCalls.add(value);
    phoneVolume = value;
  }

  @override
  Future<double> getBrightness() async => 0.5;

  @override
  Future<void> setBrightness(double value) async {}

  @override
  Future<void> resetBrightness() async {}

  @override
  Future<void> setKeepScreenOn(bool keepOn) async {}
}

void main() {
  late FakeScreenSettingsService service;

  ProviderContainer buildContainer() {
    final container = ProviderContainer(
      overrides: <Override>[
        screenSettingsServiceProvider.overrideWithValue(service),
      ],
    );
    addTearDown(container.dispose);
    container.listen<double>(mediaVolumeProvider, (_, _) {});
    return container;
  }

  setUp(() => service = FakeScreenSettingsService());

  test('refresh reads the phone volume', () async {
    service.phoneVolume = 0.3;
    final container = buildContainer();

    final read = await container.read(mediaVolumeProvider.notifier).refresh();

    expect(read, 0.3);
    expect(container.read(mediaVolumeProvider), 0.3);
  });

  test('setVolume sends the phone volume to the service', () async {
    final container = buildContainer();

    await container.read(mediaVolumeProvider.notifier).setVolume(0.8);

    expect(service.setCalls.single, 0.8);
    expect(container.read(mediaVolumeProvider), 0.8);
  });

  test('values outside 0 to 1, and NaN, are clamped', () async {
    final container = buildContainer();
    final notifier = container.read(mediaVolumeProvider.notifier);

    await notifier.setVolume(3);
    expect(service.setCalls.last, 1.0);

    await notifier.setVolume(-1);
    expect(service.setCalls.last, 0.0);

    await notifier.setVolume(double.nan);
    expect(service.setCalls.last, 0.0);
  });

  test('a phone that refuses volume changes does not throw', () async {
    service.failVolume = true;
    final container = buildContainer();
    final notifier = container.read(mediaVolumeProvider.notifier);

    await expectLater(notifier.setVolume(0.6), completes);
    expect(await notifier.refresh(), 0.6);
  });
}
