# Changelog

## 3.7.3

- Map robustness (user: "မရပါ" after 3.7.2, then "take reference
  from other YBS apps and fix everything in detail"): tiles now
  rotate through five curl-verified sources as primary+fallback
  pairs (OSM-DE/Esri, HOT/OSM.org, OpenTopoMap/OSM-DE) with an 8 s
  per-request timeout (flutter_map's default client has none, so a
  blocked host hung grey for minutes), error-tile eviction and a
  session-remembered working pair. A schematic grid background
  sits under the tiles; loading/switching/offline banners state
  what still works, and offline keeps route polyline, stop dots
  and labels visible with a retry button. Button zoom +/- and
  fit-route on every interactive map. Bundling offline Yangon
  tiles z11-14 was evaluated (~592 tiles / ~17 MB) and rejected
  (size + OSM bulk-download policy); CARTO placeholder tiles and
  Wikimedia 403 remain excluded. Android: INTERNET present, all
  tile URLs HTTPS, cleartext explicitly disabled.
- Stop search: picker rows show distance (from you / the other
  trip end) and serving line badges (YBS n, +more); no-match shows
  an explanation row instead of a dropdown that never appears;
  typed-but-not-tapped text auto-resolves to the best-ranked stop
  on search; same start/end is rejected with a message; hint
  shows Burmese/English/digit examples.
- Stop detail: map with labelled marker first, plus "start here /
  go here" actions into Find Route (was raw coordinates only).
- Route detail: taller map (260), stop-list tap centres the map
  and highlights the stop (trailing button opens stop detail),
  guidance card no longer falsely claims arrival at stop 1 when
  far from the line, stop subtitle no longer garbles empty
  road/township, location-permission denial explains itself.
- Map picker: Yangon-centre first frame (was stop-average),
  labels capped to the 8 nearest stops (was up to 40 overlapping),
  same-name kerbs deduped in the list, pan updates debounced,
  GPS failure explains the manual alternative.
- Stop-search ranking probed against all 1,573 real options:
  English name prefix beats road word-start (sule, kabar aye),
  Burmese township names/aliases find their township (လှိုင်,
  အင်းစိန်, မင်္ဂလာဒုံ/mingaladon), landmarks work (10 mile,
  ဒဂုံတက္ကသိုလ်), airport/လေဆိပ် stays honestly empty instead
  of fuzzy-matching လေတပ်, typo dalla finds ဒလ. Serving lines
  are matched by name AND <=400 m proximity (same-named stops in
  other townships no longer share the union of all lines), and
  train services read ရထား ဂ-၃, never raw train:ga-3.
- Terminus/line cards: turnaround distance is now precise
  haversine -- latlong2 Distance.as(Kilometer) rounds to whole
  km, so YBS 30 named ကွင်းကျောင်း (16.57 km) instead of သစ်တော
  (17.18 km), both "17 km". Lines cards end at the turnaround
  terminus, not the out-and-back last stop (was လှည်းကူးဈေး ->
  လှည်းကူးဈေး). End-label dots sit on the real stop coordinate
  (marker alignment), loading is a compact chip that no longer
  covers the centred stop/terminus, and attribution moved
  bottom-right so it cannot cover south-west terminus labels.
- Full-page audit at 390x844 and 360x640 (text scale 1.3),
  light and dark: bottom-nav Burmese labels overflowed their
  fixed height, AppBar title overflowed at large text, map
  picker bottom column overflowed on short screens, trip
  summary chips overflowed their Wrap, and train/favorites/
  settings ListTiles hid ink splashes inside decorated cards.
  All fixed; 40 page-size-theme regression tests added.
- Home: fourth quick action (Favorites) fills the grid; nearest
  stops explain an empty result when far from Yangon. Lines
  search hint names stop search too. Bottom-nav inactive labels
  and trip-bar secondary text meet contrast; chips get 48 dp tap
  targets. Emerald UI, Maung War mascot, voice/announcements
  untouched; no Wear, no new backend.

## 3.7.2

- Map tiles fixed: primary tile source switched from
  tile.openstreetmap.org (plain grey on the user's phone) to
  tile.openstreetmap.de with an automatic Esri World Street Map
  fallback per failed tile, error-tile eviction, a map-like
  loading background (never flat grey), on-map attribution, and a
  7-day (was 30-day) tile cache so failed tiles cannot stick.
  CARTO basemaps were tested and rejected (placeholder tiles).
- Route detail map now fits the whole route on the first frame
  with label padding (was centred on stop 1 at zoom 12); stop
  labels flip inward at map edges, go below the dot at the north
  edge, and colliding lower-priority labels hide instead of
  overlapping/clipping. Label style: white pill, hairline border,
  emerald accent bar on end labels, one line + ellipsis.
- Route polyline is drawn from the RAW stop sequence split on
  >4 km gaps. The old name-deduplicated sequence drew a straight
  diagonal from the terminus to a return-leg stop (YBS 30 ~17 km,
  YBS 1 ~39 km). Trip map legs use the same segment splitting, and
  the destination marker now sits on the actual leg-end stop
  (was the first same-named stop), included in the map fit.
- Route detail stats row rebuilt as three cells (total stops /
  start / turnaround terminus). The terminus is the farthest stop
  from the start, not the last name-unique stop (YBS 30 showed
  ရုံးရှေ့ / ၃၅ stacked at the right edge).
- Stop search rebuilt: exact > prefix > word-start > contains >
  road/township/English context ranking (was alphabetical/list
  order), space/ZWSP-insensitive, Burmese/Latin digit folding
  (35 finds ၃၅), စျေး/ဈေး spelling folding, trailing
  မှတ်တိုင်/ဂိတ် ignored, English name/road/township searchable,
  same-name kerbs within 350 m deduped with township shown to
  disambiguate the rest, nearest-first within a tier when location
  (or the other trip end) is known. Routes-tab search uses the
  same folding and matches any stop on a route, not only its
  first/last. Assistant stop resolution prefers prefix over
  contains. Voice/announcements untouched.

## 3.7.1

- Phone-screenshot UI/UX fixes: RouteBadge no longer stretches into a
  full-width bar in a Wrap (home nearest stops); nearest stops dedupe
  same-name kerb entries within 350 m and show name+distance on one
  line with compact badge chips below; map markers counter-rotate so
  labels stay horizontal and stop labels are zoom-dependent
  (ends/current/next/selected first, denser on zoom-in) instead of all
  116 at once; stop detail shows badge-only line chips, first 12 +
  expand; Find Route result header and plan step header wrap instead
  of clipping the line badge to a sliver.
- Trip next-stop single source of truth (trip_progress.dart): hero,
  banner, overlay, notification and trip bar all derive
  current/next/remaining from the tracker index; remaining before
  boarding equals the plan stop count. "Arrived" is no longer claimed
  from nearest-stop GPS alone. Live-position marker is smaller with
  its label below.
- Route-find accuracy: Assistant merges direct + BFS plans and shows
  the same distinct alternatives/ranking as Find Route (a faster
  transfer can now beat a slow direct); leg distance uses the same
  1-decimal format as the plan total. Voice chain untouched.

## 3.7.0

- Approved UI redesign (preview 13 screens): emerald #0A7E6B primary,
  white/#F6F7F9 surfaces, ink #0F2036 text, amber highlight only,
  per-line route badges, floating pill bottom nav (kept), map-first
  Home with search pill + nearest-stops bottom sheet, Trip Mode emerald
  hero with giant next-stop name under the map, Assistant headset
  avatar. Light theme only, no Wear.
- Living mascot: 18 transparent poses in assets/mascot/ (no cream
  disc), one per page as previewed (Route Plan Detail none; active
  Trip hero only). Visible idle bob/sway/tilt/breathing; tap jumps with
  squash and swaps pose; platform disableAnimations is respected.
- No behaviour change: voice v3.6.6 chain, once-only announcements,
  route accuracy, trip tombstone, data update, app icon choices, daily
  tips and trip share are untouched.

## 3.6.6

- Voice silent again -- bulletproof fix: hard watchdog on the
  serialized speak chain (one hung platform call queued every later
  announcement and the Settings test behind it forever); every TTS /
  player platform call time-boxed; speaking-lock heartbeat capped,
  stale takeover at 12 s, bounded wait then force-takeover, stale
  lock cleared on app start (a hung holder's heartbeat kept the lock
  fresh forever, deferring -- i.e. losing -- every announcement);
  background isolate reloads voice/mode/distance/vibration settings
  (toggle changes were invisible to it); clips and device TTS back
  on media volume (navigation-guidance stream can be muted while
  media volume is up); online clips played from the cache file, not
  BytesSource; Settings voice test shows route + reason diagnostic;
  definitively-silent announcements release their once-only claim
  for retry. Announcement rule unchanged: arrived+next and
  destination-near only, once each.

## 3.6.5

- Polish of existing features only (no new features): UI consistency,
  touch targets, contrast and screen-reader semantics on every page;
  faster search typing, route finding and Assistant answers; route
  edge cases (same origin/destination, transfer loops, ranking ties);
  voice announcement reliability (once-only rule kept) and offline
  voice pack cancel/progress; Burmese wording fixes.

## 3.6.4

- Voice announcements no longer overlap or repeat: exactly three
  announcements, each once per stop — arrived at stop X, next stop Y
  (same announcement), and destination-near warning once. Removed
  prepare/pre-alert, near-every-stop and trip-complete lines. One
  announcer only (background trip tracker); plan/route pages no
  longer speak too. Persisted dedupe keys + cross-isolate speaking
  lock so UI/background can never speak at the same time.

## 3.6.3

- Voice fixed end-to-end: reliable Myanmar voice detection (installed
  voice data, not just language listing), verified playback, fallback
  cached clip -> online voice (both hosts) -> forced device TTS,
  chunking for long announcements, corrupt-cache recovery, serialized
  announcements, exact announcement phrases in offline pack/prefetch.
- Floating bottom nav + trip bar: proper floating spacing/shadow,
  compact trip card, hidden while keyboard open, overlay window no
  longer blocks touches, stop/end state cannot resurrect, overlay
  permission race and settings toggle fixed.
- Full regression audit fixes: reverse-direction plans, data-load race,
  startup splash timeout, data-update stuck state, emergency dial
  visibility, dead settings button, holiday/nearest guards.

## 3.6.2

- Route search accuracy (Find Route + Assistant): recommended plan is now
  the best-scoring plan (estimated minutes incl. transfer/walk penalties,
  then transfers/stops/walking) instead of the arbitrary first result —
  a slower direct line no longer outranks a faster one. One travelled
  distance definition everywhere (consecutive-stop leg sum + walking), so
  card, leg row, detail and Assistant numbers agree. Duplicate plans
  removed. Assistant parser uses Burmese particles (ကနေ/မှ origin,
  ကို/သို့ destination) so destination-first phrasing no longer swaps the
  trip; near-me detection no longer triggers on နောက်.

- Route comparison cards: taller, badges fully visible, cleaner spacing,
  zero-walk shown as no walking needed, scroll hint added.
- Removed the Wear OS watch feature (settings section, sync service,
  wear module and dependency).

## 3.6.1

- နေ့စဉ် အကြံလေး: notification permission တောင်းပုံ ပြင်ပြီး၊ ငြင်းထားရင်
  ဖုန်း Settings ဖွင့်ပေးတဲ့ ခလုတ် ပါလာကာ ပြန်ဝင်လာရင် အလိုအလျောက်
  ဖွင့်ပေးပါတယ်။
- ခရီး ရပ်ပြီးရင် trip bar ပြန်မပေါ်တော့ပါ (background service ရဲ့
  stale cache က ရပ်ထားတဲ့ ခရီးကို ပြန်ဖန်တီးနေတာ ပြင်ပြီး)။
- Settings → Wear OS နာရီ: ချိတ်ထားတဲ့ နာရီ စစ်ရန်၊ စမ်းပို့ရန်၊
  နာရီမှာ app တင်ပုံ လမ်းညွှန် ပါလာပါတယ်။
- Fixed daily-tip notification permission flow (request result honored,
  open-settings fallback, auto-enable on resume), stopped trip no longer
  resurrects after restart, and added a Wear OS settings section with
  connected-watch check and test send.

## 3.6.0

- အသံ စမ်းရန် (Settings): speaks a Burmese line and reports the verified
  result (played / unverified / no voice) instead of assuming success.
- Offline အသံ pack: pre-download every stop announcement into the voice
  cache with progress, cancel/resume, size display and cache clear, so
  announcements work without internet.
- Data အသစ် စစ်ရန်: checks a static manifest for newer route data,
  downloads + validates (checksum when provided, full decode check) and
  applies it as an override with automatic fallback to bundled data.
- အနီးဆုံး မှတ်တိုင်: Home now shows the 5 nearest stops with walking
  distance/time (the card existed but was not wired into Home).
- Trip Mode map marker now glides smoothly between GPS fixes.
- Smaller/faster: train JSON ships gzipped (1.5 MB -> ~60 KB), tab pages
  build lazily on first visit, preferences + route data load in parallel.
- မှတ်တိုင်အနီး နေရာများ (Stop Detail): ဈေး/ဆေးရုံ/ကျောင်း/ဘဏ် စတဲ့
  category နှိပ်ရင် မြေပုံ app မှာ မှတ်တိုင်အနီး ရှာပြပေးပါတယ်
  (backend/API key မလို၊ နေရာနာမည် မဖန်တီးထားပါ)။
- Assistant အကြံပြု မေးခွန်း chip များ: တစ်ချက်နှိပ် မေးနိုင်ပြီး
  လမ်းကြောင်း data ရောက်လာရင် dynamic chip တွေပါ ထပ်ပါလာပါမယ်။
- အရေးပေါ် နံပါတ်များ (Settings): ရဲ 199 · မီးသတ် 191 · လူနာတင် 192
  တစ်ချက်နှိပ် ဖုန်းခေါ် app ဖွင့်ပေးပါတယ်။
- နေ့စဉ် အကြံလေး notification (opt-in, မူလ ပိတ်): မနက် ၈ နာရီတိုင်း
  အကြံ ၃၀ ခု အလှည့်ကျ ပို့ပေးပါတယ်။
- Wear OS companion (android/wear module): နာရီမှာ နောက်မှတ်တိုင်
  ပြပေးပြီး ဖုန်းက Data Layer နဲ့ trip state ပို့ပေးပါတယ်
  (နာရီမှာ စမ်းရန် လိုအပ်သေးသည်)။
- လမ်းကြောင်း နှိုင်းယှဉ်ချက် (Find Route): ရွေးချယ်စရာ ၂-၃ ခုကို
  အချိန်/ပြောင်းစီး/မှတ်တိုင်/လမ်းလျှောက် နှိုင်းယှဉ်ကတ်နဲ့ ပြပြီး
  အမြန်ဆုံး/ပြောင်းစီး အနည်းဆုံး စတဲ့ badge တပ်ပေးပါတယ်။
- မိသားစုဆီ ပို့ရန် (Trip Mode): လက်ရှိ/နောက်မှတ်တိုင်၊ ဆင်းမည့်နေရာ၊
  ကျန်မှတ်တိုင်၊ လိုင်းနဲ့ Play Store link ကို system share sheet နဲ့
  ပို့နိုင်ပါတယ် (server/account/live tracking မလို)။
- App Icon ရွေးချယ်မှု (Settings): အဝါ (မူလ)/အစိမ်း/အပြာ launcher
  icon activity-alias နဲ့ ပြောင်းနိုင်ပါတယ်။
- ရုံးပိတ်ရက် သတိပေးချက်: ၂၀၂၆ မြန်မာ ရုံးပိတ်ရက် စာရင်း
  (အနီးစပ်ဆုံး)၊ နီးရင် Home မှာ အချိန်ဇယား ကွာနိုင်ကြောင်း ပြပါတယ်။
- Assistant မှတ်ဉာဏ်: အမြဲသွားနေကျ လမ်းကြောင်းကို ဖုန်းထဲမှာပဲ
  မှတ်ထားပြီး အကြံပြု chip ပြပါတယ်၊ Settings မှာ ရှင်းလို့ရပါတယ်။


## 3.5.2

- Restored the stable 3.5.1 experience (pre-mascot UI and voice behavior).
- Version/build bumped so Play Store accepts the rollback update.


All notable changes to the Flutter application are documented here.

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
