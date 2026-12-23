# Changelog

All notable changes to the Flutter application are documented here.

## 4.0.2 — မောင်ဝါ အမြဲလှုပ်ရှား + အသံ အမှန်တကယ် ထွက်

### ပြင်ဆင်မှုများ

- မောင်ဝါ အခု သူ့ဘာသာ အမြဲ လှုပ်ရှားနေပါတယ် — အပေါ်အောက် ခုန်၊
  ဘေးတိုက် ယိမ်း၊ အသက်ရှူ ပုံစံ သိသိသာသာ မြင်ရပါတယ်။
- မောင်ဝါကို နှိပ်လိုက်ရင် ချစ်ဖို့ကောင်းတဲ့ ပုံစံ အသစ်တစ်မျိုး
  ခဏ ပြောင်းပြီး sparkle လေးတွေနဲ့ တုံ့ပြန်ပါတယ်။
- မြန်မာအသံ အမှန်တကယ် ထွက်အောင် ပြင်ထားပါတယ် — audio routing
  သတ်မှတ်၊ အသံ တကယ် စတင်မှု စစ်ဆေး၊ online host နှစ်ခုနဲ့
  streaming အစားထိုး၊ device အသံကို အတင်းဖွင့် စမ်းသပ်ပါတယ်။

### Fixed

- Mascot idle motion is now clearly visible and continuous
  (bob/sway/breathe); tapping swaps to a cute reaction pose with a
  sparkle burst for ~1.2 s.
- Burmese voice audibility: explicit media/speech audio context,
  verified playback start, cached-file → URL streaming on two hosts
  → forced device TTS fallback chain.

## 4.0.1 — 3D မောင်ဝါ + အသံပြင်ဆင်မှု

### ပြင်ဆင်မှုများ

- မောင်ဝါကို 3D character အသစ်ဖြင့် အစားထိုးထားပါတယ် — pose ၁၈ မျိုး
  page တိုင်းမှာ ပါဝင်ပြီး ပုံအားလုံး အပြည့်အစုံ မြင်ရပါတယ်။
- Assistant နှင့် ကြေညာချက် အသံထွက်မှု ပြင်ထားပါတယ် — စာရှည်များကို
  အပိုင်းခွဲပြီး online မြန်မာအသံကို ဦးစားပေး ဖတ်ပြပေးပါတယ်။

### Fixed

- Maung War is now a padded 3D character shown whole (BoxFit.contain)
  in 18 poses across every page: no cropped arms/signs, no overlay.
- Burmese voice now actually speaks: long text is chunked for the
  online voice, which is tried before device TTS (some engines report
  Myanmar support but stay silent), with device TTS as fallback.

## 4.0.0 — မောင်ဝါ mascot UI အသစ်

### အသစ်ပါဝင်မှုများ

- အသက်ဝင်တဲ့ ကားလေး mascot "မောင်ဝါ" — အသက်ရှူ bounce၊
  နှိပ်ရင် ခုန်ပေါက် တုံ့ပြန်ပြီး ပင်မ၊ Assistant၊ ခရီးသွားနေဆဲ၊ ဆက်တင်
  စတဲ့ screen တွေမှာ လမ်းညွှန်ပေးပါတယ်။
- UI/UX အစဆုံး ပြန်ပြင်ထားပါတယ် — pastel cream နောက်ခံ၊ ထောင့်ဝိုင်း
  card ကြီးများ၊ အောက်ဘက် nav အလယ်မှာ မောင်ဝါ မျက်နှာ။
- Assistant အဖြေများကို မြန်မာအသံဖြင့် ဖတ်ပြပေးပါတယ် (အသံဖွင့်/ပိတ်
  ရွေးလို့ရပါတယ်)။ မှတ်တိုင် ကြေညာချက်အသံလည်း ဆက်ပါဝင်ပါတယ်။
- စာသားအသစ်အားလုံး မြန်မာဘာသာဖြင့် ရေးထားပါတယ်။

### Added

- Lively bus mascot "Maung War" guiding users across Home, Assistant,
  Trip Mode, Settings and empty states, with gentle breathing
  motion and a tap reaction.
- Full UI refresh: pastel cream background, large rounded cards, and a
  center bottom-nav mascot button.
- Assistant answers can be spoken aloud in Burmese (toggle in the
  Assistant header), alongside the existing Burmese voice announcements.

## 3.5.1 — black-screen startup fix

### Fixed

- App could sit on a black screen forever on launch: `main()` awaited
  notification/TTS/background-service setup before the first frame, and
  on phones whose TTS engine never answers (no Myanmar voice) that wait
  never ended. The UI now shows first; platform setup runs afterwards,
  time-boxed (TTS voice check 5s, notification/background init 8s), and
  degrades to the online cached voice instead of hanging.
- Launch window stays light (`#F8FAFC`, matching the light-only theme)
  even when the OS dark mode is on, so a slow first frame no longer
  looks like a dead black screen.

## Unreleased — Removed all API-dependent features; app is fully offline

### Removed

- All network/API features: bus updates feed and posting, votes, predictions, bus ETA, feedback submission, API-fetched notifications (incl. admin notification polling in the background service), Places (categories/places/emergency services), the single-place endpoint client, and the hidden YBS New page.
- `ApiService` (`lib/services/api_service.dart`), `places_page.dart`, `ybs_new_page.dart`, `bus_updates_feed.dart`, `modals.dart` (feedback/report dialogs), `device_service.dart` (vote device-id), `web_origin*.dart`, the `http` package dependency, and the `apiBase`/`placesApiBase` config + `--dart-define` overrides.
- Home no longer shows the API notification card or the Places quick action; Route Detail no longer shows live predictions/ETA/community bus positions or the report-update action; Settings no longer has the (API) feedback section. Tab indices are unchanged (Home 0, Assistant 1, Routes 2, Find Route 3, Favorites 4).
- Arrival alerts are unchanged in behaviour but are now purely local (GPS + locally persisted alert queue); local notifications infrastructure is kept for them.

## Unreleased — P0/P1/P2 hardening (post-3.4.3 audit)

### Fixed

- SQLite route store: awaited populate inserts (FK order), fingerprint-keyed repopulation so bundle updates no longer serve stale data, schema v2 migration, and SQLite now opens on the cache launch path too.
- Crash hardening: null-safe `fromJson` parsing for routes/stops/steps/favorites/history, per-entry skipping of malformed bundle/cache entries, and guarded background-alert coordinates.
- Background arrival alerts are opt-in again (`autoStart`/`autoStartOnBoot` off), admin notifications use their real title, and notification IDs no longer collide within the same second.
- API failures are now logged instead of silently swallowed; added `ApiService.fetchPlace(id)` for the single-place endpoint.
- Route planner: stop→routes index + proper queue, transfer limit raised to 4 (web parity) with a node budget.
- Android debug builds are no longer minified/shrunk.

## 3.4.3 — backfilled entry (3.3.6–3.4.3)

> Placeholder backfill: releases 3.3.6 through 3.4.3 (current app version
> `3.4.3+23` in `pubspec.yaml`) were shipped without changelog entries.
> Per-release details for that range were not recorded and still need to
> be reconstructed from git history by the maintainer.

## 3.3.5 — 2026-08-27

### Fixed

- Reworked Home quick actions to open Route Search, Routes, and Assistant as independent pages instead of relying on IndexedStack tab switching.
- Removed the embedded OpenStreetMap view from Stop Detail so nearest-stop navigation no longer enters the shared map/plugin path that could force-close the app; map opening remains available through an external Google Maps action.
- Added range-safe root tab selection and Material-safe standalone page wrappers for more predictable navigation.
- Added widget regression coverage for all three Home quick actions.

### Improved

- Bumped the Android release to `3.3.5+10`.

## 3.3.4 — 2026-08-27

### Fixed

- Restored a visible, keyboard-safe Assistant chat composer with a multiline Burmese input, send button, loading state, and stable widget keys.
- Removed the redundant re-plan card, map-picker controls, and duplicate per-step arrival-alert toggles from Route Plan Detail; route planning remains available from the Find Route tab.
- Added regression coverage for the Assistant composer and kept the light-only theme behavior covered.

### Improved

- Bumped the Android release to `3.3.4+9`.

## 3.3.3 — 2026-08-27

### Fixed

- Added an explicit route-directory empty state and a search clear action.
- Replaced generic route-directory copy with the route's actual display name and Burmese labels.
- Hardened route-bundle parsing so malformed entries, coordinates, and empty routes do not crash startup.
- Added spacing-tolerant and fuzzy stop-name matching, plus safe search failure handling.
- Made background GPS alerts opt-in, disabled boot auto-start, stopped the foreground service when the alert queue ends, and removed full-screen notification behavior.

### Improved

- Added disabled-button contrast and consistent Material button sizing for the light theme.
- Added a privacy policy document and aligned the in-app privacy explanation with the current data flow.
- Bumped the Android release to `3.3.3+8`.

## 3.3.2 — 2026-08-27

### Fixed

- Removed the broken Light/Dark mode switch and the Display & Theme settings page.
- Restored the original light-mode palette as the single app theme so text and cards keep consistent contrast across screens.
- Removed dark-mode preference persistence from local storage and app state.

### Improved

- Bumped the Android release to `3.3.2+7` for the Play Store update.

## 3.3.1 — 2026-08-27

### Fixed

- Temporarily hid YBS New from the Play Store build without deleting its implementation; its page, home shortcut, and tab item can be restored through one feature flag.
- Fixed quick-action navigation indices when the temporary tab is hidden.
- Made notification and background-service startup best-effort so platform-specific initialization failures do not block app boot.

### Improved

- Aligned the in-app version with the release version (`3.3.1+6`).
- Added upload-keystore signing support, Play Store App Bundle output, tester APK output, release metadata hashes, and CI signing-secret validation.
- Removed the unused battery-optimization bypass permission and added a regression test for the temporary feature flag.

## 3.3.0 — 2026-08-22

### Improved

Route-detail maps now provide a clearer live-tracking workflow. Recent community bus reports remain visible as blue markers, the user’s GPS position is shown separately, and the tracking control follows the user while tracking is active. Tapping the active tracking control now recenters the map on the user instead of requesting location permission again. The bus control remains available for manually refreshing reported positions.

## 3.2.0 — 2026-08-22

### Added

The Settings screen now includes a persistent Display & Theme section. Users can switch between light and dark mode, and the choice is restored on the next launch.

### Improved

The dark theme uses a dedicated Material 3 color scheme, dark app bar, dark input surfaces, and accessible contrast while preserving the YBS amber brand accent. The in-app What's New panel now lists only implemented features and includes the cross-platform web route-loading fix.

## 3.1.3 — 2026-08-22

### Fixed

- Fixed the Flutter web blank-screen startup failure caused by using `dart:io` gzip decoding for the bundled route data.
- Added a cross-platform `archive` decoder for web, Android, iOS, and desktop.
- Added a recoverable startup error screen with a Burmese retry action when local route data cannot be loaded.

### Improved

- Refreshed the dependency lock file for the current stable Flutter toolchain.
- Added GitHub Actions validation for dependency installation, analysis, tests, and the Flutter web release build.
- Updated the Flutter README to match the actual six-tab application and implemented API surface.

## 3.1.2 — 2026-08-21

- Fixed Flutter web route loading and published the first web-compatible release tag.

## 3.1.1 — 2026-08-21

- Refreshed Flutter dependencies and verified analysis, tests, and web release builds.
