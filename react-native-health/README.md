# @trackcore/react-native-health

Optional React Native package that syncs Apple Health and Health Connect into
TrackCore. `@trackcore/react-native` does not depend on it, so an app that
does not sync health data links no health library and asks for no health
permission.

It reads Apple Health through `@kingstinct/react-native-healthkit` and Health
Connect through `react-native-health-connect`, and sends what it finds through
`client.healthData.log`.

Importing the package once puts each health store on `TrackCore.instance`,
under its own name. The app creates and carries no object.

```ts
import { TrackCore } from "@trackcore/react-native";
import "@trackcore/react-native-health";

// On an iPhone: Apple Health
await TrackCore.instance.healthKit.requestAccess();
const result = await TrackCore.instance.healthKit.sync({ timezone: "Europe/London" });

// On Android: Health Connect
if ((await TrackCore.instance.healthConnect.hasAccess()) !== true) {
  await TrackCore.instance.healthConnect.requestAccess();
}
const result = await TrackCore.instance.healthConnect.sync({ timezone: "Europe/London" });
```

`healthKit` and `healthConnect` have the same calls: `availability`,
`openHealthConnectInstall`, `requestAccess`, `hasAccess` and `sync`. The one
that is not on this phone is still there: its `availability()` is
`"unavailable"`, it gives no access, and a sync through it sends nothing.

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

Pass `types` to `requestAccess` and `sync` to use fewer.

## How a sync behaves

- **It reads what is new.** The first sync reads the last 30 days
  (`lookbackDays`). Each one after reads from a day before the last
  (`overlapDays`), because a watch can hand the phone data hours late.
- **Nothing is stored twice.** A record sent again is counted in
  `duplicatesIgnored`. A quarter-hour whose figure has changed, or a night
  that has grown since it was first read, corrects the stored record.
- **Nothing is removed.** A record the user deletes in Apple Health or Health
  Connect stays in TrackCore. To remove it, call `healthData.delete` with its
  type and time range.
- **A type that cannot be read does not stop the others.** Its entry in
  `result.types` carries the error.
- **TrackCore refusing an upload stops the sync.** `result.stoppedBy` holds
  the error: no `health.sync` entitlement, no Data Processing Agreement on
  file (`dpa_required`), no signed-in user, no network.
- **A record the server refuses is reported, not thrown.** It is in that
  type's `rejections`, and the rest of the batch is stored.
- **It runs while the app is open.** There is no background sync in this
  version.

The time of the last sync is kept in memory by default, so the first sync
after a start reads the whole window again. That is correct, only slower. Hand
a `HealthSyncCursorStore` to `configureHealthSync` to keep it. Call it once,
after `configure`:

```ts
const cursors: HealthSyncCursorStore = {
  read: async (user, type) => {
    const at = await AsyncStorage.getItem(`tc_health|${user}|${type}`);
    return at === null ? null : new Date(at);
  },
  write: (user, type, at) => AsyncStorage.setItem(`tc_health|${user}|${type}`, at.toISOString()),
};
TrackCore.instance.configureHealthSync({ cursors });
```

## What differs between the two platforms

- **iPhone never says what was refused.** `requestAccess` resolving true means
  the user saw the screen. A refused type reads as empty, and `hasAccess`
  resolves null.
- **On Android `requestAccess` is true only when every type asked for was
  allowed**, and `hasAccess` says the same later.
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
- **Health Connect keeps a workout's energy and distance beside it**, not in
  it. They are read as the totals the same app recorded over the workout, and
  left out when the app may not read them.
- **Health Connect hands over 30 days** from before the user allowed access.
- **Health Connect may need installing** on Android 13 and older.
  `availability()` resolves `"needs_install"`, and `openHealthConnectInstall()`
  opens its store page.

## Install

The package ships TypeScript source, which Metro compiles. Install the health
library for each platform the app builds for; Metro links only that
platform's.

```sh
npm install @kingstinct/react-native-healthkit @react-native-healthkit/core react-native-nitro-modules   # iOS
npm install react-native-health-connect                                    # Android
```

`@react-native-healthkit/core` comes with the HealthKit library, but a React
Native app must list it itself: React Native links only the native packages
named in the app's own `package.json`. Without it `pod install` fails.

It needs `@trackcore/react-native` 0.14.0 or later: earlier versions cannot
send a workout or a sleep. React Native 0.79 or later. Both health libraries
are native code, so the app needs a **development build**; neither runs in
Expo Go. Each ships an Expo config plugin.

## iOS

Turn on the **HealthKit** capability for the app target in Xcode, then in
`Info.plist`. This package only reads; the second key is there because the
library's own setup lists it.

```xml
<key>NSHealthShareUsageDescription</key>
<string>Show your steps, workouts and sleep beside your nutrition.</string>
<key>NSHealthUpdateUsageDescription</key>
<string>The health library requires this key.</string>
```

## Android

`minSdkVersion` 26. In `AndroidManifest.xml`, one permission per type you
sync:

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

In `MainActivity.kt`, unless the app is built with Expo, where the library
does this itself:

```kotlin
import dev.matinzd.healthconnect.permissions.HealthConnectPermissionDelegate

override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    HealthConnectPermissionDelegate.setPermissionDelegate(this)
}
```

## Before you ship

Both stores review health access. Google Play asks for a Health Connect
declaration naming each data type and why the app reads it. Apple reads the
usage sentence above and expects the app to show the user something for the
data it asks for.

## Your own health source

`TrackCore.instance.healthKit` and `healthConnect` are each a
`TrackCoreHealthSync`. An app can also build one itself:
`new TrackCoreHealthSync({ client, store })` takes any `HealthStore`.
Implement it to sync from a source this package does not read, or to test your
app without a phone.
