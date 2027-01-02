import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config.dart';
import '../data/combined_routes.dart';
import '../data/route_compare.dart';
import '../data/route_finder.dart';
import '../models.dart';
import '../services/local_store.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../util/nav.dart';
import '../widgets/route_badge.dart';
import '../widgets/mascot.dart';
import 'map_picker_page.dart';

class FindRoutePage extends StatefulWidget {
  final String? initialStart;
  final String? initialEnd;

  /// When pushed as a standalone route (e.g. from recent searches) this page
  /// needs to provide its own Scaffold + AppBar. As a bottom-nav tab it is
  /// already wrapped by RootShell's Scaffold, so set this to false there.
  final bool withScaffold;
  const FindRoutePage({
    super.key,
    this.initialStart,
    this.initialEnd,
    this.withScaffold = false,
  });
  @override
  State<FindRoutePage> createState() => _FindRoutePageState();
}

class _FindRoutePageState extends State<FindRoutePage> {
  String _start = '';
  String _end = '';
  StopOption? _startOpt;
  StopOption? _endOpt;
  BusStop? _startStop;
  BusStop? _endStop;
  List<SearchResult> _results = [];
  Timer? _typingDebounce;
  bool _searching = false;
  bool _hasSearched = false;
  bool _locating = false;
  ({double lat, double lng})? _myPos;
  bool _includeReturn = true;

  /// Include the Yangon city train routes in the search (default on).
  /// When off, the page behaves exactly as before (bus-only).
  bool _includeTrain = true;

  /// Cached combined (bus + train) lists; the train bundle is loaded
  /// once and the merged lists are rebuilt only when the bus lists
  /// change identity.
  final CombinedRoutesCache _combinedCache = CombinedRoutesCache();

  /// Synchronous view of the lists this page searches over: the cached
  /// combined lists when train search is on and already loaded, else the
  /// bus-only lists (used by build methods that cannot await).
  ({List<BusRoute> routes, List<BusStop> stops}) _effectiveLists(
    AppState state,
  ) => _includeTrain
      ? _combinedCache.current(state.routes, state.stops)
      : (routes: state.routes, stops: state.stops);

  /// Load the combined lists in the background so station names are in
  /// the autocomplete before the user starts typing.
  Future<void> _ensureCombined() async {
    if (!_includeTrain || !mounted) return;
    final state = context.read<AppState>();
    await _combinedCache.load(state.routes, state.stops);
    if (mounted) setState(() {});
  }

  // Cached autocomplete index: buildDisambiguatedStops() iterates all stops
  // and sorts, and the stop-by-name map is a second full pass, so rebuilding
  // both on every build() (every keystroke) janks the search page. Recompute
  // only when the stops list object changes (DataRepository replaces the
  // list wholesale on every load, so identity is a reliable invalidation
  // signal); results are identical to rebuilding each time.
  List<BusStop>? _optionsSource;
  List<BusRoute>? _optionsRoutesSource;
  List<StopOption>? _cachedOptions;
  Map<String, BusStop>? _cachedStopByName;

  ({List<StopOption> options, Map<String, BusStop> stopByName}) _stopIndex(
    List<BusStop> stops, [
    List<BusRoute> routes = const [],
  ]) {
    if (!identical(_optionsSource, stops) ||
        !identical(_optionsRoutesSource, routes) ||
        _cachedOptions == null ||
        _cachedStopByName == null) {
      _optionsSource = stops;
      _optionsRoutesSource = routes;
      // Routes feed the picker rows' line badges (v3.7.3).
      _cachedOptions = buildDisambiguatedStops(stops, routes: routes);
      final byName = <String, BusStop>{};
      for (final s in stops) {
        byName.putIfAbsent(s.nameMm, () => s);
      }
      _cachedStopByName = byName;
    }
    return (options: _cachedOptions!, stopByName: _cachedStopByName!);
  }

  @override
  void initState() {
    super.initState();
    _start = widget.initialStart ?? '';
    _end = widget.initialEnd ?? '';

    // If this page was opened with prefilled start/end from history,
    // immediately run search so the user doesn't see an empty page.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureCombined();
      _checkPendingSearch();
      if (_start.trim().isNotEmpty && _end.trim().isNotEmpty) {
        _search();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Intentionally do NOT call _checkPendingSearch() here.
    // Consuming pending search triggers AppState.notifyListeners(),
    // which can cause setState/markNeedsBuild during build assertions.
  }

  void _checkPendingSearch() {
    // IMPORTANT: Avoid calling setState synchronously in reaction to
    // AppState.notifyListeners() (which can happen inside
    // getPendingSearchAndClear()).
    final (pendingStart, pendingEnd) = context
        .read<AppState>()
        .getPendingSearchAndClear();

    if (pendingStart == null || pendingEnd == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _start = pendingStart;
        _end = pendingEnd;
      });

      if (_start.trim().isNotEmpty && _end.trim().isNotEmpty) {
        _search();
      }
    });
  }

  void setSearchValues(String start, String end) {
    setState(() {
      _start = start;
      _end = end;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_start.trim().isNotEmpty && _end.trim().isNotEmpty) {
        _search();
      }
    });
  }

  Future<void> _search() async {
    if (_start.trim().isEmpty || _end.trim().isEmpty) return;
    final state = context.read<AppState>();
    // Typed-but-not-tapped text ("လှည်းတန်း" partial, English, typo)
    // used to search the raw string and find no route -- the picker
    // result must be tapped or nothing worked. Resolve each end to
    // the best-ranked stop option first; the field then shows the
    // chosen stop's full display name so the correction is visible.
    final index = _stopIndex(_effectiveLists(state).stops, state.routes);
    StopOption? bestFor(String text, StopOption? current) {
      if (current != null) return current;
      if (text.trim().length < 2) return null;
      final hits = searchStopOptions(text, index.options);
      return hits.isEmpty ? null : hits.first;
    }

    final startBest = bestFor(_start, _startOpt);
    final endBest = bestFor(_end, _endOpt);
    if (startBest != null && _startOpt == null) {
      _startOpt = startBest;
      _start = startBest.raw;
    }
    if (endBest != null && _endOpt == null) {
      _endOpt = endBest;
      _end = endBest.raw;
    }
    if (_start.trim() == _end.trim() &&
        (_startOpt?.id == null || _startOpt?.id == _endOpt?.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'စမှတ်နှင့် ဆုံးမှတ် တူနေပါသည်။ မတူသော မှတ်တိုင် ရွေးပါ။',
          ),
        ),
      );
      return;
    }
    setState(() {
      _searching = true;
      _hasSearched = true;
    });

    // Lists to search over: bus + Yangon train routes when the train
    // toggle is on (the train load is attempted once and cached; on any
    // failure this is just the bus-only lists, so search never breaks).
    final effective = _includeTrain
        ? await _combinedCache.load(state.routes, state.stops)
        : (routes: state.routes, stops: state.stops);
    final searchRoutes = effective.routes;
    final searchStops = effective.stops;

    // Resolve the precise stop the user actually picked. We prefer the exact
    // stop id chosen in the autocomplete (so a name that exists 3x in 3 areas
    // always resolves to the one the user tapped, never a same-named other).
    // For programmatic prefill (history) where no option was tapped we fall
    // back to coordinate disambiguation against the other end's location.
    _startStop = _resolveStop(
      searchStops,
      _startOpt,
      _start.trim(),
      hintStop: _endStop,
    );
    _endStop = _resolveStop(
      searchStops,
      _endOpt,
      _end.trim(),
      hintStop: _startStop,
    );

    try {
      // Prefer the fast direct-route SQL query (correct forward direction, no
      // transfers). Fall back to the BFS planner when no single-leg route
      // exists. The SQL lookup is bus-only by design: it cannot return
      // train legs, so a start/end at a station simply yields nothing here
      // and the BFS below handles it.
      final direct = await state.repo.findDirectRoutes(
        _start.trim(),
        _end.trim(),
        startStop: _startStop,
        endStop: _endStop,
      );

      // Show each directly-serving bus line as its own result card so the user
      // can pick one route at a time.
      final directReturn = _includeReturn
          ? await state.repo.findDirectRoutes(
              _end.trim(),
              _start.trim(),
              startStop: _endStop,
              endStop: _startStop,
            )
          : const <BusRoute>[];
      final found = <SearchResult>[];
      void addDirect(BusRoute route, {required bool isReturn}) {
        final plan = PathStep(
          route: isReturn ? reversedBusRoute(route) : route,
          fromStop: _start.trim(),
          toStop: _end.trim(),
          isReturn: isReturn,
        );
        found.add(
          SearchResult(
            steps: [plan],
            transferCount: 0,
            totalDistance: calculatePathDistance([plan], searchStops),
          ),
        );
      }

      for (final route in direct) {
        addDirect(route, isReturn: false);
      }
      for (final route in directReturn) {
        addDirect(route, isReturn: true);
      }
      // Mirror a plan found by the reverse search (end -> start over
      // reversed bus routes) back into a start -> end plan: steps in
      // reverse order, endpoints swapped, bus routes un-reversed so
      // each leg is a forward span of its route. The old mapping set
      // EVERY step's endpoints to start/end, which destroyed transfer
      // stops and inflated distance/stop counts on multi-leg plans.
      // A walk attached to original step i+1 becomes the pre-ride walk
      // of mirrored step i. Train routes were never reversed, so their
      // legs keep the bundled route (endpoint-distance fallback).
      List<PathStep> mirrorReversePlan(List<PathStep> steps) {
        return [
          for (var i = steps.length - 1; i >= 0; i--)
            PathStep(
              route: steps[i].isTrain
                  ? steps[i].route
                  : reversedBusRoute(steps[i].route),
              fromStop: steps[i].toStop,
              toStop: steps[i].fromStop,
              isReturn: true,
              isTrain: steps[i].isTrain,
              walkFromStop: i + 1 < steps.length && steps[i + 1].hasWalkLeg
                  ? steps[i + 1].fromStop
                  : null,
              walkDistanceKm: i + 1 < steps.length
                  ? steps[i + 1].walkDistanceKm
                  : 0,
            ),
        ];
      }

      String planKey(List<PathStep> steps) => steps
          .map((st) => '${st.route.id}:${st.fromStop}>${st.toStop}')
          .join('|');

      if (_includeReturn && directReturn.isEmpty) {
        // Return search: bus routes are reversed, train routes stay in
        // their bundled direction (see reversedRoutesForSearch) — the
        // return trip uses the opposite-direction train route or the
        // circular route forward.
        final reverseDirect = (await performBFSAsync(
          _end.trim(),
          _start.trim(),
          reversedRoutesForSearch(searchRoutes),
          searchStops,
        )).where((result) => result.transferCount == 0);
        final existingKeys = found.map((r) => planKey(r.steps)).toSet();
        for (final result in reverseDirect) {
          final plan = mirrorReversePlan(result.steps);
          // A mirrored plan identical to a forward plan adds nothing.
          if (!existingKeys.add(planKey(plan))) continue;
          found.add(
            SearchResult(
              steps: plan,
              transferCount: result.transferCount,
              totalDistance: calculatePathDistance(plan, searchStops),
            ),
          );
        }
      }
      // Always run BFS and merge: a slow direct line must not be
      // labelled recommended when a transfer/train plan is faster.
      // All direct cards stay; distinct BFS alternatives join them and
      // the whole set is ranked by score below.
      {
        final bfsResults = <SearchResult>[
          ...await performBFSAsync(
            _start.trim(),
            _end.trim(),
            searchRoutes,
            searchStops,
          ),
        ];
        if (_includeReturn) {
          final reverse = await performBFSAsync(
            _end.trim(),
            _start.trim(),
            reversedRoutesForSearch(searchRoutes),
            searchStops,
          );
          final forwardKeys = bfsResults.map((r) => planKey(r.steps)).toSet();
          for (final result in reverse) {
            final plan = mirrorReversePlan(result.steps);
            if (!forwardKeys.add(planKey(plan))) continue;
            bfsResults.add(
              SearchResult(
                steps: plan,
                transferCount: result.transferCount,
                totalDistance: calculatePathDistance(plan, searchStops),
              ),
            );
          }
        }
        // Present up to 3 DISTINCT alternative plans (fewest transfers /
        // fewest stops ridden / shortest estimated time) instead of a
        // long list of near-identical BFS variants.
        found.addAll(buildAlternativePlans(bfsResults, maxPlans: 6));
      }
      final ranked = dedupePlans(found)..sort(comparePlansByScore);
      found
        ..clear()
        ..addAll(ranked);
      if (!mounted) return;
      setState(() {
        _results = found;
        _searching = false;
      });
      if (found.isNotEmpty) {
        try {
          await LocalStore.instance.addTripHistory(
            type: 'search',
            label: _start.trim(),
            subtitle: _end.trim(),
          );
        } catch (_) {
          // Search results remain useful even if local history cannot be saved.
        }
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _results = [];
        _searching = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('လမ်းကြောင်းရှာရာတွင် အခက်အခဲရှိပါသည်။ ထပ်ကြိုးစားပါ။'),
        ),
      );
    }
  }

  /// Resolve the precise [BusStop] for a query.
  /// [opt] is the exact option the user tapped in autocomplete — its id is
  /// authoritative, so a same-named stop in another area/direction is never
  /// picked. When [opt] is null (programmatic prefill) we fall back to
  /// [resolveStopByName] which disambiguates by the [hintStop]'s location.
  BusStop? _resolveStop(
    List<BusStop> stops,
    StopOption? opt,
    String name, {
    BusStop? hintStop,
  }) {
    if (opt != null) {
      final byId = stops.where((s) => s.id == opt.id).firstOrNull;
      if (byId != null) return byId;
    }
    return resolveStopByName(
      name,
      stops,
      hint: hintStop != null ? (lat: hintStop.lat, lng: hintStop.lng) : null,
    );
  }

  Future<void> _useCurrentLocation() async {
    final state = context.read<AppState>();
    final stops = _effectiveLists(state).stops;
    if (stops.isEmpty) return;
    setState(() => _locating = true);
    final ok = await LocationService.instance.ensurePermission();
    if (!ok) {
      if (!mounted) return;
      setState(() => _locating = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('တည်နေရာ ခွင့်ပြုချက် လိုအပ်ပါသည်')),
      );
      return;
    }
    final p = await LocationService.instance.currentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    if (p == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('တည်နေရာ မရနိုင်ပါ')));
      return;
    }
    _myPos = (lat: p.latitude, lng: p.longitude);
    BusStop nearest = stops.first;
    double minD = getDistance(
      p.latitude,
      p.longitude,
      nearest.lat,
      nearest.lng,
    );
    for (final s in stops) {
      final d = getDistance(p.latitude, p.longitude, s.lat, s.lng);
      if (d < minD) {
        minD = d;
        nearest = s;
      }
    }
    setState(() {
      _start = nearest.nameMm;
      _startStop = nearest;
      _startOpt = _stopIndex(
        stops,
        state.routes,
      ).options.where((o) => o.id == nearest.id).firstOrNull;
    });
    if (_end.trim().isNotEmpty) _search();
  }

  void _setStop(bool isStart, StopOption? opt) {
    if (opt != null && opt.raw.isEmpty) return; // empty-state sentinel
    final stop = opt == null
        ? null
        : _effectiveLists(
            context.read<AppState>(),
          ).stops.where((s) => s.id == opt.id).firstOrNull;
    setState(() {
      if (isStart) {
        _startOpt = opt;
        _startStop = stop;
        _start = opt?.raw ?? '';
      } else {
        _endOpt = opt;
        _endStop = stop;
        _end = opt?.raw ?? '';
      }
    });
  }

  /// Typing in a stop field: update the value synchronously (search
  /// and swap read it), but debounce the setState — rebuilding the
  /// whole page (result cards included) on every keystroke janked
  /// typing. The rebuild only drives the search-button enable state
  /// and line-number chips, so it can lag a beat; an empty<->non-empty
  /// transition still rebuilds immediately.
  void _onStopTextChanged(bool isStart, String text) {
    final wasEmpty = (isStart ? _start : _end).isEmpty;
    if (isStart) {
      _start = text;
      _startOpt = null;
      _startStop = null;
    } else {
      _end = text;
      _endOpt = null;
      _endStop = null;
    }
    _typingDebounce?.cancel();
    if (wasEmpty != text.isEmpty) {
      setState(() {});
    } else {
      _typingDebounce = Timer(const Duration(milliseconds: 250), () {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _typingDebounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final s = state.strings;
    final effective = _effectiveLists(state);
    final stopIndex = _stopIndex(effective.stops, effective.routes);
    final options = stopIndex.options;
    final stopByName = stopIndex.stopByName;

    // Line-number shortcut: when a field contains only a line query
    // ("89", "YBS 89", "၈၉"), offer that route itself so the user can
    // jump straight to its detail / stop list.
    final lineRoutes = <BusRoute>[];
    for (final text in [_start, _end]) {
      for (final route in routesForLineQuery(text, state.routes)) {
        if (!lineRoutes.any((r) => r.id == route.id)) lineRoutes.add(route);
      }
    }
    final lineOffers = lineRoutes.take(4).toList();

    final body = ListView(
      padding: const EdgeInsets.all(16),
      children: [
        MascotPageHeader(
          title: s.findRouteTitle,
          subtitle: s.en
              ? 'Best route, transfers and walking — sorted for you'
              : 'အကောင်းဆုံး လမ်းကြောင်း၊ ပြောင်းစီးနှင့် လမ်းလျှောက် အကွာအဝေး',
          pose: MascotPose.map,
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: UI.card(),
          child: Column(
            children: [
              _StopField(
                label: s.originLabel,
                value: _startOpt,
                options: options,
                nearLat: _myPos?.lat,
                nearLng: _myPos?.lng,
                indicator: AppColors.emerald,
                onChanged: (o) => _setStop(true, o),
                onTextChanged: (text) => _onStopTextChanged(true, text),
                trailing: Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: _locating ? null : _useCurrentLocation,
                      icon: _locating
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.gps_fixed, size: 14),
                      label: const Text(
                        'Near Me',
                        style: TextStyle(fontSize: 12),
                      ),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 48),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _openPicker(true),
                      icon: const Icon(Icons.map_outlined, size: 14),
                      label: Text(
                        s.pickOnMap,
                        style: const TextStyle(fontSize: 12),
                      ),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 48),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'စမှတ်နှင့် ဆုံးမှတ် လဲရန်',
                onPressed: () => setState(() {
                  final t = _start;
                  _start = _end;
                  _end = t;
                  final ts = _startStop;
                  _startStop = _endStop;
                  _endStop = ts;
                  final to = _startOpt;
                  _startOpt = _endOpt;
                  _endOpt = to;
                }),
                icon: const Icon(Icons.swap_vert),
              ),
              _StopField(
                label: s.destinationLabel,
                value: _endOpt,
                options: options,
                // Same-named destinations rank nearest to the origin
                // (or to me) first.
                nearLat: _startStop?.lat ?? _myPos?.lat,
                nearLng: _startStop?.lng ?? _myPos?.lng,
                indicator: AppColors.rose,
                onChanged: (o) => _setStop(false, o),
                onTextChanged: (text) => _onStopTextChanged(false, text),
                trailing: TextButton.icon(
                  onPressed: () => _openPicker(false),
                  icon: const Icon(Icons.map_outlined, size: 14),
                  label: Text(
                    s.pickOnMap,
                    style: const TextStyle(fontSize: 12),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 48),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.brand,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: (_start.isEmpty || _end.isEmpty || _searching)
                      ? null
                      : _search,
                  icon: _searching
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.search),
                  label: Text(_searching ? s.searching : s.searchRoute),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _includeReturn,
                  onChanged: (value) => setState(() => _includeReturn = value),
                  secondary: const Icon(
                    Icons.swap_horiz,
                    color: AppColors.brand,
                  ),
                  title: Text(
                    s.includeReturnTitle,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    s.includeReturnSubtitle,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _includeTrain,
                  onChanged: (value) {
                    setState(() => _includeTrain = value);
                    if (value) {
                      // Load the train bundle now so station names are in
                      // the autocomplete; re-run the search when results
                      // are already on screen so the toggle takes effect
                      // immediately.
                      _ensureCombined().then((_) {
                        if (mounted &&
                            _start.trim().isNotEmpty &&
                            _end.trim().isNotEmpty) {
                          _search();
                        }
                      });
                    } else if (_start.trim().isNotEmpty &&
                        _end.trim().isNotEmpty) {
                      _search();
                    }
                  },
                  secondary: const Icon(
                    Icons.train_rounded,
                    color: AppColors.brand,
                  ),
                  title: const Text(
                    'ရထားပါ ထည့်ရှာမယ်',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: const Text(
                    'ရန်ကုန်မြို့တွင်း ရထားလိုင်း ၂၃ ခု ပါဝင်မည်',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (lineOffers.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final route in lineOffers)
                ActionChip(
                  avatar: const Icon(Icons.directions_bus, size: 15),
                  label: Text(
                    s.lineStopsChip(route.displayName),
                    style: const TextStyle(fontSize: 12),
                  ),
                  backgroundColor: AppColors.brandLight,
                  onPressed: () => Nav.openRoute(context, route),
                ),
            ],
          ),
        ],
        const SizedBox(height: 16),
        if (_results.length >= 2) _compareStrip(context),
        ..._results.asMap().entries.map(
          (entry) => _resultCard(
            context,
            entry.value,
            stopByName,
            isRecommended: entry.key == 0,
          ),
        ),
        if (_results.isEmpty && _hasSearched && !_searching)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 40),
            child: Column(
              children: [
                const Icon(Icons.search, size: 40, color: AppColors.slate300),
                const SizedBox(height: 12),
                Text(
                  s.noRouteFound,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.slate500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  s.noRouteFoundHint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.slate500,
                  ),
                ),
              ],
            ),
          ),
      ],
    );

    if (!widget.withScaffold) return body;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'နောက်သို့',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(s.findRouteTitle),
      ),
      body: body,
    );
  }

  Future<void> _openPicker(bool isStart) async {
    final state = context.read<AppState>();
    final selected = await Navigator.push<BusStop>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPickerPage(
          stops: _effectiveLists(state).stops,
          title: isStart
              ? 'စတင်မည့်မှတ်တိုင် ရွေးချယ်ပါ'
              : 'ဆင်းမည့်မှတ်တိုင် ရွေးချယ်ပါ',
        ),
      ),
    );
    if (selected != null) {
      final opt = _stopIndex(
        _effectiveLists(state).stops,
        state.routes,
      ).options.where((o) => o.id == selected.id).firstOrNull;
      _setStop(isStart, opt);
    }
  }

  /// Feature 43: side-by-side comparison of the alternative plans.
  Widget _compareStrip(BuildContext context) {
    final compared = comparePlans(_results);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'လမ်းကြောင်း နှိုင်းယှဉ်ချက်',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                'ဘေးတိုက် ရွှေ့ကြည့်ပါ →',
                style: TextStyle(fontSize: 11, color: AppColors.slate500),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            // Fixed 188 clipped pills at large system fonts.
            height:
                188 *
                (MediaQuery.textScalerOf(context).scale(14) / 14)
                    .clamp(1.0, 1.4)
                    .toDouble(),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: compared.length,
              separatorBuilder: (_, __) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final c = compared[i];
                final lines = c.result.steps
                    .map((s) => s.isTrain ? 'ရထား' : 'YBS ${s.route.id}')
                    .join(' → ');
                return InkWell(
                  onTap: () => Nav.openRoutePlan(context, c.result.steps),
                  child: Container(
                    width: 186,
                    padding: const EdgeInsets.all(14),
                    decoration: UI.card(
                      border: i == 0 ? AppColors.brand : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lines,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '⏱ ${c.minutes} မိနစ်',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          c.transfers == 0
                              ? 'တိုက်ရိုက် · မှတ်တိုင် ${c.stops} ခု'
                              : 'ပြောင်း ${c.transfers} ကြိမ် · မှတ်တိုင် ${c.stops} ခု',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.slate500,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          c.walkMinutes == 0
                              ? 'လမ်းလျှောက် မလို'
                              : 'လမ်းလျှောက် ${c.walkMinutes} မိနစ်',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.slate500,
                          ),
                        ),
                        const Spacer(),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            if (i == 0)
                              const Pill(
                                'အကောင်းဆုံး',
                                bg: AppColors.brandLight,
                                fg: AppColors.brandHover,
                                icon: Icons.star,
                              ),
                            for (final b in c.badgesMm)
                              Pill(
                                b,
                                bg: AppColors.emeraldLight,
                                fg: AppColors.emeraldDark,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultCard(
    BuildContext context,
    SearchResult res,
    Map<String, BusStop> stopByName, {
    bool isRecommended = false,
  }) {
    final s = context.read<AppState>().strings;
    final first = res.steps.first;
    final last = res.steps.last;
    final fromStop = (_startStop != null && first.fromStop == _start)
        ? _startStop
        : stopByName[first.fromStop];
    final toStop = (_endStop != null && last.toStop == _end)
        ? _endStop
        : stopByName[last.toStop];
    return InkWell(
      onTap: () => Nav.openRoutePlan(context, res.steps),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: UI.card(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Wrap: recommended + direction + line badges + direct/
            // transfer pill overflowed a Row, squeezing the badge to
            // a green sliver. Everything wraps to the next line now.
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (isRecommended)
                  const Pill(
                    'အကောင်းဆုံးရွေးချယ်မှု',
                    bg: AppColors.brandLight,
                    fg: AppColors.brandHover,
                    icon: Icons.star,
                  ),
                Pill(
                  res.steps.first.isReturn ? 'အပြန်လမ်း' : 'အသွားလမ်း',
                  bg: res.steps.first.isReturn
                      ? AppColors.amberLight
                      : AppColors.brandLight,
                  fg: AppColors.brandHover,
                  icon: Icons.swap_horiz,
                ),
                for (int i = 0; i < res.steps.length; i++) ...[
                  RouteBadge(
                    // Train legs show the short title (ဇ-၂), never the
                    // raw synthetic id (train:za-2).
                    routeId: res.steps[i].isTrain
                        ? trainRouteTitle(res.steps[i].route)
                        : res.steps[i].route.id,
                    color: res.steps[i].route.color,
                    small: true,
                  ),
                  if (i < res.steps.length - 1)
                    const Icon(
                      Icons.chevron_right,
                      size: 14,
                      color: AppColors.slate300,
                    ),
                ],
                Pill(
                  res.transferCount == 0
                      ? s.directRoute
                      : s.transferPill(res.transferCount),
                  bg: res.transferCount == 0
                      ? AppColors.emeraldLight
                      : res.transferCount == 1
                      ? AppColors.amberLight
                      : AppColors.roseLight,
                  fg: res.transferCount == 0
                      ? AppColors.emeraldDark
                      : res.transferCount == 1
                      ? AppColors.brandHover
                      : const Color(0xFFBE123C),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              res.transferCount == 0
                  ? s.directRouteDesc
                  : s.transferRouteDesc(res.transferCount),
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.slate600,
              ),
            ),
            if (res.totalDistance > 0)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  s.estimatedDistance(res.totalDistance.toStringAsFixed(1)),
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.slate500,
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                s.estimatedTimeStops(
                  estimateTravelMinutes(res),
                  planStopCount(res.steps),
                ),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slate500,
                ),
              ),
            ),
            const SizedBox(height: 8),
            ...res.steps.expand((step) {
              final isFirstStep = step == first;
              final isLastStep = step == last;
              final from = isFirstStep && fromStop != null
                  ? fromStop
                  : stopByName[step.fromStop];
              final to = isLastStep && toStop != null
                  ? toStop
                  : stopByName[step.toStop];
              final fromLabel = _stopLabel(from, step.fromStop);
              final toLabel = _stopLabel(to, step.toStop);
              return <Widget>[
                // Walking-transfer leg before this ride: alight at
                // walkFromStop, walk to this ride's boarding stop.
                if (step.hasWalkLeg)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.directions_walk,
                          size: 16,
                          color: AppColors.brandHover,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            s.walkLeg(
                              step.walkFromStop ?? '',
                              step.fromStop,
                              (step.walkDistanceKm * 1000).round(),
                              step.walkMinutes,
                            ),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.brandHover,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 6),
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: step.route.color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                if (step.isTrain)
                                  Pill(
                                    'ရထား',
                                    bg: step.route.color.withValues(
                                      alpha: 0.15,
                                    ),
                                    fg:
                                        step.route.color.computeLuminance() >
                                            0.25
                                        ? AppColors.slate800
                                        : step.route.color,
                                    icon: Icons.train_rounded,
                                  )
                                else
                                  Pill(s.rideLabel),
                                const SizedBox(width: 6),
                                Text(
                                  step.isTrain
                                      ? 'ရထား ${trainRouteTitle(step.route)}'
                                      : 'YBS ${step.route.id}',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                if (step.route.qrPayment == '✅ Supported') ...[
                                  const SizedBox(width: 6),
                                  const Pill(
                                    'QR',
                                    bg: AppColors.amberLight,
                                    fg: AppColors.brandHover,
                                    icon: Icons.credit_card,
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$fromLabel မှ $toLabel အထိ',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.slate500,
                              ),
                            ),
                            if (legDistanceKm(step) > 0)
                              Text(
                                '${legDistanceKm(step).toStringAsFixed(1)} km',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppColors.slate500,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ];
            }),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => Nav.openRoutePlan(context, res.steps),
                icon: const Icon(Icons.map_outlined, size: 16),
                label: Text(s.viewMapDetail),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _stopLabel(BusStop? stop, String fallback) {
  if (stop == null) return fallback;
  final parts = <String>[];
  if (stop.roadMm.isNotEmpty) parts.add(stop.roadMm);
  if (stop.townshipMm.isNotEmpty && stop.townshipMm != stop.roadMm) {
    parts.add(stop.townshipMm);
  }
  if (parts.isEmpty) return stop.nameMm;
  return '${stop.nameMm} (${parts.join(' · ')})';
}

class _StopField extends StatefulWidget {
  final String label;
  final StopOption? value;
  final List<StopOption> options;
  final Color indicator;
  final ValueChanged<StopOption?> onChanged;
  final ValueChanged<String>? onTextChanged;
  final Widget? trailing;
  final double? nearLat;
  final double? nearLng;
  const _StopField({
    required this.label,
    required this.value,
    required this.options,
    required this.indicator,
    required this.onChanged,
    this.onTextChanged,
    this.trailing,
    this.nearLat,
    this.nearLng,
  });

  @override
  State<_StopField> createState() => _StopFieldState();
}

class _StopFieldState extends State<_StopField> {
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Wrap (not Row+Spacer): label + Near Me/Map buttons overflowed
        // narrow phones and large fonts; buttons drop to the next line.
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                widget.label.toUpperCase(),
                style: UI.label.copyWith(letterSpacing: 0.5),
              ),
            ),
            if (widget.trailing != null) widget.trailing!,
          ],
        ),
        const SizedBox(height: 6),
        // Key the Autocomplete by the selected option id so external changes
        // (map picker, swap, Near Me) rebuild it with the correct initial
        // text. Autocomplete fully owns its text controller — we never touch
        // it during build, which is what previously broke the dropdown.
        Autocomplete<StopOption>(
          key: ValueKey(widget.value?.id),
          initialValue: TextEditingValue(text: _displayFor(widget.value)),
          fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) {
            return TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: InputDecoration(
                hintText: 'ဥပမာ လှည်းတန်း / Hledan / ၃၅',
                prefixIcon: Container(
                  width: 4,
                  margin: const EdgeInsets.only(right: 8),
                  color: widget.indicator,
                ),
                prefixIconConstraints: const BoxConstraints(
                  minWidth: 12,
                  maxWidth: 12,
                ),
                suffixIcon: controller.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'ဖျက်ရန်',
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          controller.clear();
                          widget.onChanged(null);
                          widget.onTextChanged?.call('');
                        },
                      ),
              ),
              onChanged: (v) => widget.onTextChanged?.call(v),
            );
          },
          optionsBuilder: (t) {
            if (t.text.trim().isEmpty) {
              return const Iterable<StopOption>.empty();
            }
            // Ranked search: exact/prefix first, then substring, then a
            // similarity fallback so near-miss Burmese spellings (spacing,
            // medial order, small typos) still surface the intended stop.
            // Option display strings carry "road · township", so results
            // show the township alongside the name and same-named stops
            // stay distinguishable.
            final hits = searchStopOptions(
              t.text,
              widget.options,
              nearLat: widget.nearLat,
              nearLng: widget.nearLng,
            );
            // No match must SAY so: an empty dropdown that simply
            // never appears reads as "app မရပါ". A sentinel option
            // renders the explanation row (tapping it is a no-op,
            // guarded in _setStop).
            if (hits.isEmpty) {
              return const [StopOption(raw: '', display: '')];
            }
            return hits;
          },
          onSelected: (o) => widget.onChanged(o),
          optionsViewBuilder: (context, onSelected, opts) {
            return Align(
              alignment: Alignment.topLeft,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: 320,
                    maxWidth: 400,
                  ),
                  // Builder (lazy) instead of a children list: up to 50
                  // tiles were all built on every keystroke even
                  // though ~5 fit the dropdown height.
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    itemCount: opts.length,
                    itemBuilder: (context, i) {
                      final o = opts.elementAt(i);
                      if (o.raw.isEmpty) {
                        return const ListTile(
                          minTileHeight: 56,
                          leading: Icon(
                            Icons.search_off_outlined,
                            size: 20,
                            color: AppColors.slate500,
                          ),
                          title: Text(
                            'မှတ်တိုင် မတွေ့ပါ',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            'အမည်အပိုင်းအစ၊ English အမည် သို့မဟုတ် '
                            'မြို့နယ်ဖြင့် ထပ်စမ်းပါ',
                            style: TextStyle(
                              fontSize: 12,
                              color: AppColors.slate600,
                            ),
                          ),
                        );
                      }
                      // Distance from me / the other trip end, when
                      // known -- same-named stops are chosen by it.
                      final km =
                          widget.nearLat != null &&
                              widget.nearLng != null &&
                              o.lat != null &&
                              o.lng != null
                          ? getDistance(
                              widget.nearLat!,
                              widget.nearLng!,
                              o.lat!,
                              o.lng!,
                            )
                          : null;
                      final distanceLabel = km == null
                          ? null
                          : km < 1
                          ? '${(km * 1000).round()} m'
                          : '${km.toStringAsFixed(1)} km';
                      return ListTile(
                        minTileHeight: 56,
                        leading: const Icon(
                          Icons.place_outlined,
                          size: 20,
                          color: AppColors.brand,
                        ),
                        title: Row(
                          children: [
                            Expanded(
                              child: Text(
                                o.raw,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Roboto',
                                  fontFamilyFallback: [
                                    'Noto Sans Myanmar',
                                    'Padauk',
                                  ],
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (distanceLabel != null) ...[
                              const SizedBox(width: 8),
                              Pill(
                                distanceLabel,
                                bg: AppColors.brandLight,
                                fg: AppColors.brandHover,
                                icon: Icons.near_me_outlined,
                              ),
                            ],
                          ],
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (o.subtitle.isNotEmpty)
                              Text(
                                o.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Roboto',
                                  fontFamilyFallback: [
                                    'Noto Sans Myanmar',
                                    'Padauk',
                                  ],
                                  fontSize: 12,
                                  color: AppColors.slate600,
                                ),
                              ),
                            if (o.lines.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    for (final line in o.lines.take(8))
                                      Pill(
                                        line,
                                        bg: AppColors.slate100,
                                        fg: AppColors.slate700,
                                      ),
                                    if (o.lines.length > 8)
                                      Pill(
                                        '+${o.lines.length - 8}',
                                        bg: AppColors.slate100,
                                        fg: AppColors.slate700,
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        onTap: () => onSelected(o),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  String _displayFor(StopOption? opt) => opt?.display ?? '';
}
