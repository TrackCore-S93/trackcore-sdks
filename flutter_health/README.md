# trackcore_health

Optional Flutter package that syncs Apple Health and Health Connect into
TrackCore. The core `trackcore` package does not depend on this one, so an app
that does not sync health data links no health library and asks for no health
permission.

It reads the phone's health store through the `health` plugin (^14.0.0) and
sends what it finds through `TrackCore.instance.healthData`.

Importing the package puts each health store on `TrackCore.instance`, under its
own name. The app creates and carries no object.

```dart
import 'package:trackcore/trackcore.dart';
import 'package:trackcore_health/trackcore_health.dart';

// On an iPhone: Apple Health
await TrackCore.instance.healthKit.requestAccess();
final result = await TrackCore.instance.healthKit.sync(timezone: 'Europe/London');

// On Android: Health Connect
if (await TrackCore.instance.healthConnect.hasAccess() != true) {
  await TrackCore.instance.healthConnect.requestAccess();
}
final result = await TrackCore.instance.healthConnect.sync(timezone: 'Europe/London');
```

`healthKit` and `healthConnect` have the same calls: `availability`,
`openHealthConnectInstall`, `requestAccess`, `hasAccess` and `sync`. The one
that is not on this phone is still there: its `availability()` is
`unavailable`, it gives no access, and a sync through it sends nothing.

`TrackCore.instance` must be configured and a user initialized first. Call
`sync` when the app opens and whenever it comes back to the front.

## What is synced

| TrackCore type | Apple Health | Health Connect | Sent as |
|---|---|---|---|
| `steps` | Step count | Steps | a total per quarter-hour |
| `heart_rate` | Heart rate | Heart rate | an average per quarter-hour, in bpm |
| `resting_heart_rate` | Resting heart rate | Resting heart rate | each reading |
| `active_energy_burned` | Active energy | Active calories burned | a total per quarter-hour, in kcal |
| `distance_walking_running` | Walking + running distance | Distance | a total per quarter-hour, in metres |
| `body_mass` | Weight | Weight | each reading, in kg |
| `height` | Height | Height | each reading, in metres |
| `water` | Water | Hydration | a total per quarter-hour, in ml |
| `workout` | Workouts | Exercise sessions | each one, with its activity, energy and distance |
| `sleep` | Sleep analysis | Sleep sessions | each sleep, with its stages |

Pass `types:` to `requestAccess` and `sync` to use fewer.

## How a sync behaves

- **It reads what is new.** The first sync reads the last 30 days (`lookback`).
  Each one after reads from a day before the last (`overlap`), because a watch
  can hand the phone data hours late.
- **Nothing is stored twice.** A record sent again is counted in
  `duplicatesIgnored`. A quarter-hour whose figure has changed, or a night
  that has grown since it was first read, corrects the stored record.
- **Nothing is removed.** A record the user deletes in Apple Health or Health
  Connect stays in TrackCore. To remove it, call `healthData.delete` with its
  type and time range.
- **A type that cannot be read does not stop the others.** Its entry in
  `result.types` carries the error.
- **TrackCore refusing an upload stops the sync.** `result.stoppedBy` holds
  the exception: no `health.sync` entitlement, no Data Processing Agreement on
  file (`dpaRequired`), no signed-in user, no network.
- **A record the server refuses is reported, not thrown.** It is in that
  type's `rejections`, and the rest of the batch is stored.
- **It runs while the app is open.** There is no background sync in this
  version.

The time of the last sync is kept in memory by default, so the first sync
after a start reads the whole window again. That is correct, only slower. Hand
a `HealthSyncCursorStore` backed by your own storage to `configureHealthSync`
to keep it. Call it once, after `configure`:

```dart
TrackCore.instance.configureHealthSync(cursors: MyPrefsCursorStore());
```

## What differs between the two platforms

- **iPhone never says what was refused.** `requestAccess` returning true means
  the user saw the screen. A refused type reads as empty, and `hasAccess`
  returns null.
- **On Android `requestAccess` is true once any type was allowed.** `hasAccess`
  says whether all of them were.
- **Health Connect has one distance** for every way of moving, where Apple
  Health keeps walking and running apart. On Android the sync takes each bike
  ride, swim, row and other workout nobody does on foot out of
  `distance_walking_running`, using the workout's own distance. Workouts have
  to be readable for that; where they are refused the distance holds them.
- **A workout's energy is its active energy.** On Android it is the active
  calories the workout's own app recorded over it. Where that app recorded
  only total calories, the total is passed on, and reading it needs
  `READ_TOTAL_CALORIES_BURNED`. A workout syncs without either; it then
  carries no energy.
- **Health Connect hands over 30 days** from before the user allowed access,
  unless the app also holds `READ_HEALTH_DATA_HISTORY`.
- **Health Connect may need installing** on Android 13 and older.
  `availability()` returns `needsInstall`, and `openHealthConnectInstall()`
  opens its store page.

## Installation

```yaml
dependencies:
  trackcore_health:
    git:
      url: https://github.com/TrackCore-S93/trackcore-sdks.git
      path: flutter_health
```

The core `trackcore` package comes with it. If the app also lists `trackcore`
directly, use the same `git:` block with `path: flutter` and the same `ref`
(or no `ref` on both).

It needs Dart 3.12 and Flutter 3.47, like the other TrackCore camera
packages. On Android the `health` plugin needs `compileSdk` 37, Android Gradle
Plugin 9.1.0 and `minSdk` 26.

## iOS

Turn on the **HealthKit** capability for the app target in Xcode, then in
`Info.plist`. This package only reads; the second key is there because the
plugin's own setup lists it.

```xml
<key>NSHealthShareUsageDescription</key>
<string>Show your steps, workouts and sleep beside your nutrition.</string>
<key>NSHealthUpdateUsageDescription</key>
<string>The health plugin requires this key.</string>
```

## Android

In `AndroidManifest.xml`, one permission per type you sync:

```xml
<uses-permission android:name="android.permission.health.READ_STEPS" />
<uses-permission android:name="android.permission.health.READ_HEART_RATE" />
<uses-permission android:name="android.permission.health.READ_RESTING_HEART_RATE" />
<uses-permission android:name="android.permission.health.READ_ACTIVE_CALORIES_BURNED" />
<uses-permission android:name="android.permission.health.READ_DISTANCE" />
<uses-permission android:name="android.permission.health.READ_WEIGHT" />
<uses-permission android:name="android.permission.health.READ_HEIGHT" />
<uses-permission android:name="android.permission.health.READ_HYDRATION" />
<uses-permission android:name="android.permission.health.READ_EXERCISE" />
<uses-permission android:name="android.permission.health.READ_SLEEP" />
<uses-permission android:name="android.permission.health.READ_TOTAL_CALORIES_BURNED" />

<queries>
    <package android:name="com.google.android.apps.healthdata" />
    <intent>
        <action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE" />
    </intent>
</queries>
```

Inside the main `<activity>`, so Health Connect can show why the app asks:

```xml
<intent-filter>
    <action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE" />
</intent-filter>
```

And beside it, for Android 14 and later:

```xml
<activity-alias
    android:name="ViewPermissionUsageActivity"
    android:exported="true"
    android:targetActivity=".MainActivity"
    android:permission="android.permission.START_VIEW_PERMISSION_USAGE">
    <intent-filter>
        <action android:name="android.intent.action.VIEW_PERMISSION_USAGE" />
        <category android:name="android.intent.category.HEALTH_PERMISSIONS" />
    </intent-filter>
</activity-alias>
```

`MainActivity` must extend `FlutterFragmentActivity`, not `FlutterActivity`:
the permission screen needs it.

## Before you ship

Both stores review health access. Google Play asks for a Health Connect
declaration naming each data type and why the app reads it. Apple reads the
usage sentence above and expects the app to show the user something for the
data it asks for.

## Your own health source

`TrackCore.instance.healthKit` and `healthConnect` are each a
`TrackCoreHealthSync`. An app can also build one itself:
`TrackCoreHealthSync(store: ...)` takes any `HealthStore`. Implement it to
sync from a source this package does not read, or to test your app without a
phone.
