import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trackcore/trackcore.dart';
import 'package:trackcore_health/src/instance.dart' show AbsentHealthStore;
import 'package:trackcore_health/trackcore_health.dart';

final class _Times implements HealthSyncCursorStore {
  @override
  Future<DateTime?> read(String externalId, String type) async => null;

  @override
  Future<void> write(String externalId, String type, DateTime syncedTo) async {}
}

void main() {
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    // A fresh pair for the next test.
    TrackCore.instance.configureHealthSync();
  });

  test('health sync is on TrackCore.instance under each store\'s own name, one object each', () {
    final kit = TrackCore.instance.healthKit;
    final connect = TrackCore.instance.healthConnect;
    expect(kit, isA<TrackCoreHealthSync>());
    expect(connect, isA<TrackCoreHealthSync>());
    expect(identical(TrackCore.instance.healthKit, kit), isTrue);
    expect(identical(TrackCore.instance.healthConnect, connect), isTrue);
    expect(identical(kit, connect), isFalse);
  });

  test('the other phone\'s store is there and says it is not available', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TrackCore.instance.configureHealthSync();
    final kit = TrackCore.instance.healthKit;
    expect(await kit.availability(), HealthAvailability.unavailable);
    expect(await kit.requestAccess(), isFalse);
    expect(await kit.hasAccess(), isFalse);
    var uploads = 0;
    final result = await TrackCoreHealthSync(
      externalId: 'user_1',
      store: const AbsentHealthStore(HealthStorePlatform.healthKit),
      uploader: (records, {required platform, required timezone}) async {
        uploads += 1;
        throw StateError('nothing should be sent');
      },
    ).sync(timezone: 'UTC', types: {TrackCoreHealthType.steps});
    expect(result.ok, isFalse);
    expect(uploads, 0);
    expect('${result.types[TrackCoreHealthType.steps]!.error}', contains('Use TrackCore.instance.healthConnect'));

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    TrackCore.instance.configureHealthSync();
    final connect = TrackCore.instance.healthConnect;
    expect(await connect.availability(), HealthAvailability.unavailable);
    expect(await connect.hasAccess(), isFalse);
  });

  test('settings are given through the instance and reach both', () {
    final before = TrackCore.instance.healthKit;
    TrackCore.instance.configureHealthSync(
      cursors: _Times(),
      lookback: const Duration(days: 7),
      overlap: const Duration(hours: 12),
    );
    for (final sync in [TrackCore.instance.healthKit, TrackCore.instance.healthConnect]) {
      expect(sync.lookback, const Duration(days: 7));
      expect(sync.overlap, const Duration(hours: 12));
    }
    expect(identical(TrackCore.instance.healthKit, before), isFalse);
  });
}
