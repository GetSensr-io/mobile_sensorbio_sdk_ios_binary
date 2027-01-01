# SensorBioSDK — Binary Distribution

Customer-facing binary distribution of the Sensr-Bio iOS SDK. This repository contains:

- **`Package.swift`** — the Swift Package you add to your app
- **`SDK_INTERFACE.md`** — the public API reference
- **`ExampleApp/`** — a reference SwiftUI integration you can build and run

## What ships

The frameworks are **attached to each GitHub release**, not stored in this
repository. Xcode downloads them on first resolve and verifies them against
the checksums in `Package.swift`; you do not fetch them yourself.

| Artifact | Contents |
|---|---|
| `SensorBioSDK.xcframework` | The SDK. Auth, dashboard / sleep / activity / biometric reads, recording orchestration, the upload pipeline, the BLE pairing and sync engine, and the on-device DSP (HRV / sleep / activity computation). |
| `PSP.xcframework` | Philips proprietary sleep library (PSP). Linked transitively — you never call into it. Replaced `LibFXC.xcframework` in 4.2.0. |

Both are iOS-only. Each ships a device slice (arm64) and a fat simulator
slice (arm64 + x86_64), so they run on Apple-silicon and Intel simulators
alike — including hosted simulator services such as Appetize. They cannot run
on macOS.

> Releases **3.0.0 through 3.2.0** shipped an arm64-only simulator slice.
> Building those for an x86_64 simulator fails with `unsupported Swift
> architecture`. Use 3.2.1 or later.

`import SensorBioSDK` is the only import your app needs.

## Requirements

- **Xcode 16.3+** (Swift 6.1 toolchain)
- **iOS 18+** deployment target
- **Bluetooth + Background Modes capabilities**, so the SDK can stay connected to the wearable and finish syncs while your app is backgrounded

## Integrating into your app

### 1. Add the package

In Xcode: **File → Add Package Dependencies…**, enter

```
https://github.com/GetSensr-io/mobile_sensorbio_sdk_ios_binary.git
```

choose **Exact Version** `8.0.0`, and add the `SensorBioSDK` library to your app target.

Or, if your app is itself a Swift package:

```swift
dependencies: [
    .package(
        url: "https://github.com/GetSensr-io/mobile_sensorbio_sdk_ios_binary.git",
        exact: "8.0.0"
    )
],
targets: [
    .target(
        name: "YourApp",
        dependencies: [
            .product(name: "SensorBioSDK", package: "mobile_sensorbio_sdk_ios_binary")
        ]
    )
]
```

That is the whole integration. There is no build-settings block to copy, no
`post_install` hook, and nothing to add to a `Podfile`.

### 2. There are no other dependencies to add

The SDK declares **no third-party packages**, and it does not need you to
declare any either. Everything it uses is compiled inside
`SensorBioSDK.xcframework`.

This is worth stating plainly because it is the opposite of the usual advice:
if a symbol appears to be missing, **do not add a package to satisfy it** — a
second copy of a library the SDK already contains is far more likely to break
your build than to fix it. Tell us instead: support@sensorbio.com.

The SDK coexists with anything else in your app, including apps that use
Firebase or Firestore.

### 3. Configure it at launch

```swift
import SwiftUI
import SensorBioSDK

@main
struct YourApp: App {
    init() {
        SB_SDK.environment = .production
    }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
```

### 4. Register a user

Registration needs one endpoint on **your own server**. Your organization's
SDK Key (`sbsk_…`) is long-lived and org-wide — whoever holds it can mint
tokens for any of your users — so your server keeps it and exchanges it for a
single-use `sdk_token` (`sbst_…`) worth one register-or-login, for one user,
for a few minutes.

Your server calls `POST /sdk/v1/token` with `Authorization: SDKKey sbsk_…` and
returns the `sdk_token` and `organization_id`. Your app passes both straight to
the SDK and registers:

```swift
let minted = try await YourBackend.fetchSensorBioToken()

SB_SDK.sdkCredentials = SB_SDKCredentials(
    organizationId: minted.organizationId,
    sdkToken: minted.sdkToken
)

let outcome = try await sensorBio.registerUser(userId: yourUserId)
```

That is the whole flow. **The SDK Key never reaches the device**, and there is
nothing else to configure — no separate org credential, no build settings, and
nothing to re-supply at launch. The organization id is remembered for you, so
an app relaunching into a restored session sets nothing.

`registerUser` also takes optional demographics and an activation code
(`birthday:`, `sex:`, `heightCm:`, `weightKg:`, `imperialUnits:`,
`activationCode:`). The first call for a given `userId` registers; later calls
log the same user back in.

Tokens are single use and expire in minutes. Get a fresh one per registration
and never cache one — the SDK clears `sdkCredentials` as it spends the token,
so a replay cannot happen by accident.

**[`SDK_INTERFACE.md` §5](./SDK_INTERFACE.md)** is the guide for whoever builds
that endpoint: the exchange contract, reference implementations, the error
table, and key rotation.

#### When a session ends

If a session dies beyond recovery — its refresh token expired after 60 days of
inactivity, or the SDK Key it was signed under was revoked — the SDK surfaces
`SB_AuthError.refreshTokenExpired`. Treat it as a sign-out: fetch fresh
credentials, set `sdkCredentials`, and call `registerUser` again with the same
`userId`. It logs the same user back into the same data.

The SDK deliberately does not do this behind your back. Rebuilding a session
needs a freshly minted token, the SDK cannot mint one, and holding on to
something that could is what used to put the organization key on devices.

### 5. Use the SDK

The entry point is the top-level `sensorBio` accessor (the singleton
`SB_SDK.shared`):

```swift
let dashboard = try await sensorBio.fetchDashboardData(
    date: Date(),
    tzOffset: Int32(TimeZone.current.secondsFromGMT() / 60)
)
```

See **[`SDK_INTERFACE.md`](./SDK_INTERFACE.md)** for the full public surface.

## Reference integration

**[`ExampleApp/`](./ExampleApp)** is a minimal SwiftUI app demonstrating the
whole pattern end to end. Open `ExampleApp.xcodeproj` and run it on a device.

It stands in for your backend in one file,
[`SDKTokenExchange.swift`](./ExampleApp/ExampleApp/SDKTokenExchange.swift),
which performs the SDK-Key → SDK-token exchange in the app so the example can
run without a server. **That file is the one part of the example you should
not copy** — its header explains why, and it is deliberately isolated so the
rest of the app shows the shape your app should actually have.

## Updating

1. In Xcode, **File → Packages → Update to Latest Package Versions**, or raise
   the pinned version in your `Package.swift`.
2. Rebuild.

`SDK_INTERFACE.md` documents breaking changes per release.

## Release notes

### v8.0.0 — December 31, 2026

This release removes three methods and marks some calls `@MainActor`, so an
integration that uses them needs the edits below.

**Breaking changes**

- **`requestPasswordReset(email:)` and `SB_RequestPasswordResetOutcome` are
  removed.** Users created with `registerUser` have no Sensor Bio password to
  reset. Delete the call.
- **`submitInsightsFeedback(insightId:feedback:)` is removed.** There is no
  replacement. `SB_InsightFeedback` stays as a field on insights.
- **`fetchRangeSpO2`, `rangeSpO2Updates`, `SB_SpO2RangeTrending` and
  `SB_SpO2RangeGraph` are removed.** Use `fetchDailySpO2`, `dailySpO2Updates`
  or `getSpO2(date:)`.
- **Some calls are now `@MainActor`:** `finishCurrentRecording()`,
  `pauseRecording()`, `resumeRecording()`, `endCoherence()`,
  `removeDeviceFromPairedDevices(_:)`, `clearPairedDevice()` and
  `reclassifyPairedDevice(macAddress:name:type:)`. Calls from the main actor
  don't change; from anywhere else, `await` them.

**Behavior changes**

- **Read the SDK's published properties on the main thread.** The SDK now
  publishes them all there. Reading or subscribing from a background thread
  can crash.
- **Sleep detection rules changed.** Sleeps under 20 minutes are no longer
  dropped for their length, and a merged sleep replaces every stored sleep it
  overlaps, which prevents duplicate nights. `sleepStored` fires only once a
  sleep is actually stored.

**New**

- **The `spo2` stream now delivers readings** when the band reports a valid
  SpO2 (70–100%). It was declared before but never sent anything.

**Fixes**

- Fixed a crash that could happen when uploads failed while the server was
  unreachable.

### v7.2.0 — December 10, 2026

This release covers 7.1.0 and 7.2.0. It removes the workout GPS API, so an
integration that reads it needs the edit below.

**Breaking changes**

- **No GPS on workouts.** `SB_WorkoutEntry.gps`, `SB_WorkoutDetail.gpsData`,
  `SB_GPSData` and `SB_GPSPoint` are removed; the SDK never recorded location.
  Delete any reads of `.gps` / `.gpsData` and any `gps:` / `gpsData:`
  initializer arguments.

**New**

- **Signal Studio notifications.** `fetchSignalStudioNotifications(date:)`
  returns the user's fired signals for a day, and
  `submitSignalStudioFeedback(eventId:action:)` records their response,
  including muting a signal for a while (§ 7.13).
- **`getDevicePackets` works in online mode too.** Raw device data is kept on
  the phone for 48 hours, whether or not it is also uploaded, so you can
  collect it as CSV in either mode.

**Behavior changes**

- **Failed firmware updates need no reset from you.** On band firmware before
  2.8.0, `updateFirmware` now sends the band the reset it needs before it
  throws. `.deviceResetRequired` is now retryable (`canRetry == true`): try
  again once the band reconnects. Don't call `reset()` after a failed update.
- **`reset()` is a factory reset.** The band deletes its settings and any
  unsynced data, then reboots. The docs used to call it a plain reset.
- **Detected activities stay until they're answered**, including past
  midnight, instead of being dropped at the end of the day.
- **Countdown sessions end at their target**, however late the stop arrives.
- **Recordings submit only after their data has uploaded**, and the SDK
  reconnects promptly when the network comes back.

**Improvements**

- Raw band data waiting to upload is encrypted on the device, and
  `signOut()` deletes the store files themselves.
- New analytics: `device sync overlap` events, and a `phase` / `progress` on
  `device firmware update failed`.
- The customer interface no longer exposes CryptoKit.

### v7.0.0 — December 3, 2026

This release changes how a stored session is restored, so an existing
integration needs the edit below before it builds against 7.0.0.

**Breaking changes**

- **`hydrateSession()` is now `async` and checks the session with the server.**
  It returns `SB_HydrateSessionResult` (`@discardableResult`), so add `await`.
  Call it on launch and every time the app comes to the foreground. When it
  returns `.needsRegistration`, mint fresh credentials and call `registerUser`
  again, the same thing you do for `reauthenticationRequired`. Until now a
  session the server had already rejected (common after a reinstall) still
  showed as signed in.

**New**

- **Privacy manifest.** `SensorBioSDK.framework` now ships its own
  `PrivacyInfo.xcprivacy`. `SDK_INTERFACE.md` § 1.5 lists what it declares, for
  your App Store privacy answers.

**Behavior changes**

- Connecting and setting up a band now runs on a single timeout. A setup
  timer left over from an earlier attempt can no longer drop a newer
  connection 15 seconds later.
- Until the org's settings have loaded, firmware checks report no update. They
  no longer fall back to the SDK's built-in baseline.
- Workout summaries for every activity now include sessions that are still
  uploading, not just meditations.

### v6.0.0 — December 1, 2026

This release changes two recording calls, so an existing integration may need
the edits below before it builds against 6.0.0.

**Breaking changes**

- **`createActivitySession(activityName:startDate:duration:)` now `throws`.**
  Inputs the server would refuse throw `SB_ManualActivityError`
  (`.nonPositiveDuration`, `.startsBeforeEarliest(earliest:)`,
  `.startsInFuture`) and nothing is queued, so they never turn into an upload
  that can't sync. Add `try`. Bound your start-date picker to the new
  `earliestManualActivityStart...Date()` and the date cases can't be reached.
- **`cancelCurrentRecording()` is now `@MainActor` and finishes synchronously.**
  Call it from the main actor, or `await` it. When it returns,
  `activeRecording` is `nil` and `recordingState` is `.idle`; the band stop
  happens in the background.

**New**

- **Active time on workout reports.** `headerMetrics` now always opens with
  `Session Time` (the wall clock, renamed from `Session`) and `Active Time`
  (the session less paused spans), then `Calories`. Step-based workouts carry
  five tiles, so wrap the list rather than assume one row.
  `SB_MeditationGraph.activeDuration` gives the same figure for meditations.
- **Analytics:** new `device data key` and `device license fetch failed` events.

**Behavior changes**

- `signOut()` discards any recording in flight without submitting it.
- A profile save no longer clears a photo the user has just uploaded.
- Meditation summaries include sessions that are still uploading.
- Deleting a workout removes it from the cached timeline right away.
- Connecting no longer stalls on the sleep-algorithm license fetch: it gives up
  after 8 seconds and tries again on the next connect.

### v5.0.0 — November 20, 2026

**Breaking changes**

- **`updateFirmware` no longer takes an image URL.** Call `updateFirmware()`
  (optionally with `delay:` / `size:`). The SDK downloads the image for
  `latestFirmwareVersion` from the Sensor Bio API with the signed-in user's
  session, then flashes it. Download progress streams on the new
  `firmwareDownloadProgress`, then flash progress on `firmwareProgress`.
- **Firmware update failures throw `SB_FirmwareUpdateError`.** Its `code`
  (`.noDevice`, `.noUpdateAvailable`, `.notAvailable`, `.downloadFailed`,
  `.flashFailed`, `.deviceResetRequired`, `.factoryResetRequired`, …) says what
  to tell the user, and `canRetry` says whether a retry can work. See the
  interface reference for the full table.
- **Analytics: `device errored` now sends one event per error type,** with a
  `reason` property in place of `error_type`. `device firmware update failed`
  gains the reasons `no_update_available`, `firmware_not_available` and
  `download_failed`.

**New**

- **Cardiac coherence sessions:** `startCoherence(activityName:settings:duration:minDuration:)`
  / `endCoherence()`, live readings on `coherence`, the running chart on
  `coherenceHistory`, and end-of-session results on `coherenceReport` (also
  readable later with `coherenceReport(startTsMillis:)`). Offer it only while
  `isCoherenceAvailable` is `true`.

**Behavior changes**

- Firmware above your organization's maximum raises `updateRequired` only when
  the server allows the downgrade.
- Detected workouts appear as soon as the band has synced them, without
  waiting for their uploads, so a "workout detected" notification can fire
  while the app is in the background.
- A stalled Bluetooth connect or sync now recovers on its own instead of
  needing an app restart.
- Dashboard "vs baseline" footers no longer briefly disappear when new data
  arrives.

### v4.3.1 — November 12, 2026

**Behavior changes**

- **Workouts with missing or sparse heart rate now report calories.** A minute
  with no usable HR is costed from the activity's MET value, and a workout whose
  HR covers less than half its minutes is costed from MET throughout, so an
  activity recorded without HR no longer reports 0 calories. This applies to
  the activity report and to `getCaloriesPoints(date:)`.
- A workout's first and last minutes are now charged by the share of the
  minute the session actually covers.
- Workout calorie totals no longer vary slightly from run to run. Step and
  workout calories are otherwise unchanged.

No API changes. This release also includes 4.3.0, which was not published
separately.

### v4.2.0 — November 4, 2026

**Packaging change**

- **`PSP.xcframework` replaces `LibFXC.xcframework`.** The Philips sleep
  library that ships alongside the SDK is now PSP. Swift Package Manager picks
  it up automatically; if you link the frameworks by hand, swap LibFXC for PSP.

**Behavior changes**

- **`dashboardUpdates(for:tzOffset:)` is the one read a dashboard needs.**
  Every value it yields is the whole day, including a new skin temperature tile
  (`.temperatureDashMetric`). The stress tile is present whenever the
  continuous stress index is on, with 0 for a day without readings. A past day
  it has already assembled is served from the device without a network call.
- **Offline mode:** `fetchDashboardData` and `dashboardUpdates` return the day
  assembled on the device instead of throwing `SB_OfflineModeError.unavailable`.
  Raw device data is kept on the phone instead of being discarded, and
  `isRawLoggingEnabled` follows the organization's setting.

**New**

- **`getDevicePackets(_:)`** exports the band's raw device data as CSV, a page
  at a time, in offline mode. A page is deleted only after your handler
  returns without throwing.
- **`getBiometricBaselines(date:)`** returns a day's resting HR, HRV,
  respiratory rate and SpO2 against their 30-day baselines, computed on the
  device. `getDashboardData(date:)` now shows them in its tile footers.
- **`SB_PopulationInsightsHistogram`** adds `insightValue`, `insightUnit` and
  `insightPercentage`, so you can build and localize the insight message.
  `insightText` is deprecated but still filled in.

**Improvements**

- On-device scores for past days are kept across launches, so revisiting a day
  no longer recomputes it.
- `fetchDailySpO2(date:)` now stores the day's points on the device, like the
  HR, HRV and respiratory-rate reads.
- Resting respiratory rate now matches the server: the median of the sleep's
  readings with heart-rate and HRV outliers removed, instead of a plain mean.

### v4.1.0 — October 27, 2026

**Breaking change**

- **The meditation score is removed.** `SB_MeditationGraph` no longer has
  `score`, `scoreFactors` or `scorePenalty`, and the `SB_MeditationScore`,
  `SB_MeditationScoreFactor`, `SB_MeditationScorePenalty` and
  `SB_MeditationScoreProcessState` types are gone. Delete any code that reads
  them. `hrLinearFit` / `hrvLinearFit` and the rest of the graph are unchanged.

**New**

- **Temperature trending.** `fetchDailyTemperature(date:)` returns a day's
  temperature from the server, and `fetchRangeTemperature(date:granularity:)`
  returns the week, month or year as nightly sleep and whole-day series.
- **`getSkinTemperature(date:)` fills in missing days.** When the device has
  no temperature for a day, it now fetches that day from the server, stores it
  and returns it. The signature is unchanged and it still returns `nil` on
  failure.

**Fixes**

- A recording the server rejects is now marked failed, with the reason,
  instead of showing as processing. A rejected spot check arrives as an error
  on the spot-check result.
- A spot check with no beat-to-beat data is refused before it is submitted,
  so it no longer leaves an "Insufficient Data" entry on the timeline.
- A finished recording is submitted once, so the user gets one
  "processing complete" notification instead of several.
- Stress index for past days now loads from the server and is tagged against
  that day's sleep.
- Editing a synced activity's calories or duration now updates its detail
  report, not just the timeline.
- Packet uploads keep their pending flag after a failed upload, and a batch
  that crosses midnight is filed under the right days.
- Heart-rate zones are ordered by the server's zone number.

### v4.0.0 — October 14, 2026

4.0.0 is a major version because the detected-activities API changes in ways
that break existing code. Read the first three bullets before you upgrade. It
also covers everything from 3.4.0 and 3.4.1, which were not published as
binaries.

**Breaking changes**

- **Detected activities have one read surface now.** `detectedActivitiesPublisher`
  is renamed `detectedActivities`. The `detectedActivities()` snapshot call is
  removed. Subscribe instead: the current list arrives as soon as you subscribe.
- **`confirmDetectedActivity` and `dismissDetectedActivity` are now `async`.**
  Call them with `await`, for example `Task { await sensorBio.confirmDetectedActivity(…) }`
  from a button action. `confirmDetectedActivity` is no longer `@MainActor`.
  Otherwise they behave as before.
- **New enum cases.** `SB_PairingFailure.bluetoothOff` and
  `SB_DashboardMetricType.stressIndexDashMetric` are new, so an exhaustive
  `switch` over either type needs a case for them.
- **`SDKGlobals.noOfDaysToSavePPGAndActivityPackets` is removed.** The SDK now
  keeps local history on the device until sign-out.
- **`modifySleepSession` now returns the server's status `String`**
  (`@discardableResult`). It throws a specific `SB_SleepWriteError` for each
  refusal (`.insufficientData`, `.invalidTimes`, `.sessionNotFound`), and
  `.modifyFailed(message:)` is now only the fallback for a code the SDK doesn't
  recognize. A `catch .modifyFailed` on its own no longer catches the known cases.

**New**

- **Continuous stress index.** For organizations running the
  `continuous_stress_index` algorithm, the SDK computes a stress index on the
  device and uploads it. Read a day with `getStressIndex(date:)` (on device) or
  `fetchStressIndex(date:)` (server). The dashboard carries the day's latest
  value as the new `.stressIndexDashMetric` tile.
- **Offline mode.** An organization can turn on offline mode in its white-label
  settings. Data then stays on the device: nothing is uploaded, and server reads
  throw `SB_OfflineModeError.unavailable`. On-device reads keep working.
- **Heart-rate zones are identified by `SB_HRZone`** (`.baseline`,
  `.zone1`…`.zone5`), with no display text, so you can name and localize zones
  yourself. Use `SB_HRMExerciseZone.zone` and `SB_Zone.zone`. `SB_HREffortZone`,
  `SB_HRMExerciseZone.description` and `SB_Zone.name` are deprecated and will be
  removed in the next major release.
- **Analytics events match Android.** `analyticsEvents` adds `device synced`,
  `device paired`, `device removed`, `device firmware update successful`,
  `device firmware update failed` and `device epoch updated`, and every event
  carries `phone_epoch`. `device sync failed due to missing sequence number` is
  renamed `device sync failed`, and it carries a `reason`.
- **Specific add-sleep errors.** `addSleepSession` now throws `.neverAsleep`,
  `.timeInFuture`, `.wakeUpNotAfterOnset` or `.invalidTimes` where it used to
  throw `.insufficientData` for every refusal. `.insufficientData` is still the
  fallback, so existing catches keep compiling.
- **`syncCompleted`, `hrSyncFinishedForActivity` and `sleepUploaded`** are now
  documented publishers.

**Behavior changes**

- **Workout zone cards add up to the workout.** `exerciseZoneList` ends with a
  `.baseline` row for time below zone 1, including time with no heart-rate
  reading. Its `yAxisLimitChartValue` is `0`, so leave it out of chart limit
  lines. `hexadecimalColor` is now the bar color that matches the HR chart, and
  `progressValue` is scaled against the longest row.
- **Pairing fails fast when Bluetooth is off.** `beginPairing()` publishes
  `.failed(.bluetoothOff)` within about a second instead of scanning until
  `.scanTimeout`.
- **Live recordings can be re-attached and canceled.** `awaitActiveRecordingCompletion()`
  and `cancelCurrentRecording()` now work on a recording started in this
  session, not only on one restored after the app was killed.
- **A night recorded in pieces is one sleep** in the on-device sleep reads, as
  it is on the server.
- **Yesterday's unanswered detected activities are retired at midnight**, so
  they don't carry over to the new day.
- `sleepStored` and `sleepDetected` fire once per sleep. Previously each fired
  twice.

**Fixes**

- Sensr V1 bands can take firmware updates again ("No firmware image").
- A band paired to a new account no longer brings over data the band recorded
  before that account was created.
- The on-device store recovers by itself if it can't be opened. Syncs no longer
  get stuck until a reinstall.
- Long sync backlogs are written off the main thread, and large upload backlogs
  are sent in bounded batches.
- The on-device database stays small: SwiftData history is purged after each sync.

### v3.3.0 — September 24, 2026

No API is removed or renamed — if 3.2.2 builds for you, 3.3.0 builds unchanged.
One behaviour change is worth reading before you upgrade: what a
`modifyWorkout` result means.

- **Editing a workout that is still uploading now works.** `modifyWorkout(action: .update, …)`
  used to come back `.notFound` for a recording the server had not ingested
  yet — including one the user was looking at on the timeline. The edit is now
  held on the device and sent the moment the recording lands. It survives a
  force-quit; signing out clears it.
- **`modifyWorkout`'s result is a verdict on the values, not on the network.**
  A retryable failure (no network, or the server not having the recording yet)
  now returns `.ok`, because the edit is safely stored and will be delivered.
  Only a rejection of the values themselves fails. If you show an error from
  this call, word it as "check these values", not "try again later".
- **Edited values show immediately.** `fetchWorkoutDetail(workoutTime:)`,
  `localWorkoutDetail(startTsMillis:)` and `localRecordingEntries()` all reflect
  a pending edit, offline and across a relaunch. Re-read after a successful save
  and you will show what the user typed.
- **Local rows can be edited and deleted.** Earlier guidance to disable delete
  or modify on locally-rendered timeline rows is withdrawn; the SDK decides
  whether each operation is a server call or a local one.
- **Heart-rate zones can be computed on the device** for organizations that
  enable the HR Zone algorithm, and drive the live-recording zone bands. The
  zones on a stored workout are still always the server's.
- **Auto-detected activities require the `auto_activity_detection` algorithm.**
  For organizations without it enabled, detected-activity bookends from the
  band are ignored and the detection publisher stays empty. User-started
  recordings are unaffected, and detections already stored stay available.
- **Countdown recordings end on their target** rather than on the next
  (late) timer tick.
- **A band in recovery mode can be paired and updated.** It can now pair and
  take a firmware update instead of stalling in configuration.

### v3.2.2 — September 21, 2026

A behaviour fix for hosts that pair a band **before** the user has a session. No
API change — if 3.2.1 builds for you, 3.2.2 is a drop-in replacement.

- **Pairing before sign-in no longer reports a broken session.** The SDK
  persists a confirmed pair and then reports the device link to the server. With
  no credential to send, that link call could not succeed, and the record the SDK
  had just written was read back as evidence that a session existed — so
  `reauthenticationRequired` fired at a user who had never signed in. Hosts turn
  that event into a sign-out, which meant a user creating an account could be
  signed out part-way through it. A band paired before authentication is no
  longer treated as evidence of a session.
- **The device link is deferred, not lost.** It is no longer sent when there is
  no credential; instead `signIn`, `createAccount` and `registerUser` each
  re-register whatever band is on record. Pair first or authenticate first —
  either order now links the band, at the first moment it can.
- **A later session loss is still reported.** `reauthenticationRequired` is sent
  at most once per episode and now re-arms on sign-out, so a genuine credential
  loss after signing back in is announced rather than silently swallowed.

### v3.2.1 — September 21, 2026

Packaging only. No API change and no behaviour change — if 3.2.0 builds and runs
for you, 3.2.1 is a drop-in replacement. It fixes two defects present in every
3.x release:

- **App Store and TestFlight uploads are no longer rejected.**
  `SensorBioSDK.framework` shipped without `CFBundleShortVersionString` in its
  `Info.plist`, so App Store Connect refused the whole IPA with
  **ITMS-90057 — "missing bundle version"**, naming our framework inside your
  app's `Frameworks/` directory. This blocked App Store submission as well as
  TestFlight, and there was no fix on your side short of repackaging our binary.
  The framework now carries both `CFBundleShortVersionString` and
  `CFBundleVersion`.
- **The simulator slice is now fat (arm64 + x86_64).** It was arm64-only, so
  building for an Intel simulator failed with
  `unsupported Swift architecture` in `SensorBioSDK-Swift.h` while emitting the
  module. This affected Intel Macs and, more commonly, hosted simulator services
  such as **Appetize** used for demos and review builds. Sleep staging is fully
  present on x86_64 — nothing is stubbed out — though a simulator still has no
  Bluetooth, so it cannot sync a wearable.

Both are now verified against the built artifact on every release, so neither can
regress silently.

### v3.2.0 — September 20, 2026

- **Brief surveys can now be submitted without waiting on the network, and without
  being lost if the recording hasn't reached the server yet.** `queueBriefSurvey(_:)`
  writes the answers to the SDK's own store and returns immediately, so your survey
  sheet can dismiss the moment the user taps Submit — there is nothing to await and
  no spinner to gate. The SDK then sends it once the recording it belongs to is known
  to have landed. This closes a real hole: a survey sent before its recording arrives
  has nothing to attach to, and the server accepts it, returns an empty id, and the
  answers are orphaned with nothing on screen to say so.
- **A queued survey shows up in your UI before it is sent.** Every read that returns
  a survey — `fetchWorkoutDetail`, `fetchMeditationGraph`, `fetchSleepDetail`,
  `sleepDetailUpdates`, `localWorkoutDetail`, `localMeditationGraph` — merges in what
  this device holds, with a not-yet-sent answer taking precedence over the server's
  copy until it lands. So there is nothing to stamp onto your model and nothing to
  refetch after a submit.
- **Editing a survey twice no longer risks a duplicate.** The stored row keeps the
  server's id across a screen teardown and a relaunch, so a second answer updates the
  existing survey instead of creating a new one.
- **`dismissBriefSurvey(type:timestampMillis:)` and
  `briefSurveyWasHandled(timestampMillis:)` record "asked and skipped"** so you don't
  re-offer a survey the user declined. Keep this out of your own `UserDefaults` — these
  rows are cleared on sign-out along with everything else, which a defaults key is not.
- **New `SB_SurveyError.notLinked`** distinguishes "the server accepted the call but
  attached the survey to nothing" from a transport failure. It is not a lost survey;
  the SDK re-sends once the record is confirmed. Don't stamp the empty id onto your model.
- **`submitBriefSurvey(_:)` is unchanged and still works**, but is now the discouraged
  path — it sends immediately with no gate and no local record, so it has the orphaning
  race described above. Prefer `queueBriefSurvey(_:)` unless the survey has no recording
  to wait on.
- **White-label settings survive a cold, offline launch.** The last fetched snapshot is
  persisted and restored during SDK init, so a signed-in user's install publishes its
  real settings from launch instead of falling back to the stock defaults. Settings are
  `nil` only on a fresh install or after sign-out.
- **A sleep the server has permanently rejected is no longer retried forever.** A
  rejection that will never succeed is now recognised as final instead of being requeued
  on every sync.
- **Sleep processing no longer over-fetches.** The Philips/FXC fetch is bounded to the
  sleep actually being processed rather than pulling an unbounded window.

### v3.1.1 — September 14, 2026

- **Heart rate is taken from the band's own heart-rate channel rather than derived from
  beat-to-beat intervals.** The derived figure could disagree with what the band itself
  reported; they now agree because there is only one source.
- Repins the bundled BLE SDK to v9.1.115 and guards against a missing resource bundle.

### v3.1.0 — September 14, 2026

- **Fixes account creation and password reset on a fresh install.** Checking
  whether an e-mail is available, requesting a password reset and completing
  one were all being sent down the authenticated path, so on a device with no
  stored session they were refused before they left the app: an activation code
  would verify and then the e-mail step failed immediately. Which calls need a
  session is now taken from the server's own list, so a call cannot be
  misclassified. If your app implements its own sign-up or forgot-password
  screens, they work again with no change on your side.
- **`reauthenticationRequired` is only sent when there was a session to lose.**
  It previously fired on any authenticated call made without a credential,
  including before the user had ever signed in — so a host that turns the event
  into a sign-out could sign out an account that was never signed in, during
  sign-up. The call itself still throws `SB_AuthError.missingAuthToken`
  whenever a credential is missing; only the event narrowed.
- **A data store that cannot be opened no longer deletes your user's history or
  crashes at launch.** A relaunch before the device's first unlock after a
  reboot cannot read the store files; the SDK used to delete and rebuild, then
  trap when the rebuild failed too. Deleting is now limited to genuine schema
  incompatibilities. Any other failure runs that one launch on an in-memory
  store and reopens the real one next launch, and band data is not acknowledged
  while the store is temporary, so nothing is lost.

### v3.0.1 — September 11, 2026

- **Fixes duplicate-symbol link errors if your app also links SwiftProtobuf,
  gRPC, SwiftNIO or BoringSSL.** 3.0.0 left every symbol of the libraries
  compiled inside the framework visible to your linker, so it saw two copies of
  each and refused to link — thousands of errors. Those symbols are now hidden;
  the SDK still uses them internally. Nothing changes in your code or your
  package declaration.
- **`SensorBioSDK.xcframework` is a dynamic framework again** rather than a
  static one, which is what makes hiding the symbols possible. Xcode embeds and
  signs it for you; there is nothing to configure.
- **The download is roughly a third of the size** — 69 MB unzipped, down from
  215 MB.
- If you worked around the 3.0.0 link errors by forcing the framework dynamic
  yourself, remove that workaround. It caused
  `JSONEncodingError.missingFieldNames` at runtime and is no longer needed.
- You may still see `objc: Class _TtC13SwiftProtobuf… is implemented in both`
  warnings in the console if your app links SwiftProtobuf too. They are
  expected and harmless: Objective-C registers classes by name regardless of
  symbol visibility, and no SDK API exposes those types, so the two copies
  never exchange objects.

### v3.0.0

- **Integration moves from CocoaPods to Swift Package Manager.** This is the
  breaking change in this release; the Swift API is unchanged. Remove the
  `pod 'SensorBioSDK'` line and its `post_install` block, and add the package
  as described above.
- **The SDK no longer brings any third-party dependencies into your project.**
  It previously required SwiftProtobuf, SwiftKeychainWrapper, KeychainAccess,
  SwiftQueue and CocoaMQTT to be resolved alongside it. All of them are now
  compiled inside the framework, along with its gRPC stack.
- **Fixes a crash for apps that use Firebase or Firestore.** Two gRPC
  implementations in one process could bind to each other's internals, and the
  app would die within seconds of the first Firestore request. The SDK now
  carries its own transport privately, so there is nothing left to collide.
- **Two xcframeworks instead of three.** `SensorBioBTSDK.xcframework` is now
  linked inside `SensorBioSDK.xcframework`; delete your copy of it.
- **The organization SDK Key no longer goes on the device.** `registerUser`
  authenticated with a single-use token, but every call *after* it presented
  the raw key, so apps had to hold one — which defeated the token exchange.
  Authenticated calls now use the session's own access token.
  `SB_SDKKeyCredentials` and `SB_SDK.sdkKeyCredentials` are removed; set
  `SB_SDK.sdkCredentials` with the `organization_id` and `sdk_token` your
  exchange returns, and call `registerUser(userId:)`.
- `sensorBio.sdkVersion` reports the real version. It previously returned
  `"UNKNOWN"` in every customer app.

## Support

For integration help, contact support@sensorbio.com.
