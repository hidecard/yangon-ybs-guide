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
      final prefs = await prefsFuture.timeout(
        const Duration(seconds: 20),
      );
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
    language = value == LocalStore.languageEnglish
        ? LocalStore.languageEnglish
        : LocalStore.languageBurmese;
    await store.setLanguage(language);
    notifyListeners();
  }

  bool isFavRoute(String id) => favRoutes.contains(id);
  bool isFavStop(int id) => favStops.contains(id);

  Future<void> toggleFavRoute(String id) async {
    if (favRoutes.contains(id)) {
      favRoutes.remove(id);
    } else {
      favRoutes.add(id);
    }
    await store.setFavRoutes(favRoutes);
    notifyListeners();
  }

  Future<void> toggleFavStop(int id) async {
    if (favStops.contains(id)) {
      favStops.remove(id);
    } else {
      favStops.add(id);
    }
    await store.setFavStops(favStops);
    notifyListeners();
  }

  Future<void> saveTrip(List<PathStep> steps) async {
    final id = '${DateTime.now().millisecondsSinceEpoch}';
    final trip = FavoriteTrip(
      id: id,
      steps: steps,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    await store.saveTrip(trip);
    savedTrips = await store.savedTrips();
    notifyListeners();
  }

  Future<void> deleteTrip(String id) async {
    await store.deleteTrip(id);
    savedTrips = await store.savedTrips();
    notifyListeners();
  }

  Future<void> renameTrip(String id, String name) async {
    await store.renameTrip(id, name);
    savedTrips = await store.savedTrips();
    notifyListeners();
  }

  /// Persists a drag-reordered favorites list (order is user-owned once
  /// they reorder; LocalStore no longer re-sorts by createdAt).
  Future<void> reorderTrips(List<FavoriteTrip> trips) async {
    savedTrips = trips;
    await store.reorderSavedTrips(trips);
    notifyListeners();
  }

  List<BusRoute> routesForStop(String stopName, {int? limit}) {
    final list = routes.where((r) => r.stops.contains(stopName)).toList();
    if (limit != null && list.length > limit) return list.sublist(0, limit);
    return list;
  }

  void setPendingSearch(String start, String end) {
    pendingSearchStart = start;
    pendingSearchEnd = end;
    notifyListeners();
  }

  (String?, String?) getPendingSearchAndClear() {
    final result = (pendingSearchStart, pendingSearchEnd);
    pendingSearchStart = null;
    pendingSearchEnd = null;
    notifyListeners();
    return result;
  }
}
