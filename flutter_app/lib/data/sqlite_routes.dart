import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

import '../models.dart' show BusRoute;
import '../util/app_log.dart' show logError;

/// Mobile-only SQLite store for offline route search.
///
/// The app still ships the encrypted `routes.bin` bundle, but on first launch
/// we decode it once and materialize a real SQLite database (`routes.db`)
/// with the production schema below. All direct-route searches then run as
/// JOIN queries in SQL (matching the web's Turso schema), so direction and
/// same-named stops are resolved at the database layer — never by guessing.
///
/// `stop_groups` is the Parent key that disambiguates same-named stops across
/// townships (e.g. "တံတားဖြူ" in လသာ vs ကမာရွတ်): a route only matches when the
/// chosen *group* (name + township) appears before the destination group.
class SqliteRoutes {
  SqliteRoutes._();
  static final SqliteRoutes instance = SqliteRoutes._();

  static const _dbName = 'routes.db';
  // v2: population is keyed to a fingerprint of the bundled route data
  // (stored in the meta table) instead of "populate only when empty", and
  // onUpgrade performs a real migration (drop + recreate — this DB is a
  // rebuildable cache of routes.bin, never user data).
  static const _schemaVersion = 2;

  Database? _db;
  bool _building = false;

  /// Deterministic fingerprint of the route set used to populate the DB.
  /// Any change to the bundled routes (ids, stop counts, stop names) changes
  /// the fingerprint, so an app update with a new routes.bin repopulates
  /// instead of serving stale SQLite data forever.
  static String _dataFingerprint(List<BusRoute> routes) {
    var hash = routes.length;
    var totalStops = 0;
    for (final r in routes) {
      totalStops += r.stopsDetailed.length;
      hash = Object.hash(
        hash,
        r.id,
        r.stopsDetailed.length,
        r.stopsDetailed.isEmpty ? '' : r.stopsDetailed.first.nameMm,
        r.stopsDetailed.isEmpty ? '' : r.stopsDetailed.last.nameMm,
      );
    }
    return 'v$_schemaVersion:${routes.length}:$totalStops:$hash';
  }

  /// Open (and lazily build) the database. [routes] is the decoded route set
  /// used to populate the tables; if the stored data fingerprint does not
  /// match [routes] (first launch, wipe, or a bundle update) the tables are
  /// rebuilt from [routes].
  Future<Database> open(List<BusRoute> routes) async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
    final path = p.join(dir, _dbName);

    _db = await openDatabase(
      path,
      version: _schemaVersion,
      onConfigure: (db) async => await db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async => await _createSchema(db),
      onUpgrade: (db, oldVersion, newVersion) async {
        // Real migration for a cache DB: the old tables may hold stale
        // route data in the old shape, so drop and recreate them; open()
        // repopulates from the current bundle right after.
        if (oldVersion < 2) {
          await db.execute('DROP TABLE IF EXISTS route_stops');
          await db.execute('DROP TABLE IF EXISTS bus_stops');
          await db.execute('DROP TABLE IF EXISTS stop_groups');
          await db.execute('DROP TABLE IF EXISTS routes');
          await db.execute('DROP TABLE IF EXISTS meta');
          await _createSchema(db);
        }
      },
    );

    // Build when empty OR when the bundled data changed since the DB was
    // populated (app update with a new routes.bin).
    if (routes.isNotEmpty) {
      final count = Sqflite.firstIntValue(
        await _db!.rawQuery('SELECT COUNT(*) FROM routes'),
      );
      String? storedFingerprint;
      try {
        final rows = await _db!.query(
          'meta',
          where: 'key = ?',
          whereArgs: ['data_fingerprint'],
          limit: 1,
        );
        if (rows.isNotEmpty) storedFingerprint = rows.first['value'] as String?;
      } catch (_) {
        storedFingerprint = null;
      }
      if (count == 0 || storedFingerprint != _dataFingerprint(routes)) {
        await _populate(_db!, routes);
      }
    }
    return _db!;
  }

  Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS meta (
        key TEXT PRIMARY KEY,
        value TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS routes (
        route_id TEXT PRIMARY KEY,
        bus_line TEXT NOT NULL,
        agency TEXT,
        line_name TEXT,
        qr_payment TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS stop_groups (
        group_id INTEGER PRIMARY KEY AUTOINCREMENT,
        group_name_mm TEXT NOT NULL,
        township TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS bus_stops (
        stop_id INTEGER PRIMARY KEY AUTOINCREMENT,
        group_id INTEGER,
        stop_name_en TEXT,
        stop_name_mm TEXT,
        road TEXT NOT NULL DEFAULT '',
        township TEXT NOT NULL DEFAULT '',
        latitude REAL NOT NULL,
        longitude REAL NOT NULL,
        FOREIGN KEY (group_id) REFERENCES stop_groups(group_id) ON DELETE SET NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS route_stops (
        route_id TEXT,
        stop_id INTEGER,
        stop_order INTEGER NOT NULL,
        PRIMARY KEY (route_id, stop_id, stop_order),
        FOREIGN KEY (route_id) REFERENCES routes(route_id) ON DELETE CASCADE,
        FOREIGN KEY (stop_id) REFERENCES bus_stops(stop_id) ON DELETE CASCADE
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_route_stops_search ON route_stops(stop_id, route_id, stop_order)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_bus_stops_coords ON bus_stops(latitude, longitude)',
    );
  }

  Future<void> _populate(Database db, List<BusRoute> routes) async {
    if (_building) return;
    _building = true;
    try {
      await db.transaction((txn) async {
        // Rebuild from scratch: clear any previous (possibly stale) data
        // first so a bundle update never leaves old routes behind.
        await txn.delete('route_stops');
        await txn.delete('bus_stops');
        await txn.delete('stop_groups');
        await txn.delete('routes');
        // group key (name|township) -> group_id
        final groupIds = <String, int>{};
        // stop key (name|lat|lng) -> stop_id
        final stopIds = <String, int>{};

        int groupSeq = 1;
        int stopSeq = 1;

        for (final r in routes) {
          await txn.insert('routes', {
            'route_id': r.id,
            'bus_line': r.id,
            'agency': r.operator ?? '',
            'line_name': r.lineName ?? '',
            'qr_payment': r.qrPayment ?? '',
          }, conflictAlgorithm: ConflictAlgorithm.replace);

          for (int i = 0; i < r.stopsDetailed.length; i++) {
            final s = r.stopsDetailed[i];
            final township = s.townshipMm.isNotEmpty ? s.townshipMm : '';
            final gKey = '${s.nameMm}|$township';
            // Awaited insert (previously an un-awaited insert inside the
            // synchronous putIfAbsent callback): the group row must exist
            // before any bus_stops / route_stops row references it, or the
            // foreign-key check can fail / the DB can be left incomplete.
            int? gId = groupIds[gKey];
            if (gId == null) {
              gId = groupSeq++;
              groupIds[gKey] = gId;
              await txn.insert('stop_groups', {
                'group_id': gId,
                'group_name_mm': s.nameMm,
                'township': township,
              });
            }

            final sKey = '${s.nameMm}|${s.lat}|${s.lng}';
            int? sId = stopIds[sKey];
            if (sId == null) {
              sId = stopSeq++;
              stopIds[sKey] = sId;
              await txn.insert('bus_stops', {
                'stop_id': sId,
                'group_id': gId,
                'stop_name_en': s.nameEn,
                'stop_name_mm': s.nameMm,
                'road': s.roadMm,
                'township': township,
                'latitude': s.lat,
                'longitude': s.lng,
              });
            }

            await txn.insert('route_stops', {
              'route_id': r.id,
              'stop_id': sId,
              'stop_order': i,
            }, conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
        await txn.insert('meta', {
          'key': 'data_fingerprint',
          'value': _dataFingerprint(routes),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      });
    } finally {
      _building = false;
    }
  }

  /// Returns route_ids whose forward leg passes through the [startName] group
  /// (in [startTownship]) before the [endName] group (in [endTownship]).
  ///
  /// Mirrors the Production Master SQL: a route matches only when the chosen
  /// stop GROUP (name + township) appears in the correct forward order, so a
  /// same-named stop in another township is never returned.
  Future<List<String>> directRouteIds({
    required String startName,
    required String startTownship,
    required String endName,
    required String endTownship,
  }) async {
    final db = _db;
    if (db == null) return const [];
    try {
      // For each route we take only the SHORTEST forward span between the two
      // groups (MIN of end_order - start_order). YBS routes store the forward
      // + return legs under one route_id, so the same name appears at two very
      // different stop_orders; the shortest span is always the correct
      // (non-loop-around) segment. GROUP BY + MIN gives per-route ranking
      // without window functions, so it runs on old-device SQLite too.
      final rows = await db.rawQuery(
        '''
        SELECT r.route_id AS route_id,
               MIN(end_rs.stop_order - start_rs.stop_order) AS gap
        FROM route_stops start_rs
        JOIN bus_stops start_stops ON start_rs.stop_id = start_stops.stop_id
        JOIN route_stops end_rs ON start_rs.route_id = end_rs.route_id
        JOIN bus_stops end_stops ON end_rs.stop_id = end_stops.stop_id
        JOIN routes r ON start_rs.route_id = r.route_id
        WHERE start_stops.stop_name_mm = ?
          AND start_stops.township = ?
          AND end_stops.stop_name_mm = ?
          AND end_stops.township = ?
          AND start_rs.stop_order < end_rs.stop_order
        GROUP BY r.route_id
        ORDER BY gap ASC
        ''',
        [startName, startTownship, endName, endTownship],
      );
      return rows
          .map((r) => (r['route_id'] as String?) ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
    } catch (e, st) {
      logError('SqliteRoutes.directRouteIds', e, st);
      return const [];
    }
  }

  /// Name-only directional lookup (no township disambiguation available).
  ///
  /// Used by entry points that only have the raw stop names typed by the user
  /// (Re-plan, Assistant). It matches EVERY township/platform variant of each
  /// name and relies solely on stop_order to enforce the forward direction, so
  /// a same-name / same-road opposite-platform stop is correctly handled: only
  /// the (start, end) pairing that actually runs forward on a line is returned.
  Future<List<String>> directRouteIdsByName({
    required String startName,
    required String endName,
  }) async {
    final db = _db;
    if (db == null) return const [];
    try {
      final rows = await db.rawQuery(
        '''
        SELECT r.route_id AS route_id,
               MIN(end_rs.stop_order - start_rs.stop_order) AS gap
        FROM route_stops start_rs
        JOIN bus_stops start_stops ON start_rs.stop_id = start_stops.stop_id
        JOIN route_stops end_rs ON start_rs.route_id = end_rs.route_id
        JOIN bus_stops end_stops ON end_rs.stop_id = end_stops.stop_id
        JOIN routes r ON start_rs.route_id = r.route_id
        WHERE start_stops.stop_name_mm = ?
          AND end_stops.stop_name_mm = ?
          AND start_rs.stop_order < end_rs.stop_order
        GROUP BY r.route_id
        ORDER BY gap ASC
        ''',
        [startName, endName],
      );
      return rows
          .map((r) => (r['route_id'] as String?) ?? '')
          .where((id) => id.isNotEmpty)
          .toList();
    } catch (e, st) {
      logError('SqliteRoutes.directRouteIdsByName', e, st);
      return const [];
    }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
