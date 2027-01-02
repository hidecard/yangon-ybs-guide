import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config.dart';
import '../data/combined_routes.dart';
import '../data/frequent_places.dart';
import '../data/landmarks.dart';
import '../data/route_finder.dart';
import '../models.dart';
import '../services/background_alert_service.dart';
import '../services/local_store.dart';
import '../services/location_service.dart';
import '../services/notify_service.dart';
import '../state/app_state.dart';
import '../util/nav.dart';
import '../widgets/mascot.dart';

class AssistantPage extends StatefulWidget {
  const AssistantPage({super.key});
  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  bool _loading = false;
  final List<ChatMessage> _messages = [
    const ChatMessage(
      role: 'assistant',
      content:
          'မင်္ဂလာပါ! YBS Assistant ပါ။ ဘယ်ကနေ ဘယ်ကို သွားချင်လဲ? ဥပမာ - "မြေနီကုန်းကနေ ဆူးလေကို ဘယ်လိုသွားရမလဲ" လို့ မေးလို့ရပါတယ်။',
    ),
  ];

  List<String> _suggestions = const [];

  // ---- Conversation memory (session only) ----
  // Endpoints parsed from earlier messages are remembered so a follow-up
  // that names only the missing endpoint ("သင်္ဃန်းကျွန်းကို သွားချင်တယ်")
  // completes the trip instead of starting over. The precise stops are
  // the ones the user picked in a disambiguation prompt (or the nearest
  // stop for a landmark / "near me" query).
  String? _memStartName;
  String? _memEndName;
  BusStop? _memStartStop;
  BusStop? _memEndStop;
  BusStop? _lastNearestStop;

  // Endpoints of the trip currently waiting on a disambiguation choice.
  String? _pendingStartName;
  String? _pendingEndName;

  // Travel preference detected in the current question ('fast' /
  // 'direct' / 'cheap'; see [_detectIntent]). Kept in a field — like the
  // pending endpoints — so it survives a disambiguation round-trip and
  // is applied when the route is finally computed.
  String? _lastIntent;

  /// Cached combined (bus + Yangon train) lists; the train bundle is
  /// loaded once and the merged lists are rebuilt only when the bus
  /// lists change identity.
  final CombinedRoutesCache _combinedCache = CombinedRoutesCache();

  /// Bus + Yangon train routes/stops for BFS and stop-name resolution.
  /// On any train-load failure this is just the bus-only lists, so the
  /// Assistant degrades to bus-only instead of failing.
  Future<({List<BusRoute> routes, List<BusStop> stops})> _combinedLists(
    AppState state,
  ) => _combinedCache.load(state.routes, state.stops);

  // Memoised stop-name list for the parser/resolver caches in
  // route_finder (identity-keyed): rebuilding it per message defeated
  // those caches and re-sorted ~17k names on every question.
  List<BusStop>? _stopNamesSource;
  List<String>? _stopNamesCache;

  List<String> _stopNames(List<BusStop> stops) {
    if (!identical(_stopNamesSource, stops) || _stopNamesCache == null) {
      _stopNamesSource = stops;
      _stopNamesCache = stops.map((s) => s.nameMm).toList(growable: false);
    }
    return _stopNamesCache!;
  }

  /// Detects the user's travel preference from wording:
  /// "အမြန်"/"fast" → fastest plan, "တိုက်ရိုက်"/"မပြောင်း"/"direct" →
  /// direct (0-transfer) plan, "ဈေးသက်သာ"/"cheap" → fewest boardings.
  /// A hard constraint (direct) wins over a soft one (fast/cheap) when
  /// several keywords appear together.
  String? _detectIntent(String text) {
    final lower = text.toLowerCase();
    if (text.contains('တိုက်ရိုက်') ||
        text.contains('မပြောင်း') ||
        lower.contains('direct')) {
      return 'direct';
    }
    if (text.contains('အမြန်') || lower.contains('fast')) return 'fast';
    if (text.contains('ဈေးသက်သာ') || lower.contains('cheap')) {
      return 'cheap';
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _loadSuggestions();
    _loadFrequent();
  }

  /// Always-available Burmese starter questions (feature 31). These
  /// use phrasing the Assistant parser already understands (near-me,
  /// landmark and from→to forms).
  static const List<String> _starterChips = [
    'အနီးဆုံး မှတ်တိုင် ကနေ ဆူးလေကို',
    'မြေနီကုန်းကနေ ဆူးလေကို',
    'ဆူးလေကနေ ရွှေတိဂုံကို',
    'လှည်းတန်းကနေ မြန်မာပလာဇာကို တိုက်ရိုက်',
  ];

  List<FrequentPair> _frequent = const [];

  Future<void> _loadFrequent() async {
    try {
      final history = await LocalStore.instance.tripHistory();
      final pairs = rankFrequentPairs([
        for (final h in history)
          (
            type: h.type,
            label: h.label,
            subtitle: h.subtitle,
            timestamp: h.timestamp,
          ),
      ]);
      if (mounted && pairs.isNotEmpty) {
        setState(() => _frequent = pairs);
        _loadSuggestions();
      }
    } catch (_) {
      // Memory is a nicety; never break the Assistant for it.
    }
  }

  void _loadSuggestions() {
    final state = context.read<AppState>();
    final seen = <String>{};
    final suggestions = <String>[];
    // Feature 53: frequent pairs first, labeled အမြဲသွားနေကျ.
    for (final pair in _frequent) {
      if (seen.add(pair.promptMm)) suggestions.add(pair.labelMm);
    }
    for (final chip in _starterChips) {
      if (seen.add(chip)) suggestions.add(chip);
    }
    for (final route in state.routes) {
      if (route.stops.length < 2) continue;
      final a = route.stops.first.trim();
      final b = route.stops.last.trim();
      if (a.isEmpty || b.isEmpty || a == b) continue;
      final prompt = '$a ကနေ $b ကို';
      if (seen.add(prompt)) suggestions.add(prompt);
      if (suggestions.length >= 8) break;
    }
    if (mounted) {
      setState(() => _suggestions = suggestions);
    }
  }

  List<BusRoute>? _suggestionsRoutesSource;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Route data may finish loading after this page first builds
    // (lazy tabs); refresh chips so dynamic route prompts appear.
    // Guard on routes identity: didChangeDependencies also fires for
    // MediaQuery changes (keyboard open/close), and re-running
    // _loadSuggestions + setState on each was pure rebuild churn.
    final routes = context.read<AppState>().routes;
    if (!identical(_suggestionsRoutesSource, routes) &&
        _suggestions.length <= _starterChips.length) {
      _suggestionsRoutesSource = routes;
      _loadSuggestions();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _controller.text).trim();
    if (text.isEmpty || _loading) return;
    final state = context.read<AppState>();
    if (preset == null) _controller.clear();
    setState(() {
      _messages.add(ChatMessage(role: 'user', content: text));
      _loading = true;
    });
    _scrollDown();

    // No artificial typing delay: the loading indicator covers the
    // real parse/search time; a fixed 450 ms pause only made every
    // answer feel slower.
    ChatMessage reply;
    try {
      reply = await _answer(text, state);
    } catch (_) {
      // Never leave a sent message unanswered (and the typing spinner
      // stuck): fall back to a friendly retry message.
      reply = const ChatMessage(
        role: 'assistant',
        content:
            'တောင်းပန်ပါတယ်၊ အဖြေရှာရာမှာ အခက်အခဲရှိသွားပါတယ်။ ထပ်မေးကြည့်ပေးပါဦး။',
      );
    }

    if (mounted) {
      setState(() {
        _messages.add(reply);
        _loading = false;
      });
      _scrollDown();
    }
  }

  /// Builds an assistant reply: extracts start/end (with fuzzy name
  /// resolution), searches SQLite direct routes first, then falls back to the
  /// BFS transfer planner, and returns a rich Burmese response.
  Future<ChatMessage> _answer(String text, AppState state) async {
    // Route data not loaded yet (e.g. the first launch failed to decode the
    // bundle): say so explicitly instead of falling through to a misleading
    // "stop name not found" reply — or, for near-me queries, no useful
    // answer at all.
    if (state.stops.isEmpty || state.routes.isEmpty) {
      return const ChatMessage(
        role: 'assistant',
        content:
            'လမ်းကြောင်းဒေတာ မဖွင့်ရသေးပါဘူး။ App ကို ပိတ်ပြီး ပြန်ဖွင့်ကြည့်ပေးပါဦး။',
      );
    }

    // Combined (bus + Yangon train) stop names, so station names such
    // as ရန်ကုန်ဘူတာကြီး resolve in the user's message too.
    final combined = await _combinedLists(state);
    final allStopNames = _stopNames(combined.stops);

    // Handle "from my location" style queries.
    String? nearMeStart;
    var query = text;
    if (RegExp(
      r'ကျွန်တော်.*?နေ|ကိုယ်.*?နေ|မိမိနေ|လက်ရှိနေ|အနီးဆုံးမှတ်တိုင်|အနီးဆုံး',
    ).hasMatch(text)) {
      nearMeStart = await _nearestStopName(state);
      if (nearMeStart != null) {
        query = text.replaceAll(
          RegExp(
            r'ကျွန်တော်.*?နေ|ကိုယ်.*?နေ|မိမိနေ|လက်ရှိနေ|အနီးဆုံးမှတ်တိုင်|အနီးဆုံး',
          ),
          nearMeStart,
        );
      }
    }

    // Landmark recognition: a well-known place (ဆူးလေ, ရွှေတိဂုံ, လေဆိပ်…)
    // is replaced by its nearest actual stop so the normal extraction
    // below can work, and the reply notes which stop was used. Up to two
    // landmarks per message (origin + destination).
    final landmarkNotes = <String>[];
    final landmarkStops = <String, BusStop>{};
    final processedLandmarks = <String>{};
    for (var i = 0; i < 2; i++) {
      final landmark = findLandmarkInText(query);
      if (landmark == null) break;
      // The nearest stop's own name can contain the landmark alias (e.g.
      // a stop literally named လှည်းတန်း): never process one landmark
      // twice, or its note would be duplicated.
      if (!processedLandmarks.add(landmark.nameMm)) break;
      final nearest = nearestStopTo(state.stops, landmark.lat, landmark.lng);
      if (nearest == null) break;
      var replaced = false;
      for (final alias in landmark.aliases) {
        // Case-insensitive search so a Latin alias typed in any case
        // ("sule", "SULE") is replaced too; lowercasing is a no-op for
        // Burmese script, so one code path serves both.
        final idx = query.toLowerCase().indexOf(alias.toLowerCase());
        if (idx >= 0) {
          query =
              query.substring(0, idx) +
              nearest.nameMm +
              query.substring(idx + alias.length);
          replaced = true;
          break;
        }
      }
      if (!replaced) break;
      landmarkStops[nearest.nameMm] = nearest;
      landmarkNotes.add(
        '${landmark.nameMm} အတွက် အနီးဆုံးမှတ်တိုင် ${nearest.nameMm} ကို သုံးထားပါတယ်။',
      );
    }

    _lastIntent = _detectIntent(text);

    // Mixed-language "X to Y" pattern ("Sule to airport", "ဆူးလေ to
    // Hledan"): landmarks above have already been rewritten to stop
    // names, so each side just needs stop-name resolution (which itself
    // handles embedded names and fuzzy matches). When NEITHER side
    // resolves, fall through to the Burmese extraction below; a side
    // that stays null is filled from conversation memory as usual.
    Map<String, String?>? extracted;
    final toIdx = query.toLowerCase().indexOf(' to ');
    if (toIdx > 0) {
      final a = query.substring(0, toIdx).trim();
      final b = query.substring(toIdx + 4).trim();
      final ra = a.isEmpty ? null : resolveStopName(a, allStopNames);
      final rb = b.isEmpty ? null : resolveStopName(b, allStopNames);
      if (ra != null || rb != null) {
        extracted = {'start': ra, 'end': rb};
      }
    }
    extracted ??= extractStopsFromText(query, allStopNames);

    String? start = extracted?['start'];
    String? end = extracted?['end'];

    // Fuzzy-resolve partial / misspelled stop names (the "AI" touch).
    if (start != null) start = resolveStopName(start, allStopNames) ?? start;
    if (end != null) end = resolveStopName(end, allStopNames) ?? end;
    if (nearMeStart != null && start == null) start = nearMeStart;

    // ---- Conversation memory ----
    // A newly named endpoint replaces the remembered one (and drops the
    // remembered precise stop, which belonged to the old name); a missing
    // endpoint is filled in from memory.
    var usedMemory = false;
    if (start != null && start != _memStartName) {
      _memStartName = start;
      _memStartStop = null;
    }
    if (end != null && end != _memEndName) {
      _memEndName = end;
      _memEndStop = null;
    }
    if (start == null && _memStartName != null) {
      start = _memStartName;
      usedMemory = true;
    }
    if (end == null && _memEndName != null) {
      end = _memEndName;
      usedMemory = true;
    }
    // Precise stops from landmark / near-me resolution apply when the
    // endpoint name matches the stop they resolved to.
    if (start != null && landmarkStops.containsKey(start)) {
      _memStartStop = landmarkStops[start];
    }
    if (end != null && landmarkStops.containsKey(end)) {
      _memEndStop = landmarkStops[end];
    }
    if (start != null && _lastNearestStop?.nameMm == start) {
      _memStartStop = _lastNearestStop;
    }

    final notes = <String>[
      ...landmarkNotes,
      if (usedMemory)
        'မှတ်ထားတဲ့ ခရီးစဉ်အချက်အလက် (အစ: ${_memStartName ?? '-'}, အဆုံး: ${_memEndName ?? '-'}) ကို သုံးထားပါတယ်။',
    ];
    String withNotes(String body) =>
        notes.isEmpty ? body : '${notes.join('\n')}\n$body';

    if (start == null && end == null) {
      return ChatMessage(
        role: 'assistant',
        content: withNotes(
          'တောင်းပန်ပါတယ်၊ သင်ပြောတဲ့ မှတ်တိုင်အမည်ကို ရှာမတွေ့ပါဘူး။ ဥပမာ - "မြေနီကုန်းကနေ ဆူးလေကို ဘယ်လိုသွားရမလဲ" လို့ ပြန်မေးပေးပါဦး။',
        ),
      );
    }

    if (start != null && end == null) {
      return ChatMessage(
        role: 'assistant',
        content: withNotes('$start ကနေ ဘယ်ကို သွားချင်တာလဲခင်ဗျာ?'),
      );
    }

    if (start == null && end != null) {
      return ChatMessage(
        role: 'assistant',
        content: withNotes('$end ကို ဘယ်မှတ်တိုင်ကနေ လာမှာလဲခင်ဗျာ?'),
      );
    }

    if (start == end) {
      // Same origin and destination: say so instead of searching for
      // a loop ride that leaves and comes back.
      return ChatMessage(
        role: 'assistant',
        content: withNotes(
          '$start ကနေ $end ကို ဆိုတာ မှတ်တိုင်တစ်ခုတည်းပါ။ '
          'ကားစီးစရာ မလိုပါဘူး — အနီးအနားမှာပဲ ရှိပါတယ်။',
        ),
      );
    }

    return _resolveEndpoints(state, start!, end!, notes: notes);
  }

  /// Distinct physical locations for one stop [name]: stops sharing a
  /// name within ~350 m of each other (e.g. opposite platforms) collapse
  /// into one representative; far-apart same-named stops stay separate.
  List<BusStop> _distinctStopsForName(List<BusStop> stops, String name) {
    final reps = <BusStop>[];
    for (final s in stops) {
      if (s.nameMm != name) continue;
      final nearExisting = reps.any(
        (r) => getDistance(r.lat, r.lng, s.lat, s.lng) < 0.35,
      );
      if (!nearExisting) reps.add(s);
    }
    reps.sort((a, b) => a.townshipMm.compareTo(b.townshipMm));
    return reps.take(6).toList();
  }

  String _stopChoiceLabel(BusStop stop) {
    final parts = <String>[];
    if (stop.roadMm.isNotEmpty) parts.add(stop.roadMm);
    if (stop.townshipMm.isNotEmpty && stop.townshipMm != stop.roadMm) {
      parts.add(stop.townshipMm);
    }
    return parts.isEmpty
        ? stop.nameMm
        : '${stop.nameMm} (${parts.join(' · ')})';
  }

  /// Disambiguation gate, then route computation. When an endpoint name
  /// matches several far-apart locations and the user has not already
  /// picked one, the reply asks them to choose (the other endpoint is
  /// parked in [_pendingStartName]/[_pendingEndName] meanwhile).
  Future<ChatMessage> _resolveEndpoints(
    AppState state,
    String start,
    String end, {
    List<String> notes = const [],
  }) async {
    final combined = await _combinedLists(state);
    if (_memStartStop == null || _memStartStop!.nameMm != start) {
      final choices = _distinctStopsForName(combined.stops, start);
      if (choices.length > 1) {
        _pendingStartName = start;
        _pendingEndName = end;
        return ChatMessage(
          role: 'assistant',
          content:
              '"$start" ဆိုတဲ့ မှတ်တိုင် နေရာ ${choices.length} ခု ရှိပါတယ်။ စတင်မယ့် မှတ်တိုင် ဘယ်တစ်ခုလဲ ရွေးပေးပါ။',
          choices: choices,
          choiceRole: 'start',
        );
      }
    }
    if (_memEndStop == null || _memEndStop!.nameMm != end) {
      final choices = _distinctStopsForName(combined.stops, end);
      if (choices.length > 1) {
        _pendingStartName = start;
        _pendingEndName = end;
        return ChatMessage(
          role: 'assistant',
          content:
              '"$end" ဆိုတဲ့ မှတ်တိုင် နေရာ ${choices.length} ခု ရှိပါတယ်။ ဆင်းမယ့် မှတ်တိုင် ဘယ်တစ်ခုလဲ ရွေးပေးပါ။',
          choices: choices,
          choiceRole: 'end',
        );
      }
    }
    return _computeRoute(state, start, end, notes: notes);
  }

  /// Computes the route for a fully resolved trip and formats the reply.
  Future<ChatMessage> _computeRoute(
    AppState state,
    String start,
    String end, {
    List<String> notes = const [],
  }) async {
    // 1) Fast SQLite direct-route lookup (correct forward direction),
    // using the precise stops the user picked when available.
    final direct = await state.repo.findDirectRoutes(
      start,
      end,
      startStop: _memStartStop?.nameMm == start ? _memStartStop : null,
      endStop: _memEndStop?.nameMm == end ? _memEndStop : null,
    );
    final directResults = direct
        .map(
          (r) => SearchResult(
            steps: [PathStep(route: r, fromStop: start, toStop: end)],
            transferCount: 0,
            totalDistance: calculatePathDistance([
              PathStep(route: r, fromStop: start, toStop: end),
            ], state.stops),
          ),
        )
        .toList();

    // Intent-aware path: when the user asked for fastest / direct /
    // cheapest, gather direct AND transfer plans, dedupe them into
    // alternatives, and pick the plan that matches the preference.
    final intent = _lastIntent;
    if (intent != null) {
      return _computeRouteWithIntent(
        state,
        start,
        end,
        intent: intent,
        directResults: directResults,
        notes: notes,
      );
    }

    final combined = await _combinedLists(state);
    // Always merge direct + BFS transfer plans (background isolate):
    // a direct-only shortcut could label a slow direct line
    // "recommended" while a faster transfer plan exists, and the raw
    // BFS variant count ("12 routes") disagreed with Find Route's
    // distinct alternatives. Same alternatives + ranking as Find Route.
    final bfs = await performBFSAsync(
      start,
      end,
      combined.routes,
      combined.stops,
    );
    final found = buildAlternativePlans([...directResults, ...bfs]);

    if (found.isNotEmpty) {
      final directCount = found.where((r) => r.transferCount == 0).length;
      final transferCount = found.length - directCount;
      final best = found.first;
      final bestMinutes = estimateTravelMinutes(best);
      final summary = [
        ...notes,
        '$start မှ $end သို့ စီးရမည့် လမ်းကြောင်း ${found.length} ခု တွေ့ပါတယ်။',
        if (best.transferCount == 0)
          best.steps.first.isTrain
              ? 'အကောင်းဆုံး: ရထား ${trainRouteTitle(best.steps.first.route)} တိုက်ရိုက်စီးနိုင်ပါတယ်။'
              : 'အကောင်းဆုံး: YBS ${best.steps.first.route.id} တိုက်ရိုက်စီးနိုင်ပါတယ်။'
        else
          'အကောင်းဆုံးလမ်းကြောင်းမှာ ${best.transferCount} ကြိမ် ကားပြောင်းစီးရပါမယ်။',
        if (estimatePlanDistanceKm(best.steps) > 0)
          'ခန့်မှန်းအကွာအဝေး ${estimatePlanDistanceKm(best.steps).toStringAsFixed(1)} km၊ မှတ်တိုင် ${planStopCount(best.steps)} ခု စီးရပါမယ်။',
        'ခန့်မှန်းကြာချိန် $bestMinutes မိနစ်ခန့် ဖြစ်ပါတယ်။',
        if (directCount > 0) '• တိုက်ရိုက် လိုင်း $directCount ခု',
        if (transferCount > 0)
          '• ကားပြောင်းစီးရမည့် လမ်းကြောင်း $transferCount ခု',
        'အောက်က ရလဒ်ကို နှိပ်ပြီး အသေးစိတ် ကြည့်နိုင်ပါတယ်။',
      ].join('\n');
      await LocalStore.instance.addTripHistory(
        type: 'search',
        label: start,
        subtitle: end,
      );
      return ChatMessage(
        role: 'assistant',
        content: summary,
        results: found.take(4).toList(),
        startName: start,
        endName: end,
        plan: best,
      );
    }

    return ChatMessage(
      role: 'assistant',
      content: [
        ...notes,
        '$start မှ $end သို့ တိုက်ရိုက် သို့မဟုတ် တစ်ဆင့်ပြောင်း လမ်းကြောင်း ရှာမတွေ့ပါဘူး။ မှတ်တိုင်အမည်လေး အနည်းငယ် ပြောင်းကြည့်ပေးပါဦး။',
      ].join('\n'),
    );
  }

  /// Intent-aware route computation: merges the direct-route results
  /// with BFS transfer plans, dedupes them into distinct alternatives
  /// and picks the one matching the user's stated preference:
  /// - 'fast'   → lowest estimated travel time;
  /// - 'direct' → a 0-transfer plan; if none exists, the fewest-transfer
  ///   plan is offered with an explicit note instead of failing;
  /// - 'cheap'  → fewest boardings (bus segments), ETA as tie-break
  ///   (each boarding is another fare, so fewest boardings ≈ cheapest).
  Future<ChatMessage> _computeRouteWithIntent(
    AppState state,
    String start,
    String end, {
    required String intent,
    required List<SearchResult> directResults,
    List<String> notes = const [],
  }) async {
    final combined = await _combinedLists(state);
    final bfs = await performBFSAsync(
      start,
      end,
      combined.routes,
      combined.stops,
    );
    final alternatives = buildAlternativePlans([
      ...directResults,
      ...bfs,
    ], maxPlans: 10);
    if (alternatives.isEmpty) {
      return ChatMessage(
        role: 'assistant',
        content: [
          ...notes,
          '$start မှ $end သို့ လမ်းကြောင်း ရှာမတွေ့ပါဘူး။ မှတ်တိုင်အမည်လေး အနည်းငယ် ပြောင်းကြည့်ပေးပါဦး။',
        ].join('\n'),
      );
    }

    SearchResult chosen;
    String intentNote;
    if (intent == 'direct') {
      final directs = alternatives.where((r) => r.transferCount == 0).toList();
      if (directs.isNotEmpty) {
        chosen = (directs..sort(comparePlansByScore)).first;
        intentNote = 'တိုက်ရိုက် လမ်းကြောင်းကို ရွေးထားပါတယ်။';
      } else {
        // No direct plan: fewest transfers, then best score.
        // (buildAlternativePlans puts the FASTEST first, not this.)
        chosen =
            ([...alternatives]..sort((a, b) {
                  final t = a.transferCount.compareTo(b.transferCount);
                  return t != 0 ? t : comparePlansByScore(a, b);
                }))
                .first;
        intentNote =
            'တိုက်ရိုက် လိုင်း မရှိပါဘူး။ အနည်းဆုံး ${chosen.transferCount} ကြိမ် '
            'ပြောင်းစီးရမည့် လမ်းကြောင်းကို ပြထားပါတယ်။';
      }
    } else if (intent == 'cheap') {
      chosen = alternatives.reduce((a, b) {
        final byBoardings = a.steps.length.compareTo(b.steps.length);
        if (byBoardings != 0) return byBoardings < 0 ? a : b;
        return estimateTravelMinutes(a) <= estimateTravelMinutes(b) ? a : b;
      });
      intentNote =
          'ဈေးအသက်သာဆုံး (ကားပြောင်းစီးရတာ အနည်းဆုံး) လမ်းကြောင်းကို ရွေးထားပါတယ်။';
    } else {
      // 'fast' (and any future intent): lowest estimated travel time.
      chosen = alternatives.reduce(
        (a, b) => estimateTravelMinutes(a) <= estimateTravelMinutes(b) ? a : b,
      );
      intentNote = 'အမြန်ဆုံး လမ်းကြောင်းကို ရွေးထားပါတယ်။';
    }

    final minutes = estimateTravelMinutes(chosen);
    final summary = [
      ...notes,
      intentNote,
      '$start မှ $end သို့',
      'စီးရမည့် လိုင်း: ${chosen.steps.map((s) => s.isTrain ? 'ရထား ${trainRouteTitle(s.route)}' : 'YBS ${s.route.id}').join(' → ')}',
      if (chosen.transferCount == 0)
        'တိုက်ရိုက် စီးနိုင်ပါတယ်။'
      else
        '${chosen.transferCount} ကြိမ် ကားပြောင်းစီးရပါမယ်။',
      'ခန့်မှန်းကြာချိန် $minutes မိနစ်ခန့် ဖြစ်ပါတယ်။',
      'အောက်က ကတ်ကို နှိပ်ပြီး အသေးစိတ် ကြည့်နိုင်ပါတယ်။',
    ].join('\n');
    await LocalStore.instance.addTripHistory(
      type: 'search',
      label: start,
      subtitle: end,
    );
    final ordered = [
      chosen,
      ...alternatives.where((r) => !identical(r, chosen)),
    ];
    return ChatMessage(
      role: 'assistant',
      content: summary,
      results: ordered.take(4).toList(),
      startName: start,
      endName: end,
      plan: chosen,
    );
  }

  /// Quick action: set a background arrival alert for the answer's
  /// destination stop, using the same startBackgroundAlert API the
  /// route pages use.
  Future<void> _setArrivalAlert(ChatMessage msg) async {
    final endName = msg.endName;
    if (endName == null) return;
    final state = context.read<AppState>();
    final stop = (_memEndStop != null && _memEndStop!.nameMm == endName)
        ? _memEndStop
        : resolveStopByName(
            endName,
            state.stops,
            hint: _memStartStop != null
                ? (lat: _memStartStop!.lat, lng: _memStartStop!.lng)
                : null,
          );
    if (stop == null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ဆင်းမည့် မှတ်တိုင် ရှာမတွေ့ပါ')),
      );
      return;
    }
    try {
      await NotifyService.instance.requestPermission();
      await startBackgroundAlert(
        stopName: stop.nameMm,
        lat: stop.lat,
        lng: stop.lng,
        detail: 'သင်ဆင်းရမည့်မှတ်တိုင် ရောက်ခါနီးပါပြီ',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Alert ထားပြီးပါပြီ — ${stop.nameMm} နီးလာရင် အသိပေးပါမယ်',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Alert ထားရာတွင် အခက်အခဲရှိပါသည်')),
      );
    }
  }

  /// Handles a tap on a disambiguation choice chip: records the precise
  /// stop, then continues the parked trip (which may surface a second
  /// choice for the other endpoint before computing).
  Future<void> _onStopChoice(ChatMessage msg, BusStop stop) async {
    if (_loading) return;
    final state = context.read<AppState>();
    final role = msg.choiceRole ?? 'start';
    setState(() {
      _messages.add(ChatMessage(role: 'user', content: _stopChoiceLabel(stop)));
      _loading = true;
    });
    _scrollDown();

    if (role == 'start') {
      _memStartStop = stop;
      _memStartName = stop.nameMm;
    } else {
      _memEndStop = stop;
      _memEndName = stop.nameMm;
    }
    final start = _pendingStartName ?? _memStartName;
    final end = _pendingEndName ?? _memEndName;

    ChatMessage reply;
    try {
      if (start == null) {
        reply = const ChatMessage(
          role: 'assistant',
          content: 'ဘယ်မှတ်တိုင်ကနေ စီးမှာလဲ ပြောပေးပါဦး။',
        );
      } else if (end == null) {
        reply = ChatMessage(
          role: 'assistant',
          content: '$start ကနေ ဘယ်ကို သွားချင်တာလဲခင်ဗျာ?',
        );
      } else {
        reply = await _resolveEndpoints(state, start, end);
      }
    } catch (_) {
      reply = const ChatMessage(
        role: 'assistant',
        content:
            'တောင်းပန်ပါတယ်၊ အဖြေရှာရာမှာ အခက်အခဲရှိသွားပါတယ်။ ထပ်မေးကြည့်ပေးပါဦး။',
      );
    }
    if (mounted) {
      setState(() {
        _messages.add(reply);
        _loading = false;
      });
      _scrollDown();
    }
  }

  /// Quick action: recompute the trip in the opposite direction,
  /// swapping the remembered endpoints (and their precise stops) too.
  Future<void> _reverseTrip(ChatMessage msg) async {
    if (_loading || msg.startName == null || msg.endName == null) return;
    final state = context.read<AppState>();
    final start = msg.endName!;
    final end = msg.startName!;
    final tmpStop = _memStartStop;
    _memStartStop = _memEndStop;
    _memEndStop = tmpStop;
    _memStartName = start;
    _memEndName = end;
    // The reversed trip is a fresh question: don't silently re-apply the
    // previous message's fast/direct/cheap preference.
    _lastIntent = null;
    setState(() {
      _messages.add(
        ChatMessage(role: 'user', content: '$start ကနေ $end ကို (ပြောင်းပြန်)'),
      );
      _loading = true;
    });
    _scrollDown();
    ChatMessage reply;
    try {
      reply = await _resolveEndpoints(state, start, end);
    } catch (_) {
      reply = const ChatMessage(
        role: 'assistant',
        content:
            'တောင်းပန်ပါတယ်၊ အဖြေရှာရာမှာ အခက်အခဲရှိသွားပါတယ်။ ထပ်မေးကြည့်ပေးပါဦး။',
      );
    }
    if (mounted) {
      setState(() {
        _messages.add(reply);
        _loading = false;
      });
      _scrollDown();
    }
  }

  /// Quick action: save the best plan of a route answer as a favorite.
  Future<void> _saveAnswerAsFavorite(ChatMessage msg) async {
    final results = msg.results;
    if (results == null || results.isEmpty) return;
    await context.read<AppState>().saveTrip(results.first.steps);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('အကြိုက်ဆုံး ခရီးစဉ်ထဲ ထည့်ပြီးပါပြီ')),
    );
  }

  Future<String?> _nearestStopName(AppState state) async {
    if (state.stops.isEmpty) return null;
    final p = await LocationService.instance.currentPosition();
    if (p == null) return null;
    BusStop nearest = state.stops.first;
    double minD = getDistance(
      p.latitude,
      p.longitude,
      nearest.lat,
      nearest.lng,
    );
    for (final s in state.stops) {
      final d = getDistance(p.latitude, p.longitude, s.lat, s.lng);
      if (d < minD) {
        minD = d;
        nearest = s;
      }
    }
    _lastNearestStop = nearest;
    return nearest.nameMm;
  }

  void _scrollDown() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return Material(
      color: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.borderLight),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 12, 0),
                child: MascotPageHeader(
                  title: strings.tabAssistant,
                  subtitle: strings.en
                      ? 'Ask about routes, stops and fares'
                      : 'လမ်းကြောင်း၊ မှတ်တိုင်နှင့် ကားခ မေးမြန်းပါ',
                  pose: MascotPose.assistant,
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: _messages.length + (_loading ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (i >= _messages.length) {
                      return Semantics(
                        liveRegion: true,
                        label: 'ဖြေနေပါသည်',
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: EdgeInsets.all(8),
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                      );
                    }
                    return _bubble(_messages[i]);
                  },
                ),
              ),
              if (_suggestions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                  child: SizedBox(
                    height: 52,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _suggestions.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, i) => ActionChip(
                        label: Text(
                          _suggestions[i],
                          style: const TextStyle(fontSize: 12),
                        ),
                        backgroundColor: AppColors.brandLight,
                        labelStyle: const TextStyle(
                          color: AppColors.brandHover,
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        onPressed: _loading
                            ? null
                            : () {
                                // Frequent chips show a label; send
                                // the actual from→to prompt.
                                final label = _suggestions[i];
                                final pair = _frequent
                                    .where((p) => p.labelMm == label)
                                    .firstOrNull;
                                _send(pair?.promptMm ?? label);
                              },
                      ),
                    ),
                  ),
                ),
              SafeArea(
                top: false,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  decoration: const BoxDecoration(
                    color: AppColors.bg,
                    border: Border(
                      top: BorderSide(color: AppColors.borderLight),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          key: const ValueKey('assistant-composer'),
                          controller: _controller,
                          minLines: 1,
                          maxLines: 3,
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: strings.assistantHint,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 13,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 48,
                        height: 48,
                        child: Material(
                          key: const ValueKey('assistant-send'),
                          color: _loading
                              ? AppColors.slate300
                              : AppColors.brand,
                          borderRadius: BorderRadius.circular(999),
                          child: Semantics(
                            button: true,
                            enabled: !_loading,
                            label: 'ပို့ရန်',
                            onTap: _loading ? null : _send,
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: _loading ? null : _send,
                              child: const Icon(
                                Icons.send_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bubble(ChatMessage m) {
    final isUser = m.role == 'user';
    final bubble = Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      constraints: BoxConstraints(
        maxWidth: MediaQuery.of(context).size.width * 0.75,
      ),
      decoration: BoxDecoration(
        color: isUser ? AppColors.brand : Colors.white,
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(18),
          topRight: const Radius.circular(18),
          bottomLeft: Radius.circular(isUser ? 18 : 4),
          bottomRight: Radius.circular(isUser ? 4 : 18),
        ),
        border: isUser ? null : Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            m.content,
            style: TextStyle(
              fontSize: 14,
              color: isUser ? Colors.white : AppColors.text,
            ),
          ),
          if (m.plan != null) _planCard(m.plan!),
          if (m.choices != null && m.choices!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final stop in m.choices!)
                  ActionChip(
                    avatar: const Icon(Icons.location_on_outlined, size: 14),
                    label: Text(
                      _stopChoiceLabel(stop),
                      style: const TextStyle(fontSize: 12),
                    ),
                    backgroundColor: Colors.white,
                    onPressed: _loading ? null : () => _onStopChoice(m, stop),
                  ),
              ],
            ),
          ],
          if (m.results != null)
            ...m.results!.map(
              (res) => Semantics(
                button: true,
                label: 'လမ်းကြောင်း အသေးစိတ် ကြည့်ရန်',
                onTap: () => Nav.openRoutePlan(context, res.steps),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => Nav.openRoutePlan(context, res.steps),
                  child: Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.slate200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (int i = 0; i < res.steps.length; i++) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  res.steps[i].isTrain
                                      ? 'ရထား ${trainRouteTitle(res.steps[i].route)}'
                                      : 'YBS ${res.steps[i].route.id}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              if (i < res.steps.length - 1)
                                const Icon(
                                  Icons.chevron_right,
                                  size: 12,
                                  color: AppColors.slate500,
                                ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          res.totalDistance > 0
                              ? '${res.transferCount == 0 ? 'တိုက်ရိုက်' : '${res.transferCount} ဆင့်ပြောင်း'} • ${res.totalDistance.toStringAsFixed(1)} km'
                              : (res.transferCount == 0
                                    ? 'တိုက်ရိုက်'
                                    : '${res.transferCount} ဆင့်ပြောင်း'),
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.slate500,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: const [
                            Icon(
                              Icons.map_outlined,
                              size: 14,
                              color: AppColors.brand,
                            ),
                            SizedBox(width: 4),
                            Text(
                              'မြေပုံနှင့် အသေးစိတ်ကြည့်ရန်',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.brandHover,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          // Quick actions under a route answer: reverse the trip, open
          // the best plan's detail, or save it as a favorite.
          if (m.results != null &&
              m.results!.isNotEmpty &&
              m.startName != null &&
              m.endName != null) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: _loading ? null : () => _reverseTrip(m),
                  icon: const Icon(Icons.swap_horiz, size: 15),
                  label: const Text(
                    'ပြောင်းပြန်',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.brandHover,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 48),
                  ),
                ),
                TextButton.icon(
                  onPressed: () =>
                      Nav.openRoutePlan(context, m.results!.first.steps),
                  icon: const Icon(Icons.map_outlined, size: 15),
                  label: const Text('အသေးစိတ်', style: TextStyle(fontSize: 12)),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.brandHover,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 48),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _saveAnswerAsFavorite(m),
                  icon: const Icon(Icons.bookmark_border, size: 15),
                  label: const Text(
                    'အကြိုက်ထည့်ရန်',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.brandHover,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 48),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _setArrivalAlert(m),
                  icon: const Icon(
                    Icons.notifications_active_outlined,
                    size: 15,
                  ),
                  label: const Text(
                    'Alert ထားမယ်',
                    style: TextStyle(fontSize: 12),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.brandHover,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 48),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
    if (isUser) {
      return Align(alignment: Alignment.centerRight, child: bubble);
    }
    // Assistant answers carry the headset mascot avatar (preview 5).
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Mascot(pose: MascotPose.assistant, size: 40, alive: false),
        ),
        const SizedBox(width: 6),
        Flexible(child: bubble),
      ],
    );
  }

  /// Rich answer card for the chosen plan: a mini vertical timeline
  /// (one coloured node per ride segment, a transfer node between
  /// segments, a walking node for walking-transfer legs) plus a summary
  /// line. Tapping the card opens the full plan detail, like the result
  /// cards below it.
  Widget _planCard(SearchResult plan) {
    final minutes = estimateTravelMinutes(plan);
    final stops = planStopCount(plan.steps);
    final lines = plan.steps
        .map(
          (s) => s.isTrain
              ? 'ရထား ${trainRouteTitle(s.route)}'
              : 'YBS ${s.route.id}',
        )
        .join(' → ');
    return Semantics(
      button: true,
      label: 'ရွေးထားသော လမ်းကြောင်း အသေးစိတ် ကြည့်ရန်',
      onTap: () => Nav.openRoutePlan(context, plan.steps),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Nav.openRoutePlan(context, plan.steps),
        child: Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.brand),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.route, size: 14, color: AppColors.brand),
                  SizedBox(width: 4),
                  Text(
                    'ရွေးထားသော လမ်းကြောင်း',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: AppColors.brandHover,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ..._timelineWidgets(plan),
              const SizedBox(height: 8),
              Text(
                '$lines • မှတ်တိုင် $stops ခု • ခန့်မှန်း $minutes မိနစ် • '
                '${plan.transferCount == 0 ? 'တိုက်ရိုက်' : '${plan.transferCount} ဆင့်ပြောင်း'}',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slate600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Timeline rows for [_planCard]: for each ride segment a dot in the
  /// route's colour with its from → to stops; before a segment, either a
  /// walking node (when the segment starts with a walking transfer) or —
  /// between two rides at the same stop — a transfer node.
  List<Widget> _timelineWidgets(SearchResult plan) {
    final rows = <Widget>[];
    for (var i = 0; i < plan.steps.length; i++) {
      final step = plan.steps[i];
      if (step.hasWalkLeg) {
        rows.add(
          _timelineRow(
            node: const Icon(
              Icons.directions_walk,
              size: 12,
              color: AppColors.brandHover,
            ),
            text:
                '🚶 ${step.walkFromStop ?? ''} မှ ${step.fromStop} သို့ '
                '${(step.walkDistanceKm * 1000).round()} m လမ်းလျှောက် '
                '(${step.walkMinutes} မိနစ်)',
            bold: true,
          ),
        );
      } else if (i > 0) {
        rows.add(
          _timelineRow(
            node: const Icon(
              Icons.swap_horiz,
              size: 12,
              color: AppColors.slate500,
            ),
            text: step.isTrain
                ? '${step.fromStop} ဘူတာမှာ ရထား ${trainRouteTitle(step.route)} ကို ပြောင်းစီးပါ'
                : '${step.fromStop} မှာ ကားပြောင်းစီးပါ',
          ),
        );
      }
      rows.add(
        _timelineRow(
          node: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: step.route.color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 1.5),
            ),
          ),
          text: step.isTrain
              ? 'ရထား ${trainRouteTitle(step.route)}: ${step.fromStop} → ${step.toStop}'
              : 'YBS ${step.route.id}: ${step.fromStop} → ${step.toStop}',
          bold: true,
        ),
      );
    }
    return rows;
  }

  Widget _timelineRow({
    required Widget node,
    required String text,
    bool bold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 16, child: Center(child: node)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
                color: bold ? AppColors.text : AppColors.slate500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
