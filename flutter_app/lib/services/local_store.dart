import 'dart:convert';
import '../data/trip_progress.dart';
import 'dart:math';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';
import '../models.dart';
import '../util/app_log.dart' show logError;

/// Parses a persisted JSON list entry-by-entry: entries that are not JSON
/// objects, or that fail to parse, are skipped instead of discarding the
/// whole list (favorites / history / alert queue survive one bad entry).
List<T> _parseEntryList<T>(
  Object? decoded,
  T Function(Map<String, dynamic>) fromJson,
  String context,
) {
  if (decoded is! List) return <T>[];
  final out = <T>[];
  for (final e in decoded) {
    if (e is! Map) continue;
    try {
      out.add(fromJson(Map<String, dynamic>.from(e)));
    } catch (err, st) {
      logError(context, err, st);
    }
  }
  return out;
}

/// Local persistence: user id, favorites, trip history, saved trips,
/// last-seen notification. Mirrors the web localStorage helpers.
class LocalStore {
  LocalStore._();
  static final LocalStore instance = LocalStore._();

  SharedPreferences? _prefs;
  Future<SharedPreferences> get _p async =>
      _prefs ??= await SharedPreferences.getInstance();

  static const _favRoutesKey = 'ybs-fav-routes';
  static const _favStopsKey = 'ybs-fav-stops';
  static const _tripHistoryKey = 'ybs_trip_history';
  static const _savedTripsKey = 'ybs_saved_trips';
  static const _vibrationEnabledKey = 'ybs_vibration_enabled';
  static const _arrivalDistanceKey = 'ybs_arrival_distance_meters';
  static const _arrivalModeKey = 'ybs_arrival_alert_mode';
  static const _batterySaverKey = 'ybs_arrival_battery_saver';

  static const alertModeBoth = 'both';
  static const alertModeSound = 'sound';
  static const alertModeVibration = 'vibration';

  /// Arrival-alert notification channel IDs. On Android 8+ vibration is a
  /// channel property (per-notification flags are ignored) and a channel's
  /// settings are frozen once created, so the legacy 'ybs_arrival' channel
  /// vibrates forever regardless of the in-app vibration setting. Two new
  /// channels let posting code honor the setting by choosing the channel:
  /// [arrivalChannelVib] vibrates, [arrivalChannelNoVib] never does.
  static const legacyArrivalChannel = 'ybs_arrival';
  static const arrivalChannelVib = 'ybs_arrival_vib';
  static const arrivalChannelNoVib = 'ybs_arrival_novib';

  /// Strong vibration pattern for the vibrating arrival channel; matches
  /// the pattern used by the background service's Vibration.vibrate calls.
  static final Int64List arrivalVibrationPattern = Int64List.fromList(const [
    0,
    400,
    150,
    400,
    150,
    400,
    150,
    400,
  ]);

  /// The arrival channel to post to for a given effective vibration choice.
  static String arrivalChannelId(bool useVibration) =>
      useVibration ? arrivalChannelVib : arrivalChannelNoVib;

  /// Display name matching [arrivalChannelId]'s channel.
  static String arrivalChannelName(bool useVibration) =>
      useVibration ? 'Arrival Alerts' : 'Arrival Alerts (No Vibration)';

  Future<int> arrivalAlertDistanceMeters() async {
    final p = await _p;
    await p.reload();
    return p.getInt(_arrivalDistanceKey) ?? 200;
  }

  Future<void> setArrivalAlertDistanceMeters(int meters) async {
    final p = await _p;
    await p.setInt(_arrivalDistanceKey, meters.clamp(100, 500));
  }

  Future<String> arrivalAlertMode() async {
    final p = await _p;
    await p.reload();
    return p.getString(_arrivalModeKey) ?? alertModeBoth;
  }

  Future<void> setArrivalAlertMode(String mode) async {
    final p = await _p;
    final value =
        <String>{
          alertModeBoth,
          alertModeSound,
          alertModeVibration,
        }.contains(mode)
        ? mode
        : alertModeBoth;
    await p.setString(_arrivalModeKey, value);
  }

  Future<bool> arrivalBatterySaver() async {
    final p = await _p;
    return p.getBool(_batterySaverKey) ?? false;
  }

  Future<void> setArrivalBatterySaver(bool enabled) async {
    final p = await _p;
    await p.setBool(_batterySaverKey, enabled);
  }

  Future<bool> vibrationEnabled() async {
    final p = await _p;
    await p.reload();
    return p.getBool(_vibrationEnabledKey) ?? true;
  }

  Future<void> setVibrationEnabled(bool enabled) async {
    final p = await _p;
    await p.setBool(_vibrationEnabledKey, enabled);
  }

  // ---- Voice announcements (Burmese TTS) ----
  static const _voiceEnabledKey = 'ybs_voice_announcements_enabled';

  /// Spoken next-stop announcements during a trip (default on).
  Future<bool> voiceAnnouncementsEnabled() async {
    final p = await _p;
    // Reload: the background isolate caches SharedPreferences, so a
    // voice toggle flipped in the UI isolate was invisible here until
    // the service restarted -- announcements stayed silent (or kept
    // speaking) against the user's setting.
    await p.reload();
    return p.getBool(_voiceEnabledKey) ?? true;
  }

  Future<void> setVoiceAnnouncementsEnabled(bool enabled) async {
    final p = await _p;
    await p.setBool(_voiceEnabledKey, enabled);
  }

  // ---- Announcement dedupe + cross-isolate speaking lock ----
  // UI and background isolates each run their own VoiceService queue,
  // so without this the same announcement could be spoken twice at
  // once (voices overlapping). Claims are persisted and reloaded
  // before checking, so whichever isolate claims first wins.
  static const _announcedKeysKey = 'ybs_announced_keys';
  static const _speakingLockKey = 'ybs_speaking_lock';

  /// Atomically (best-effort across isolates) claims [key]: true the
  /// first time, false for every repeat. Call BEFORE speaking.
  Future<bool> claimAnnouncement(String key) async {
    final p = await _p;
    await p.reload();
    final keys = p.getStringList(_announcedKeysKey) ?? <String>[];
    if (keys.contains(key)) return false;
    keys.add(key);
    // Bounded: keep the most recent 200 claims.
    final trimmed = keys.length > 200 ? keys.sublist(keys.length - 200) : keys;
    await p.setStringList(_announcedKeysKey, trimmed);
    return true;
  }

  /// Undoes a claim when the announcement definitively never played
  /// (no voice route at all), so a later tick may retry it once a
  /// route exists. Never call this after audio may have played:
  /// that would break the once-only rule.
  Future<void> releaseAnnouncementClaim(String key) async {
    final p = await _p;
    await p.reload();
    final keys = p.getStringList(_announcedKeysKey) ?? <String>[];
    if (keys.remove(key)) await p.setStringList(_announcedKeysKey, keys);
  }

  /// A speaking lock older than this is stale: its holder died or hung
  /// mid-announcement and must never block voice forever. Short on
  /// purpose -- a live holder heartbeats well inside this window, and
  /// the heartbeat itself is capped (see VoiceService.speakOncePhrases)
  /// so even a hung-but-alive holder goes stale.
  static const speakingLockStaleMs = 12000;

  /// Pure lock decision, unit-tested: acquire when free, ours, stale,
  /// corrupt, or forced. [force] is the last-resort takeover after a
  /// bounded wait -- a possibly-overlapping announcement beats a
  /// permanently silent one.
  static bool canAcquireSpeakingLock({
    required String? holderOwner,
    required int holderAtMs,
    required int nowMs,
    required String owner,
    bool force = false,
  }) {
    if (force) return true;
    if (holderOwner == null || holderOwner == owner) return true;
    return nowMs - holderAtMs >= speakingLockStaleMs;
  }

  /// One voice at a time across isolates: succeeds when no other
  /// isolate holds a fresh lock (see [canAcquireSpeakingLock]).
  Future<bool> tryAcquireSpeakingLock(
    String owner, {
    bool force = false,
  }) async {
    final p = await _p;
    await p.reload();
    final raw = p.getString(_speakingLockKey);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (raw != null) {
      try {
        final m = Map<String, dynamic>.from(json.decode(raw) as Map);
        final at = (m['at'] as num?)?.toInt() ?? 0;
        if (!canAcquireSpeakingLock(
          holderOwner: m['owner']?.toString(),
          holderAtMs: at,
          nowMs: now,
          owner: owner,
          force: force,
        )) {
          return false;
        }
      } catch (_) {
        // Corrupt lock: take over below.
      }
    }
    await p.setString(
      _speakingLockKey,
      json.encode({'owner': owner, 'at': now}),
    );
    return true;
  }

  /// App-start cleanup: drop a speaking lock left stale by a killed /
  /// hung previous process so the first announcement is never deferred
  /// behind a dead holder. A fresh lock (background service speaking
  /// right now) is left alone.
  Future<void> clearStaleSpeakingLock() async {
    final p = await _p;
    await p.reload();
    final raw = p.getString(_speakingLockKey);
    if (raw == null) return;
    try {
      final m = Map<String, dynamic>.from(json.decode(raw) as Map);
      final at = (m['at'] as num?)?.toInt() ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - at >= speakingLockStaleMs) {
        await p.remove(_speakingLockKey);
      }
    } catch (_) {
      await p.remove(_speakingLockKey);
    }
  }

  Future<void> releaseSpeakingLock(String owner) async {
    final p = await _p;
    await p.reload();
    final raw = p.getString(_speakingLockKey);
    if (raw == null) return;
    try {
      final m = Map<String, dynamic>.from(json.decode(raw) as Map);
      if (m['owner'] == owner) await p.remove(_speakingLockKey);
    } catch (_) {
      await p.remove(_speakingLockKey);
    }
  }

  // ---- Daily tip notification (opt-in, default OFF) ----
  static const _dailyTipKey = 'ybs_daily_tip_enabled';

  Future<bool> dailyTipEnabled() async {
    final p = await _p;
    return p.getBool(_dailyTipKey) ?? false;
  }

  Future<void> setDailyTipEnabled(bool enabled) async {
    final p = await _p;
    await p.setBool(_dailyTipKey, enabled);
  }

  // ---- Launcher icon choice (feature 48) ----
  static const _appIconKey = 'ybs_app_icon_choice';

  Future<String> appIconChoice() async {
    final p = await _p;
    return p.getString(_appIconKey) ?? 'amber';
  }

  Future<void> setAppIconChoice(String id) async {
    final p = await _p;
    await p.setString(_appIconKey, id);
  }

  /// Assistant memory (feature 53) is derived from trip history and
  /// stored only on this phone; clearing it removes that history.
  Future<void> clearAssistantMemory() => clearTripHistory();

  // ---- App language ----
  static const _languageKey = 'ybs_language';
  static const languageBurmese = 'my';
  static const languageEnglish = 'en';

  /// UI language: [languageBurmese] (default) or [languageEnglish].
  /// Anything unrecognized falls back to Burmese.
  Future<String> language() async {
    final p = await _p;
    final value = p.getString(_languageKey);
    return value == languageEnglish ? languageEnglish : languageBurmese;
  }

  Future<void> setLanguage(String language) async {
    final p = await _p;
    await p.setString(
      _languageKey,
      language == languageEnglish ? languageEnglish : languageBurmese,
    );
  }

  // ---- GPS poll interval (arrival alerts + trip tracking) ----
  static const _pollSecondsKey = 'ybs_arrival_poll_seconds';

  /// Allowed values for [arrivalPollSeconds], shown as choices in Settings.
  static const pollSecondsOptions = <int>[15, 30, 60, 90];
  static const defaultPollSeconds = 30;

  /// How often (seconds) the background service wakes up to check GPS for
  /// arrival alerts and trip tracking. Default 30 s (the historical fixed
  /// interval); battery-saver mode stretches it (see the service).
  Future<int> arrivalPollSeconds() async {
    final p = await _p;
    final value = p.getInt(_pollSecondsKey) ?? defaultPollSeconds;
    return pollSecondsOptions.contains(value) ? value : defaultPollSeconds;
  }

  Future<void> setArrivalPollSeconds(int seconds) async {
    final p = await _p;
    await p.setInt(
      _pollSecondsKey,
      pollSecondsOptions.contains(seconds) ? seconds : defaultPollSeconds,
    );
  }

  // ---- Floating trip overlay ----
  static const _overlayEnabledKey = 'ybs_overlay_enabled';

  /// Whether the floating trip overlay may be shown while a trip is active
  /// (Settings toggle, default off). The Android "display over other apps"
  /// permission is still required and is requested when a trip starts.
  Future<bool> overlayEnabled() async {
    final p = await _p;
    return p.getBool(_overlayEnabledKey) ?? false;
  }

  Future<void> setOverlayEnabled(bool enabled) async {
    final p = await _p;
    await p.setBool(_overlayEnabledKey, enabled);
  }

  // ---- Active trip (trip mode) ----
  // Persisted so the background service can keep tracking the trip — every
  // stop to pass, in order — while the app is closed or the screen is off,
  // exactly like the arrival-alert queue above. Shape:
  // {
  //   'active': true,
  //   'destination': String,
  //   'stops': [ {'name': String, 'lat': num, 'lng': num,
  //               'kind': 'board'|'stop'|'transfer'|'walk'|'final'} ],
  //   'index': int,          // next stop to pass (into 'stops')
  //   'announced': int,      // highest stop index already pre-announced
  //   'distanceMeters': num?,// last computed distance to stops[index]
  //   'updatedAt': int,      // epoch ms of the last progress write
  // }
  static const _tripStateKey = 'ybs_trip_state';

  Future<void> saveTripState(
    List<Map<String, dynamic>> stops, {
    required String destinationName,
    String routeLabel = '',
  }) async {
    final p = await _p;
    final normalized = stops
        .where((s) => s['name'] != null && s['lat'] != null && s['lng'] != null)
        .map(
          (s) => <String, dynamic>{
            'name': s['name'].toString(),
            'lat': (s['lat'] as num).toDouble(),
            'lng': (s['lng'] as num).toDouble(),
            'kind': s['kind']?.toString() ?? 'stop',
          },
        )
        .toList();
    if (normalized.isEmpty) {
      await p.remove(_tripStateKey);
      return;
    }
    await p.setString(
      _tripStateKey,
      json.encode(<String, dynamic>{
        'active': true,
        'tripId': '${DateTime.now().millisecondsSinceEpoch}',
        'destination': destinationName,
        'routeLabel': routeLabel,
        'stops': normalized,
        'index': 0,
        'announced': -1,
        'distanceMeters': null,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      }),
    );
  }

  /// The persisted trip state, or null when no trip is active (never
  /// started, ended, or corrupt — corrupt data is dropped, not thrown).
  Future<Map<String, dynamic>?> getTripState() async {
    final p = await _p;
    // UI and background-service isolates each cache SharedPreferences;
    // without reload a trip stopped in one isolate stays visible (and
    // gets written back) in the other.
    await p.reload();
    final raw = p.getString(_tripStateKey);
    if (raw == null) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is! Map) return null;
      final m = Map<String, dynamic>.from(decoded);
      if (m['active'] != true) return null;
      if (m['stops'] is! List || (m['stops'] as List).isEmpty) return null;
      return m;
    } catch (e, st) {
      logError('LocalStore.getTripState', e, st);
      return null;
    }
  }

  /// The ordered stop list of a trip state map (defensively parsed).
  static List<Map<String, dynamic>> tripStopsOf(Map<String, dynamic> trip) {
    final raw = trip['stops'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((s) => s['lat'] is num && s['lng'] is num)
        .toList();
  }

  /// Advances/persists trip progress (called by the background service on
  /// each poll tick and by the UI when a trip starts/ends).
  Future<void> updateTripProgress({
    required int index,
    required int announced,
    double? distanceMeters,
  }) async {
    final p = await _p;
    await p.reload();
    final raw = p.getString(_tripStateKey);
    if (raw == null) return;
    try {
      final decoded = json.decode(raw);
      if (decoded is! Map) return;
      final m = Map<String, dynamic>.from(decoded);
      // Stopped-trip tombstone: a late background tick must never
      // resurrect a trip the user ended.
      if (m['active'] != true) return;
      m['index'] = index;
      m['announced'] = announced;
      m['distanceMeters'] = distanceMeters;
      m['updatedAt'] = DateTime.now().millisecondsSinceEpoch;
      await p.setString(_tripStateKey, json.encode(m));
    } catch (e, st) {
      logError('LocalStore.updateTripProgress', e, st);
    }
  }

  /// Ends the trip with a tombstone instead of removing the key: the
  /// background isolate's cached copy would otherwise be written back
  /// by its next progress update, resurrecting the stopped trip on
  /// the next app entry.
  Future<void> clearTripState() async {
    final p = await _p;
    await p.setString(
      _tripStateKey,
      json.encode(<String, dynamic>{
        'active': false,
        'stoppedAt': DateTime.now().millisecondsSinceEpoch,
      }),
    );
  }

  /// Pure check used by tests: a persisted trip map only counts as
  /// active when explicitly active with a non-empty stop list.
  static bool isTripActive(Map<String, dynamic>? trip) =>
      trip != null &&
      trip['active'] == true &&
      trip['stops'] is List &&
      (trip['stops'] as List).isNotEmpty;

  /// Compact payload shared with the floating overlay (via
  /// FlutterOverlayWindow.shareData) describing the current trip progress.
  /// Kept here so the background service, the in-app trip bar and the plan
  /// page all build the exact same shape.
  static Map<String, dynamic> tripOverlayPayload(Map<String, dynamic> trip) {
    final stops = tripStopsOf(trip);
    final index = (trip['index'] as num?)?.toInt() ?? 0;
    final distance = (trip['distanceMeters'] as num?)?.toDouble();
    // One derivation for hero/banner/overlay/notification/trip-bar:
    // next/remaining/current can never disagree between surfaces.
    final view = tripProgressView([
      for (final s in stops) s['name']?.toString() ?? '',
    ], index);
    return <String, dynamic>{
      'tripActive': true,
      'nextStop': view.nextStop,
      'currentStop': view.currentStop,
      'remaining': view.remaining,
      'index': view.index,
      'total': view.total,
      'distanceMeters': distance,
      'destination': trip['destination']?.toString() ?? '',
      'routeLabel': trip['routeLabel']?.toString() ?? '',
    };
  }

  /// Payload that tells the overlay to close itself.
  static const tripOverlayInactivePayload = <String, dynamic>{
    'tripActive': false,
  };

  // ---- Favorite routes ----
  Future<Set<String>> favRoutes() async {
    final p = await _p;
    final raw = p.getString(_favRoutesKey);
    if (raw == null) return {};
    try {
      final decoded = json.decode(raw);
      if (decoded is! List) return {};
      return decoded.map((e) => e.toString()).toSet();
    } catch (e, st) {
      logError('LocalStore.favRoutes', e, st);
      return {};
    }
  }

  Future<void> setFavRoutes(Set<String> ids) async {
    final p = await _p;
    await p.setString(_favRoutesKey, json.encode(ids.toList()));
  }

  // ---- Favorite stops ----
  Future<Set<int>> favStops() async {
    final p = await _p;
    final raw = p.getString(_favStopsKey);
    if (raw == null) return {};
    try {
      final decoded = json.decode(raw);
      if (decoded is! List) return {};
      return decoded
          .map((e) => e is num ? e.toInt() : int.tryParse(e.toString()))
          .whereType<int>()
          .toSet();
    } catch (e, st) {
      logError('LocalStore.favStops', e, st);
      return {};
    }
  }

  Future<void> setFavStops(Set<int> ids) async {
    final p = await _p;
    await p.setString(_favStopsKey, json.encode(ids.toList()));
  }

  // ---- Trip history ----
  Future<List<TripHistoryItem>> tripHistory() async {
    final p = await _p;
    final raw = p.getString(_tripHistoryKey);
    if (raw == null) return [];
    try {
      return _parseEntryList(
        json.decode(raw),
        TripHistoryItem.fromJson,
        'LocalStore.tripHistory entry',
      );
    } catch (e, st) {
      logError('LocalStore.tripHistory', e, st);
      return [];
    }
  }

  Future<List<TripHistoryItem>> addTripHistory({
    required String type,
    required String label,
    String? subtitle,
    String? routeId,
  }) async {
    final p = await _p;
    final list = await tripHistory();
    final item = TripHistoryItem(
      id: '${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(99999)}',
      type: type,
      label: label,
      subtitle: subtitle,
      routeId: routeId,
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
    list.insert(0, item);
    final trimmed = list.take(20).toList();
    await p.setString(
      _tripHistoryKey,
      json.encode(trimmed.map((e) => e.toJson()).toList()),
    );
    return trimmed;
  }

  Future<List<TripHistoryItem>> removeTripHistory(String id) async {
    final p = await _p;
    final list = (await tripHistory()).where((e) => e.id != id).toList();
    await p.setString(
      _tripHistoryKey,
      json.encode(list.map((e) => e.toJson()).toList()),
    );
    return list;
  }

  Future<void> clearTripHistory() async {
    final p = await _p;
    await p.remove(_tripHistoryKey);
  }

  // ---- Saved trips (favorites) ----
  Future<List<FavoriteTrip>> savedTrips() async {
    final p = await _p;
    final raw = p.getString(_savedTripsKey);
    if (raw == null) return [];
    try {
      final list = _parseEntryList(
        json.decode(raw),
        FavoriteTrip.fromJson,
        'LocalStore.savedTrips entry',
      );
      // Stored order is authoritative: every writer (saveTrip inserts at
      // the head, reorderSavedTrips writes the user's drag order) already
      // persists the intended order, so do NOT re-sort by createdAt here —
      // that would silently undo a manual reorder on the next load.
      return list;
    } catch (e, st) {
      logError('LocalStore.savedTrips', e, st);
      return [];
    }
  }

  Future<void> saveTrip(FavoriteTrip trip) async {
    final p = await _p;
    final list = (await savedTrips())..removeWhere((t) => t.id == trip.id);
    list.insert(0, trip);
    await p.setString(
      _savedTripsKey,
      json.encode(list.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> deleteTrip(String id) async {
    final p = await _p;
    final list = (await savedTrips()).where((t) => t.id != id).toList();
    await p.setString(
      _savedTripsKey,
      json.encode(list.map((e) => e.toJson()).toList()),
    );
  }

  /// Renames one saved trip (Favorites → rename). An empty [name] clears
  /// the custom label, restoring the derived "from → to" title.
  Future<void> renameTrip(String id, String name) async {
    final p = await _p;
    final trimmed = name.trim();
    final list = (await savedTrips())
        .map(
          (t) => t.id == id
              ? FavoriteTrip(
                  id: t.id,
                  steps: t.steps,
                  createdAt: t.createdAt,
                  name: trimmed.isEmpty ? null : trimmed,
                )
              : t,
        )
        .toList();
    await p.setString(
      _savedTripsKey,
      json.encode(list.map((e) => e.toJson()).toList()),
    );
  }

  /// Persists the user's manual ordering of saved trips (Favorites drag
  /// reorder) exactly as given.
  Future<void> reorderSavedTrips(List<FavoriteTrip> trips) async {
    final p = await _p;
    await p.setString(
      _savedTripsKey,
      json.encode(trips.map((e) => e.toJson()).toList()),
    );
  }

  // ---- Active background arrival alert ----
  // Persisted so the background service can keep monitoring even when the
  // app is closed or the screen is off.
  static const _alertKey = 'ybs_bg_alert';
  static const _alertQueueKey = 'ybs_bg_alert_queue';

  Future<void> saveBackgroundAlertQueue(
    List<Map<String, dynamic>> alerts,
  ) async {
    final p = await _p;
    final normalized = alerts
        .where(
          (a) => a['stopName'] != null && a['lat'] != null && a['lng'] != null,
        )
        .map(
          (a) => {
            // Unique per queued alert so its one destination-near
            // announcement can be deduped across isolates.
            'id':
                '${DateTime.now().millisecondsSinceEpoch}_${a['stopName']}_${a['lat']}_${a['lng']}',
            'stopName': a['stopName'],
            'lat': a['lat'],
            'lng': a['lng'],
            'detail': a['detail'] ?? '',
            'alerted': false,
          },
        )
        .toList();
    await p.setString(_alertQueueKey, json.encode(normalized));
    await p.remove(_alertKey);
  }

  Future<Map<String, dynamic>?> getBackgroundAlert() async {
    final p = await _p;
    final queueRaw = p.getString(_alertQueueKey);
    if (queueRaw != null) {
      try {
        final decodedQueue = json.decode(queueRaw);
        final queue = decodedQueue is List
            ? decodedQueue
                  .whereType<Map>()
                  .map((e) => Map<String, dynamic>.from(e))
                  .toList()
            : <Map<String, dynamic>>[];
        if (queue.isNotEmpty) return queue.first;
      } catch (e, st) {
        logError('LocalStore.getBackgroundAlert queue', e, st);
      }
    }
    // Backward compatibility with the previous single-alert format.
    final raw = p.getString(_alertKey);
    if (raw == null) return null;
    try {
      final decoded = json.decode(raw);
      if (decoded is! Map) return null;
      final m = Map<String, dynamic>.from(decoded);
      if (m['stopName'] == null) return null;
      return m;
    } catch (e, st) {
      logError('LocalStore.getBackgroundAlert', e, st);
      return null;
    }
  }

  Future<void> advanceBackgroundAlertQueue() async {
    final p = await _p;
    final raw = p.getString(_alertQueueKey);
    if (raw == null) {
      await clearBackgroundAlert();
      return;
    }
    try {
      final decoded = json.decode(raw);
      if (decoded is! List) {
        await p.remove(_alertQueueKey);
        return;
      }
      final queue = decoded.toList();
      if (queue.isNotEmpty) queue.removeAt(0);
      if (queue.isEmpty) {
        await p.remove(_alertQueueKey);
      } else {
        await p.setString(_alertQueueKey, json.encode(queue));
      }
    } catch (e, st) {
      logError('LocalStore.advanceBackgroundAlertQueue', e, st);
      await p.remove(_alertQueueKey);
    }
  }

  Future<void> clearBackgroundAlert() async {
    final p = await _p;
    await p.remove(_alertKey);
    await p.remove(_alertQueueKey);
  }
}

class TripHistoryItem {
  final String id;
  final String type; // search | stop | route
  final String label;
  final String? subtitle;
  final String? routeId;
  final int timestamp;

  const TripHistoryItem({
    required this.id,
    required this.type,
    required this.label,
    this.subtitle,
    this.routeId,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'label': label,
    'subtitle': subtitle,
    'routeId': routeId,
    'timestamp': timestamp,
  };

  factory TripHistoryItem.fromJson(Map<String, dynamic> j) => TripHistoryItem(
    // Null-safe (previously hard casts that crashed on old/partial data).
    id: j['id']?.toString() ?? '',
    type: j['type']?.toString() ?? '',
    label: j['label']?.toString() ?? '',
    subtitle: j['subtitle']?.toString(),
    routeId: j['routeId']?.toString(),
    timestamp: (j['timestamp'] as num?)?.toInt() ?? 0,
  );
}
