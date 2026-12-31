# Changelog

What each App Store build of Rumosol (Khepri until 1.0.4) contains. TestFlight beta builds (the
separate `.beta` app) ship every merge to `main` and are not listed here.

## 1.0.8 — asks about notifications where it never had

- **Asks once per install.** iOS keeps the notification permission per install,
  but the app asked for it only in onboarding, which runs once per account.
  Anybody who signed up on the web, reinstalled or changed phones was never
  asked, and no reminder could reach them. They now see the notifications step
  once after signing in.
- Settings > Notifications says when they are off, with a button to iPhone
  Settings. Turning them on there works on return, not at the next launch.
- **Reminders at your own six o'clock.** An account made with Apple or Google
  starts on UTC, so its morning reminder came at six in UTC. The app now sets
  this iPhone's time zone on such an account. A zone already set is kept.
- The step names the morning check-in. It used to promise only reminders the
  person had set up.

## 1.0.7 — tapping a notification no longer closes the app

- **Notifications open the app again.** The tap handler was the `async` form of
  `userNotificationCenter(_:didReceive:)`, which Swift finishes on a background
  thread; UIKit asserts there and the app was killed as it opened. Every version
  before this one has it. The request that counts the open could die with it.
- The coach's buttons and Done on a first-week message count as an open too.
- Settings: "Missed check-in" is now "Check-in reminders", as on the web. It
  controls the daily 6 am reminder.

## 1.0.6 — the logo's colours

- **New colours**: blue for what can be tapped, teal for training, orange for
  food, deep blue for sleep and violet for the coach. Small text is easier to
  read in light and dark.

## 1.0.5 — new logo

- **New logo**: the app icon (light, dark and tinted), launch mark, emblem and
  its small cut are the Orbit, a figure with a star at its core inside ribbons
  that join training, food, sleep and plan. The light icon has a light ground
  again.

## 1.0.4 — Khepri becomes Rumosol

- **New name and look**: the app, its widgets, share extension and Siri
  phrases say Rumosol, with a new icon, launch mark, emblem and mascot.
- The 3D emblem on sign-in and the 3D mascot in onboarding are gone; the flat
  emblem and mascot take their place.
- Links on rumosol.com open in the app, as well as those on kheprios.com.

## 1.0.3 — fix for the launch crash on iOS 26

- **Opens again on iOS 26.** 1.0.2 (22) closed at launch on every iPhone
  running iOS 26: it was built with Xcode 27, and swift-collections, compiled
  by that toolchain, needed `swift_initBorrow`, a Swift runtime function only
  iOS 27 has. dyld refused to load the app before any of its code ran, so no
  crash reporter could see it. The 1.0.1 (14) archive has the same import.
  iOS 27 was unaffected, which is why it never showed on an iOS 27 phone.
- Uploads are built with Xcode 26.3 again, the Xcode the tests use.
- `scripts/min-ios-symbol-guard.sh` checks every Mach-O in the app against the
  oldest supported iOS runtime; CI runs it after the test build and fastlane
  runs it on every archive before upload.

## 1.0.2 — submitted 2026-11-24

The first build submitted since 1.0 (16) was withdrawn: `main` at the time of
submission, with everything listed under 1.0.1 and 1.0 below. Neither of those
versions was submitted on its own. Crew chat ships here together with the crew
rules, reporting and blocking (guideline 1.2).

## 1.0.1 — never submitted (shipped in 1.0.2)

- **Crew chat**: each crew has channels with live messages, replies,
  reactions, edits, pins and @mentions, unread badges on More, Crews and each
  crew, and per-crew notifications with an inline Reply. The crew rules are
  agreed before the first post; every message can be reported, and its author
  blocked from the message menu or the member list.

## 1.0 — never submitted (shipped in 1.0.2)

Version 1.0 was withdrawn from review (Developer Rejected) with build 16
attached; these changes came after it.

- **Meal plans built with AI** (#72): Nutrition › Plans › Build with AI. Goal,
  number of days, meals per day, carb level, foods to leave out and notes; the
  plan is fitted to the macro target and reviewed before saving.
- **Training weekdays** (#72): pick which days you train; plans keep each
  session within the time you have.
- **Progress checks** (#76): front, side and back photos with measurements,
  a reminder cadence, first-vs-latest comparison, and Today's body figure
  shaped by the latest check (outline-only skin).
- **Quick coach** (#93): hold the orb on Today and speak, or type; the reply
  appears over Today and is read aloud if you spoke. Each visit is a normal
  Coach chat.
- **Coach messages first** (#73): a lighter session on low recovery (with
  Undo) or a missed session moved, answered from the notification or Today.
- **Your week** (#71): 7 / 30 day recap, share image, post to friends.
- **Daily Post** (#75): one AI-written wellbeing post a day under More, with
  kudos and Ask the Coach.
- **Languages** (#68): Spanish, European and Brazilian Portuguese, and one
  Language setting.
- **Appearance** (#70): Light, Dark or System, saved to the account.
- **Optional meals** (#66), **knowledge reader** (#65), **styled coach
  reports** (#64), **body figure inside a translucent skin** (#67).
- Fixes: light/dark legibility of buttons (#69), background form-check
  uploads and the post-reboot unlock wait (#63).

## 1.0 (16) — submitted 2026-10-10, withdrawn

- Chat attachments, meal options, background and Lock Screen fixes (#56, #62).
- Permission explainers with a single Continue button (5.1.1(iv)).

## 1.0 (1–15)

First submissions: coach with memory, training plans with animated exercises,
check-ins, goals, water, sleep, habits, meals, journal, decisions, friends and
crews, Apple Health and Strava, widgets and Siri capture.
