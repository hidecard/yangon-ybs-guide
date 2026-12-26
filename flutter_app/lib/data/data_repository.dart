import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart' show AppConfig;
import '../models.dart' show BusRoute, BusStop;
import '../util/app_log.dart' show logError, logInfo;
import 'route_finder.dart' show publicLineNumber, resolveStopByName;
import 'routes_crypto.dart' show xorBytes;
import 'sqlite_routes.dart' show SqliteRoutes;

/// Loads and caches all YBS route/stop data.
///
/// The route data is bundled as an encrypted binary blob (`assets/routes.bin`,
/// gzip + XOR) so the plain JSON is not readable by simply unzipping the APK.
/// On first launch the blob is decoded, parsed and cached in SharedPreferences
/// so the app works fully offline afterwards.
class DataRepository {
  DataRepository._();
  static final DataRepository instance = DataRepository._();

  static const _cacheKey = 'ybs-local-cache-v1';

  List<BusRoute> routes = [];
  List<BusStop> stops = [];
  bool loaded = false;

  /// Data version currently in use (bundled, or a downloaded override).
  int activeDataVersion = AppConfig.bundledDataVersion;
  bool usingOverrideData = false;

  static const _overrideVersionKey = 'ybs-data-override-version';
  static const _overrideFileName = 'routes_override.bin';

  /// File a downloaded data update is stored in (same base64 routes.bin
  /// format as the bundled asset).
  static Future<File> overrideFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_overrideFileName');
  }

  /// Version of the downloaded override, or null when none is stored.
  static Future<int?> storedOverrideVersion() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_overrideVersionKey);
  }

  static Future<void> saveOverride(List<int> bytes, int version) async {
    final file = await overrideFile();
    await file.writeAsBytes(bytes, flush: true);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_overrideVersionKey, version);
  }

  static Future<void> clearOverride() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_overrideVersionKey);
    final file = await overrideFile();
    if (await file.exists()) await file.delete();
  }

  /// Deterministic color from an id (same algorithm as web generateColor).
  static Color _generateColor(String id) {
    int hash = 0;
    for (int i = 0; i < id.length; i++) {
      hash = id.codeUnitAt(i) + ((hash << 5) - hash);
      hash = hash & 0xFFFFFFFF; // keep 32-bit like JS bitwise
    }
    final c = (hash & 0x00FFFFFF);
    return Color(0xFF000000 | c);
  }

  Future<void>? _loadInFlight;

  /// Loads route data. Concurrent calls share one in-flight load
  /// (startup init + a retry tap + a data-update reload could
  /// otherwise race each other over [routes]/[stops]/SQLite); a
  /// forced reload requested mid-load runs once the current load
  /// finishes, so it still sees the newest stored override.
  Future<void> load({bool forceReload = false}) async {
    if (loaded && !forceReload) return;
    final inFlight = _loadInFlight;
    if (inFlight != null) {
      await inFlight;
      if (!forceReload) return;
      return load(forceReload: true);
    }
    final future = _loadInternal(forceReload: forceReload);
    _loadInFlight = future;
    try {
      await future;
    } finally {
      if (identical(_loadInFlight, future)) _loadInFlight = null;
    }
  }

  Future<void> _loadInternal({bool forceReload = false}) async {
    // 0) Downloaded data override (newer than the bundled data). Any
    // failure falls through to cache/bundle — an update can never leave
    // the app without data.
    if (await _loadOverride()) {
      try {
        await SqliteRoutes.instance.open(routes);
      } catch (e, st) {
        logError('DataRepository.load sqlite (override path)', e, st);
      }
      loaded = true;
      return;
    }

    // 1) Previously cached data (works offline, no re-decrypt).
    if (!forceReload) {
      final ok = await _loadCache();
      if (ok) {
        // Materialize/open SQLite on the cache path too (previously it was
        // only opened on the bundle path, so on every normal launch the
        // SQLite JOIN search silently fell back to the in-memory scan).
        // open() is fingerprint-keyed, so this also refreshes stale data.
        try {
          await SqliteRoutes.instance.open(routes);
        } catch (e, st) {
          logError('DataRepository.load sqlite (cache path)', e, st);
        }
        loaded = true;
        return;
      }
    }

    // 2) Decode the encrypted bundled blob.
    try {
      await _loadFromBundle();
      if (routes.isNotEmpty) {
        await _saveCache();
        // Materialize the local SQLite database (first launch only) so
        // direct-route searches run as real JOIN queries offline.
        try {
          await SqliteRoutes.instance.open(routes);
        } catch (e) {
          debugPrint('SQLite build skipped: $e');
        }
        loaded = true;
        return;
      }
    } catch (e) {
      debugPrint('Bundle load failed: $e');
    }

    // 3) Last resort: reuse a previously saved cache even if stale
    // (e.g. the bundle itself failed to decode). Fingerprint checking is
    // skipped here on purpose — stale data beats no data.
    loaded = await _loadCache(strict: false);
  }

  Future<void> _loadFromBundle() async {
    final b64 = await rootBundle.loadString('assets/routes.bin');
    final parsed = parseRoutesBin(b64);
    routes = parsed.routes;
    stops = parsed.stops;
    activeDataVersion = AppConfig.bundledDataVersion;
    usingOverrideData = false;
  }

  /// Loads a downloaded override when one is stored and newer than the
  /// bundled data. Returns false (caller falls back) on any problem.
  Future<bool> _loadOverride() async {
    try {
      final version = await storedOverrideVersion();
      if (version == null || version <= AppConfig.bundledDataVersion) {
        return false;
      }
      final file = await overrideFile();
      if (!await file.exists()) return false;
      final parsed = parseRoutesBin(await file.readAsString());
      if (parsed.routes.isEmpty) return false;
      routes = parsed.routes;
      stops = parsed.stops;
      activeDataVersion = version;
      usingOverrideData = true;
      return true;
    } catch (e, st) {
      logError('DataRepository._loadOverride', e, st);
      return false;
    }
  }

  /// Validates downloaded routes.bin content without applying it.
  /// Returns route count, or null when the content is not valid data.
  static int? validateRoutesBin(String b64) {
    try {
      final parsed = parseRoutesBin(b64);
      return parsed.routes.isEmpty ? null : parsed.routes.length;
    } catch (_) {
      return null;
    }
  }

  /// Base64-decodes, XOR-decrypts, gunzips and parses packed route JSON
  /// (the routes.bin format, bundled or downloaded).
  static ({List<BusRoute> routes, List<BusStop> stops}) parseRoutesBin(
    String b64,
  ) {
    final encrypted = base64.decode(b64.trim());
    final gzipped = xorBytes(Uint8List.fromList(encrypted));
    // `dart:io`'s gzip decoder is unavailable on Flutter web. The archive
    // package works consistently on web, Android, iOS, and desktop.
    final packed = GZipDecoder().decodeBytes(gzipped);
    final rawEntries = json.decode(utf8.decode(packed));
    if (rawEntries is! List) {
      throw const FormatException('Route bundle must contain a list');
    }

    final Set<String> usedIds = {};
    final List<BusRoute> loadedRoutes = [];
    final Map<String, BusStop> stopsMap = {};
    int stopIdCounter = 1;

    for (final rawEntry in rawEntries) {
      if (rawEntry is! Map) continue;
      final entry = Map<String, dynamic>.from(rawEntry);
      final name = entry['name']?.toString() ?? '';
      final rawJson = entry['json'];
      if (rawJson is! String || rawJson.trim().isEmpty) continue;

      final decoded = json.decode(rawJson);
      if (decoded is! Map) continue;
      final data = Map<String, dynamic>.from(decoded);

      final routeIdRaw =
          data['bus_line']?.toString() ??
          name.replaceFirst('ybs_', '').replaceFirst('_data.json', '');
      String routeId = routeIdRaw.trim();
      if (usedIds.contains(routeId)) {
        final suffix = name
            .replaceFirst('ybs_', '')
            .replaceFirst('_data.json', '')
            .replaceFirst(RegExp(r'^\d+_'), '');
        routeId = '${routeId}_$suffix';
      }
      routeId = routeId.trim();
      if (routeId.isEmpty) continue;
      usedIds.add(routeId);

      final List<String> stopNames = [];
      final List<BusStop> detailedStops = [];

      final rawStops = data['stops'];
      if (rawStops is List) {
        for (int idx = 0; idx < rawStops.length; idx++) {
          // Safe type check (previously a hard cast that threw on a single
          // malformed entry and killed the whole bundle load): skip any
          // entry that is not a JSON object and keep parsing the rest.
          final rawStop = rawStops[idx];
          if (rawStop is! Map) continue;
          final stop = Map<String, dynamic>.from(rawStop);
          final nameMm = stop['stop_name_mm']?.toString();
          final nameEn = stop['stop_name_en']?.toString();
          final lat = stop['latitude'];
          final lng = stop['longitude'];

          if (nameMm != null && nameMm.trim().isNotEmpty) {
            stopNames.add(nameMm.trim());
          }

          if (nameMm != null &&
              nameMm.trim().isNotEmpty &&
              nameEn != null &&
              nameEn.trim().isNotEmpty &&
              lat is num &&
              lng is num &&
              lat.isFinite &&
              lng.isFinite &&
              lat >= -90 &&
              lat <= 90 &&
              lng >= -180 &&
              lng <= 180) {
            final roadStr = stop['road']?.toString() ?? '';
            final roadParts = roadStr.isEmpty ? ['', ''] : roadStr.split(',');
            final road = roadParts.isNotEmpty ? roadParts[0].trim() : '';
            final township = roadParts.length > 1
                ? roadParts[1].trim()
                : (roadParts.isNotEmpty ? roadParts[0].trim() : '');

            final ds = BusStop(
              id: idx + 1,
              lat: lat.toDouble(),
              lng: lng.toDouble(),
              nameEn: nameEn.trim(),
              nameMm: nameMm.trim(),
              roadEn: road,
              roadMm: road,
              townshipEn: township,
              townshipMm: township,
            );
            detailedStops.add(ds);

            final key = '${nameMm}_${ds.lat}_${ds.lng}';
            if (!stopsMap.containsKey(key)) {
              stopsMap[key] = BusStop(
                id: stopIdCounter++,
                lat: ds.lat,
                lng: ds.lng,
                nameEn: nameEn,
                nameMm: nameMm,
                roadEn: road,
                roadMm: road,
                townshipEn: township,
                townshipMm: township,
              );
            }
          }
        }
      }

      final routeInfo = data['route_info'] is Map
          ? Map<String, dynamic>.from(data['route_info'] as Map)
          : const <String, dynamic>{};

      if (stopNames.isEmpty) continue;

      loadedRoutes.add(
        BusRoute(
          id: routeId,
          color: _generateColor(routeId),
          operator: (routeInfo['Agency']?.toString().isNotEmpty ?? false)
              ? routeInfo['Agency'].toString()
              : '',
          lineName: routeInfo['Line Name']?.toString(),
          qrPayment: routeInfo['QR Payment']?.toString(),
          stops: stopNames,
          stopsDetailed: detailedStops,
        ),
      );
    }

    if (loadedRoutes.isEmpty) {
      throw const FormatException('Route bundle contains no valid routes');
    }
    return (
      routes: dedupeDuplicateRoutes(loadedRoutes),
      stops: stopsMap.values.toList(),
    );
  }

  /// Load-time dedupe for duplicated route entries in the bundle.
  ///
  /// Investigation (2026-12-07): the bundle contains 147 entries but the
  /// file `ybs_203_data.json` is a byte-level duplicate of
  /// `ybs_89_national_cancer_institute_data.json` — same bus_line
  /// "89 (National Cancer Institute)", identical 32-stop name sequence
  /// AND identical coordinates. The loader's id-collision handling turns
  /// the second copy into a suffixed id, so the app shows line 89's
  /// National Cancer Institute variant twice. (The other two line-89
  /// variants — Min Nanda Rd. and Myin Taw Thar Rd. — have completely
  /// different stop sequences and are NOT duplicates.)
  ///
  /// Regenerating routes.bin is not safe in every environment, so the
  /// duplicate is dropped here instead: when two routes share the same
  /// public line number (see [publicLineNumber]) AND their stop-name
  /// sequences are identical or near-identical (same first/last stop and
  /// >= 95% name overlap), the first one wins and the later copy is
  /// skipped. Routes that merely share a line number with different
  /// sequences (genuine variants) are always kept.
  static List<BusRoute> dedupeDuplicateRoutes(List<BusRoute> input) {
    final kept = <BusRoute>[];
    for (final route in input) {
      BusRoute? duplicateOf;
      for (final existing in kept) {
        if (_isDuplicateRoute(existing, route)) {
          duplicateOf = existing;
          break;
        }
      }
      if (duplicateOf != null) {
        logInfo(
          'DataRepository.dedupe',
          'Skipping duplicate route ${route.id} '
              '(same line + stop sequence as ${duplicateOf.id})',
        );
        continue;
      }
      kept.add(route);
    }
    return kept;
  }

  static bool _isDuplicateRoute(BusRoute a, BusRoute b) {
    final lineA = publicLineNumber(a.id);
    final lineB = publicLineNumber(b.id);
    if (lineA == null || lineA != lineB) return false;
    final seqA = a.stops.map((s) => s.trim()).toList();
    final seqB = b.stops.map((s) => s.trim()).toList();
    if (seqA.isEmpty || seqB.isEmpty) return false;
    if (seqA.length == seqB.length) {
      var same = 0;
      for (int i = 0; i < seqA.length; i++) {
        if (seqA[i] == seqB[i]) same++;
      }
      if (same / seqA.length >= 0.95) return true;
    }
    // Near-identical fallback for slightly different lengths: same
    // endpoints and >= 95% stop-name set overlap.
    if (seqA.first != seqB.first || seqA.last != seqB.last) return false;
    final setA = seqA.toSet();
    final setB = seqB.toSet();
    final inter = setA.intersection(setB).length;
    final union = setA.union(setB).length;
    return union > 0 && inter / union >= 0.95;
  }

  /// Fingerprint of the bundled `assets/routes.bin` asset itself: byte
  /// length + FNV-1a hash of the raw bytes, computed once per process.
  ///
  /// This — not a hash of the cached routes — is what detects a bundle
  /// change. A fingerprint derived from the stored routes always matches
  /// the (possibly stale) data it was stored with, so it can never notice
  /// that an app update shipped a new routes.bin. The asset bytes are the
  /// ground truth: any bundle change changes the length or the hash.
  static String? _cachedAssetFingerprint;

  Future<String?> _bundleAssetFingerprint() async {
    if (usingOverrideData) return 'override:$activeDataVersion';
    final cached = _cachedAssetFingerprint;
    if (cached != null) return cached;
    try {
      final data = await rootBundle.load('assets/routes.bin');
      final bytes = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );
      var hash = 0x811C9DC5; // FNV-1a 32-bit offset basis
      for (final b in bytes) {
        hash = ((hash ^ b) * 0x01000193) & 0xFFFFFFFF; // FNV prime
      }
      return _cachedAssetFingerprint = 'bin:${bytes.length}:$hash';
    } catch (e, st) {
      logError('DataRepository._bundleAssetFingerprint', e, st);
      return null;
    }
  }

  Future<bool> _loadCache({bool strict = true}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return false;
      final decoded = json.decode(raw);
      if (decoded is! Map) return false;
      final cache = Map<String, dynamic>.from(decoded);
      // Per-entry safe parsing (mirrors the bundle path): a non-Map or
      // malformed entry is skipped instead of discarding the whole cache.
      final rawRoutes = cache['routes'];
      routes = rawRoutes is List
          ? dedupeDuplicateRoutes(
              rawRoutes
                  .whereType<Map>()
                  .map((e) => BusRoute.fromJson(Map<String, dynamic>.from(e)))
                  .where((r) => r.id.isNotEmpty)
                  .toList(),
            )
          : <BusRoute>[];
      final rawStops = cache['stops'];
      stops = rawStops is List
          ? rawStops
                .whereType<Map>()
                .map((e) => BusStop.fromJson(Map<String, dynamic>.from(e)))
                .toList()
          : <BusStop>[];
      if (routes.isEmpty) return false;
      // Strict mode (normal launch): reject the cache when it was written
      // for a different routes.bin bundle — i.e. an app update shipped new
      // route data — so the caller falls through to _loadFromBundle().
      // A missing bundle fingerprint means a cache written before this
      // check existed; treat it as stale exactly once (it is re-saved on
      // the bundle path with a fingerprint). If the asset fingerprint
      // cannot be computed (asset unreadable — the bundle path will fail
      // too), accept the cache rather than leaving the app with no data.
      if (strict) {
        final stored = cache['bundleFingerprint'];
        final current = await _bundleAssetFingerprint();
        if (stored is! String || (current != null && stored != current)) {
          routes = <BusRoute>[];
          stops = <BusStop>[];
          return false;
        }
      }
      return routes.isNotEmpty;
    } catch (e, st) {
      logError('DataRepository._loadCache', e, st);
      return false;
    }
  }

  Future<void> _saveCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final data = json.encode({
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        // Bundle fingerprint: _loadCache (strict mode) rejects the cache
        // when the bundled routes.bin asset no longer matches this value,
        // so an app update with a new routes.bin is actually picked up.
        'bundleFingerprint': await _bundleAssetFingerprint(),
        'routes': routes.map((r) => r.toJson()).toList(),
        'stops': stops.map((s) => s.toJson()).toList(),
      });
      await prefs.setString(_cacheKey, data);
    } catch (e, st) {
      logError('DataRepository._saveCache', e, st);
    }
  }

  Future<String?> cacheInfo() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return null;
    final bytes = utf8.encode(raw).length;
    final size = bytes > 1024 * 1024
        ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
        : '${(bytes / 1024).toStringAsFixed(0)} KB';
    return size;
  }

  Future<void> clearCache() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cacheKey);
    loaded = false;
    routes = [];
    stops = [];
  }

  BusRoute? routeById(String id) {
    for (final r in routes) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// Direct-route search: returns every loaded route that passes through
  /// [startName] before [endName] in stop order (correct forward direction
  /// only). Matching is by Burmese stop name, with an English fallback.
  ///
  /// [startStop]/[endStop] are optional precise stops (with coordinates). When
  /// supplied they disambiguate same-named stops — the route is only a match
  /// if it physically contains the chosen stop on the forward (start → end)
  /// leg, so the backward/different-area duplicate of a name is never returned.
  ///
  /// When the local SQLite database is available the search runs as a JOIN
  /// query keyed by stop group (name + township), matching the production
  /// schema. Falls back to the in-memory scan if SQLite is unavailable.
  Future<List<BusRoute>> findDirectRoutes(
    String startName,
    String endName, {
    BusStop? startStop,
    BusStop? endStop,
  }) async {
    final start = startName.trim();
    final end = endName.trim();
    // Same origin/destination is not a ride (a loop route listing the
    // stop twice would otherwise "serve" it). Matches performBFS.
    if (start.isEmpty || end.isEmpty || start == end) return const [];

    // Prefer the SQLite JOIN query (keyed by stop group = name + township).
    // The directional query resolves same-name / same-road opposite-platform
    // stops purely by stop_order, so we never need a locked stop_id.
    final byId = {for (final r in routes) r.id: r};

    if (startStop != null && endStop != null) {
      // Precise path: the exact chosen stops disambiguate by township.
      final ids = await SqliteRoutes.instance.directRouteIds(
        startName: startStop.nameMm,
        startTownship: startStop.townshipMm,
        endName: endStop.nameMm,
        endTownship: endStop.townshipMm,
      );
      final found = ids.where(byId.containsKey).map((id) => byId[id]!).toList();
      if (found.isNotEmpty) return found;
    } else {
      // Name-only path (Re-plan / Assistant): run the directional query by
      // name across every township variant of each name. stop_order still
      // guarantees the correct forward direction, so opposite-platform
      // duplicates on the same road are handled at the DB layer.
      final ids = await SqliteRoutes.instance.directRouteIdsByName(
        startName: start,
        endName: end,
      );
      final found = ids.where(byId.containsKey).map((id) => byId[id]!).toList();
      if (found.isNotEmpty) return found;
    }

    // In-memory fallback (also handles the SQLite-unavailable case).
    return _findDirectRoutesInMemory(start, end, startStop, endStop);
  }

  List<BusRoute> _findDirectRoutesInMemory(
    String start,
    String end,
    BusStop? startStop,
    BusStop? endStop,
  ) {
    final effectiveStart =
        startStop ??
        resolveStopByName(
          start,
          stops,
          hint: endStop == null ? null : (lat: endStop.lat, lng: endStop.lng),
        );
    final effectiveEnd =
        endStop ??
        resolveStopByName(
          end,
          stops,
          hint: startStop == null
              ? null
              : (lat: startStop.lat, lng: startStop.lng),
        );
    // Collect matches with their shortest forward span so out-and-back (loop)
    // routes resolve to the correct segment and we can rank shortest-first,
    // mirroring the SQLite MIN(gap) query and the detail page's _findLeg.
    final scored = <({BusRoute route, int gap})>[];
    for (final r in routes) {
      final startIdxs = <int>[];
      final endIdxs = <int>[];
      if (r.stopsDetailed.isNotEmpty) {
        for (int i = 0; i < r.stopsDetailed.length; i++) {
          final s = r.stopsDetailed[i];
          if (_stopMatches(s, start, effectiveStart)) startIdxs.add(i);
          if (_stopMatches(s, end, effectiveEnd)) endIdxs.add(i);
        }
      } else {
        // Route without detailed stops (partial/old cache entry): fall
        // back to the plain stop-name sequence instead of silently
        // never matching. Coordinate disambiguation is unavailable,
        // so name order alone decides direction.
        for (int i = 0; i < r.stops.length; i++) {
          if (r.stops[i] == start) startIdxs.add(i);
          if (r.stops[i] == end) endIdxs.add(i);
        }
      }
      if (startIdxs.isEmpty || endIdxs.isEmpty) continue;
      // Shortest forward span in one pass: for each end occurrence the
      // best start is the latest start before it.
      int bestGap = 1 << 30;
      var si = 0;
      int? lastStart;
      for (final t in endIdxs) {
        while (si < startIdxs.length && startIdxs[si] < t) {
          lastStart = startIdxs[si];
          si++;
        }
        if (lastStart != null && (t - lastStart) < bestGap) {
          bestGap = t - lastStart;
        }
      }
      if (bestGap != 1 << 30) scored.add((route: r, gap: bestGap));
    }
    scored.sort((a, b) {
      final c = a.gap.compareTo(b.gap);
      // Deterministic tie-break (unstable sort): equal-gap lines keep
      // a stable order between searches.
      return c != 0 ? c : a.route.id.compareTo(b.route.id);
    });
    return scored.map((e) => e.route).toList();
  }

  /// Match a detailed stop against [name], preferring the [hint] stop's exact
  /// coordinates when several detailed stops share [name].
  bool _stopMatches(BusStop s, String name, BusStop? hint) {
    if (s.nameMm != name && s.nameEn != name) return false;
    if (hint == null) return true;
    // Require the coordinate to match the chosen physical stop so that a
    // duplicate name on the reverse leg / in another area is not matched.
    return (s.lat - hint.lat).abs() < 1e-6 && (s.lng - hint.lng).abs() < 1e-6;
  }
}
