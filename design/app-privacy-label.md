# App Privacy label: draft (not published)

Status: **draft only.** Nothing here has been entered in App Store Connect. The
App Privacy answers, the privacy policy and any App Store text change only with
Ben's explicit yes. Lift is internal-TestFlight only today; this is ready for
the day that changes.

Last updated: 6 Dec 2026, for the Coach prototype adding read-only Apple Health
(branch `lift-coach-prototype`).

## Answer for App Store Connect: "Data Not Collected"

Apple counts data as *collected* only when it leaves the device in a way the
developer (or a third party) can access. Lift has no server, no account, no
analytics, no ads, no crash reporting SDK and no tracking:

- Workouts, sets, set times, meals and settings live in the on-device SwiftData
  store, optionally synced through the user's **own private iCloud** database
  (CloudKit, `iCloud.com.benspink.lift`). The developer cannot read a user's
  private database, so this is not collection.
- Coach runs on Apple's on-device Foundation Model. Prompts and replies never
  leave the phone and are not saved.
- Apple Health data Coach reads (below) is read on the phone for one answer,
  kept in memory only, and never written to Lift's store, iCloud, logs or any
  network request.

So the label stays **Data Not Collected**, including after the Health change.
If any of the above changes (a server, analytics, crash reporting, sending
Health data anywhere), redo this draft first.

## What changed in this draft: Health & Fitness, read access

Previously Lift only **wrote** to Apple Health (finished workouts as Traditional
Strength Training; optional meal protein and calories). The Coach prototype adds
**read-only** access, asked for in context from Coach (never at launch, no forced
onboarding), and Coach works normally if the user declines:

| HealthKit type | Why Coach reads it | Leaves the device? |
| --- | --- | --- |
| Workouts | Context: workouts recorded in Health in the last 7 days | No |
| Heart rate | Shown next to each set (average and peak around the set, lowest during rest), matched by the set's completion time | No |
| Resting heart rate | 7-day trend, context only | No |
| Heart rate variability (SDNN) | 7-day trend, context only | No |
| Sleep analysis (asleep stages) | Nightly hours, 7-day trend, context only | No |

No new HealthKit **write** types were added.

App Store Connect mapping, if Health data were ever collected (it is not today):
"Health & Fitness → Health" and "Health & Fitness → Fitness", purpose "App
Functionality", not linked to identity, not used for tracking. Keep this row
here as the fallback answer; do not enter it while the data stays on device.

## Other places that must match

- `NSHealthShareUsageDescription` (project.yml): "Coach reads your workouts,
  heart rate, resting heart rate, heart rate variability and sleep to show them
  next to your sets. Nothing leaves your iPhone."
- `NSHealthUpdateUsageDescription`: unchanged (workout and optional meal writes).
- HealthKit entitlement `com.apple.developer.healthkit` was already on (writes);
  no clinical records (`health-records`) access.
- App Review guideline 5.1.3: Health data is not used for advertising or
  marketing, not sold, not stored in iCloud, and not disclosed to third parties.
- Privacy policy (when Lift has one): add a Health section with the table above
  and "read on your iPhone only, never stored or shared". Not published.
- Coach copy makes no medical claims: Health figures are labelled "context only,
  not a medical reading", and a model sentence that makes a medical claim or
  quotes a number the app didn't write is dropped.
