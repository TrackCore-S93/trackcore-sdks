/// TrackCore health sync for Flutter.
///
/// This package is optional. The core `trackcore` package does not depend on
/// it, so an app that only logs food links no health plugin and asks for no
/// health permission.
///
/// It reads Apple Health on an iPhone and Health Connect on Android, and
/// sends steps, heart rate, active energy, distance, weight, height, water,
/// workouts and sleep to TrackCore.
///
/// Health sync sits on `TrackCore.instance`, under each store's own name:
///
/// ```dart
/// // On an iPhone
/// await TrackCore.instance.healthKit.requestAccess();
/// final result = await TrackCore.instance.healthKit.sync(timezone: 'Europe/London');
///
/// // On Android
/// if (await TrackCore.instance.healthConnect.hasAccess() != true) {
///   await TrackCore.instance.healthConnect.requestAccess();
/// }
/// final result = await TrackCore.instance.healthConnect.sync(timezone: 'Europe/London');
/// ```
///
/// The account needs the `health.sync` entitlement and a Data Processing
/// Agreement on file. Without them the first upload is refused and
/// `result.stoppedBy` says which.
///
/// The README lists what the host app has to declare for Apple and Google.
library;

export 'src/cursors.dart' show HealthSyncCursorStore, InMemoryHealthSyncCursorStore;
export 'src/instance.dart' show TrackCoreHealthSyncAccess;
export 'src/mapping.dart'
    show
        activitySlug,
        healthStep,
        intervalRecordId,
        intervalRecords,
        onFoot,
        onFootDistance,
        quarterHourFloor,
        readingRecords,
        sleepRecords,
        SleepSession,
        sleepSessions,
        workoutRecords;
export 'src/plugin_store.dart' show PluginHealthStore;
export 'src/store.dart'
    show
        HealthAvailability,
        HealthInterval,
        HealthReading,
        HealthSleepSegment,
        HealthStore,
        HealthStorePlatform,
        HealthWorkoutReading;
export 'src/sync.dart' show HealthSyncResult, HealthTypeSync, HealthUploader, TrackCoreHealthSync;
export 'src/types.dart' show HealthReadKind, TrackCoreHealthType;
