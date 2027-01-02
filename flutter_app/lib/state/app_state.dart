import 'package:flutter/material.dart';
import '../data/data_repository.dart';
import '../l10n/app_strings.dart';
import '../models.dart';
import '../services/local_store.dart';

/// Global app state: data, favorites, saved trips, user id.
class AppState extends ChangeNotifier {
  final repo = DataRepository.instance;
  final store = LocalStore.instance;

  bool loading = true;
  String? initError;
  Set<String> favRoutes = {};
  Set<int> favStops = {};
  List<FavoriteTrip> savedTrips = [];
  String? pendingSearchStart;
  String? pendingSearchEnd;

  /// UI language ('my' | 'en'), persisted in LocalStore. Burmese default.
  String language = LocalStore.languageBurmese;
  bool get isEnglish => language == LocalStore.languageEnglish;

  /// String table for the main surfaces, in the selected language.
  AppStrings get strings => AppStrings.of(isEnglish);

  List<BusRoute> get routes => repo.routes;
  List<BusStop> get stops => repo.stops;

  Future<void>? _initInFlight;

  /// Startup init, de-duplicated: the retry button (or a second
  /// caller) while an init is still running shares that init instead
  /// of racing it. A hung prefs/SQLite/bundle load times out into
  /// the error screen instead of leaving the splash up forever.
  Future<void> init() {
    final inFlight = _initInFlight;
    if (inFlight != null) return inFlight;
    final future = _init().whenComplete(() => _initInFlight = null);
    _initInFlight = future;
    return future;
  }

  Future<void> _init() async {
    loading = true;
    initError = null;
    notifyListeners();

    try {
      // Load preferences and route data in parallel (startup speed).
      final prefsFuture = Future.wait<Object>([
        store.language(),
        store.favRoutes(),
        store.favStops(),
        store.savedTrips(),
      ]);
      final repoFuture = repo.load();
      final prefs = await prefsFuture.timeout(const Duration(seconds: 20));
      language = prefs[0] as String;
      favRoutes = prefs[1] as Set<String>;
      favStops = prefs[2] as Set<int>;
      savedTrips = prefs[3] as List<FavoriteTrip>;
      await repoFuture.timeout(const Duration(seconds: 20));
      if (!repo.loaded) {
        throw StateError('Route data could not be loaded');
      }
    } catch (error) {
      initError = 'Unable to load route data. Please try again.';
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<void> reloadData() async {
    try {
      initError = null;
      await repo.load(forceReload: true);
      if (!repo.loaded) {
        throw StateError('Route data could not be loaded');
      }
    } catch (_) {
      initError = 'Unable to refresh route data. Please try again.';
    }
    notifyListeners();
  }

  /// Incremented whenever trip-mode state changes in this isolate (trip
  /// started/ended from a page) so app-wide listeners like the trip bar
  /// can refresh without polling.
  int tripChangeCounter = 0;

  void bumpTripCounter() {
    tripChangeCounter++;
    notifyListeners();
  }

  /// Persists and applies a new UI language. Pages that watch AppState
  /// rebuild immediately; pages that only read it pick the change up the
  /// next time they are built (at the latest, on the next app start).
  Future<void> setLanguage(String value) async {
    final next = value == LocalStore.languageEnglish
        ? LocalStore.languageEnglish
        : LocalStore.languageBurmese;
    if (next == language) return;
    language = next;
    // Notify before the disk write: the UI switch must feel instant,
    // not wait on SharedPreferences.
    notifyListeners();
    await store.setLanguage(language);
  }

  bool isFavRoute(String id) => favRoutes.contains(id);
  bool isFavStop(int id) => favStops.contains(id);

  Future<void> toggleFavRoute(String id) async {
    if (favRoutes.contains(id)) {
      favRoutes.remove(id);
    } else {
      favRoutes.add(id);
    }
    // Optimistic notify (star fills instantly), persist after.
    notifyListeners();
    await store.setFavRoutes(favRoutes);
  }

  Future<void> toggleFavStop(int id) async {
    if (favStops.contains(id)) {
      favStops.remove(id);
    } else {
      favStops.add(id);
    }
    notifyListeners();
    await store.setFavStops(favStops);
  }

  Future<void> saveTrip(List<PathStep> steps) async {
    final id = '${DateTime.now().millisecondsSinceEpoch}';
    final trip = FavoriteTrip(
      id: id,
      steps: steps,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await store.saveTrip(trip);
    // Mirror LocalStore.saveTrip in memory (newest first, same-id
    // replaced) instead of re-reading + re-parsing the whole stored
    // list after every mutation.
    savedTrips = [trip, ...savedTrips.where((t) => t.id != trip.id)];
    notifyListeners();
  }

  Future<void> deleteTrip(String id) async {
    await store.deleteTrip(id);
    savedTrips = savedTrips.where((t) => t.id != id).toList();
    notifyListeners();
  }

  Future<void> renameTrip(String id, String name) async {
    await store.renameTrip(id, name);
    final trimmed = name.trim();
    savedTrips = [
      for (final t in savedTrips)
        t.id == id
            ? FavoriteTrip(
                id: t.id,
                steps: t.steps,
                createdAt: t.createdAt,
                name: trimmed.isEmpty ? null : trimmed,
              )
            : t,
    ];
    notifyListeners();
  }

  /// Persists a drag-reordered favorites list (order is user-owned once
  /// they reorder; LocalStore no longer re-sorts by createdAt).
  Future<void> reorderTrips(List<FavoriteTrip> trips) async {
    savedTrips = trips;
    await store.reorderSavedTrips(trips);
    notifyListeners();
  }

  // stop name -> serving routes, identity-cached on the routes list.
  // Home's nearest-stop rows call routesForStop per row per build; the
  // old version scanned every route's full stop list each time.
  List<BusRoute>? _routesByStopSource;
  Map<String, List<BusRoute>>? _routesByStopCache;

  List<BusRoute> routesForStop(String stopName, {int? limit}) {
    if (!identical(_routesByStopSource, routes) || _routesByStopCache == null) {
      _routesByStopSource = routes;
      final index = <String, List<BusRoute>>{};
      for (final r in routes) {
        for (final name in r.stops.toSet()) {
          final list = index.putIfAbsent(name, () => []);
          // One chip per line: forward/backward entries share the base
          // id ("117" / "117_suffix"), so the same line never repeats.
          final base = r.id.split('_').first;
          if (list.any((e) => e.id.split('_').first == base)) continue;
          list.add(r);
        }
      }
      for (final list in index.values) {
        list.sort((a, b) {
          final na = int.tryParse(a.id.split(' ').first);
          final nb = int.tryParse(b.id.split(' ').first);
          if (na != null && nb != null && na != nb) return na.compareTo(nb);
          return a.id.compareTo(b.id);
        });
      }
      _routesByStopCache = index;
    }
    final list = _routesByStopCache![stopName] ?? const <BusRoute>[];
    if (limit != null && list.length > limit) return list.sublist(0, limit);
    return List.of(list);
  }

  void setPendingSearch(String start, String end) {
    if (pendingSearchStart == start && pendingSearchEnd == end) return;
    pendingSearchStart = start;
    pendingSearchEnd = end;
    notifyListeners();
  }

  (String?, String?) getPendingSearchAndClear() {
    final result = (pendingSearchStart, pendingSearchEnd);
    if (pendingSearchStart == null && pendingSearchEnd == null) {
      // Nothing pending: do not notify — every watcher (all tabs)
      // would rebuild for a no-op check on tab entry.
      return result;
    }
    pendingSearchStart = null;
    pendingSearchEnd = null;
    notifyListeners();
    return result;
  }
}
