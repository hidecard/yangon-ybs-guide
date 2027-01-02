import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config.dart';
import '../l10n/app_strings.dart';
import '../data/holidays.dart';
import '../data/nearest_stops.dart';
import '../data/route_finder.dart';
import '../services/local_store.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../util/nav.dart';
import '../pages/assistant_page.dart';
import '../pages/find_route_page.dart';
import '../pages/routes_page.dart';
import '../widgets/route_badge.dart';
import '../widgets/mascot.dart';
import '../widgets/osm_map.dart';
import 'package:latlong2/latlong.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    final strings = state.strings;
    final quickActions = [
      (
        Icons.search,
        strings.homeFindRoute,
        AppColors.brand,
        AppConfig.findRouteTab,
      ),
      (
        Icons.directions_bus,
        strings.homeBusLines,
        AppColors.amber,
        AppConfig.routesTab,
      ),
      (
        Icons.chat_bubble,
        strings.tabAssistant,
        AppColors.primary,
        AppConfig.assistantTab,
      ),
      // Fourth cell: a 3-item grid left an empty hole in row 2.
      (
        Icons.star,
        strings.tabFavorites,
        AppColors.rose,
        AppConfig.favoritesTab,
      ),
    ];

    // v3.7.0 map-first home: map with search pill + wave mascot, then a
    // white bottom sheet (nearest stops) overlapping the map, then the
    // existing quick actions / tips / recents below it.
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _mapHeader(state, strings),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (upcomingHoliday(DateTime.now()) != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.amberLight,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.event_available,
                        color: Color(0xFF92400E),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          holidayBannerMm(
                            upcomingHoliday(DateTime.now())!,
                            DateTime.now(),
                          ),
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.5,
                children: quickActions
                    .map((a) => _quickAction(a.$1, a.$2, a.$3, a.$4))
                    .toList(),
              ),
              const SizedBox(height: 16),
              Text(strings.travelTips, style: UI.sectionTitle),
              const SizedBox(height: 12),
              ..._travelTips.map(_tipCard),
              const SizedBox(height: 12),
              _RecentSearches(state: state),
            ],
          ),
        ),
      ],
    );
  }

  /// Map-first header: Yangon map, search pill, quick chips, the wave
  /// mascot greeting on the map, and the nearest-stops bottom sheet
  /// overlapping the map's lower edge (approved preview screen 1).
  Widget _mapHeader(AppState state, AppStrings strings) {
    // A light sample of real stops as dots — not a fake route line.
    final stops = state.stops;
    final step = stops.length > 36 ? stops.length ~/ 36 : 1;
    final markers = [
      for (var i = 0; i < stops.length; i += step)
        if (stops[i].lat != 0 && stops[i].lng != 0)
          dotMarker(
            LatLng(stops[i].lat, stops[i].lng),
            color: i % (step * 6) == 0 ? AppColors.amber : AppColors.brand,
            size: 11,
          ),
    ];
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 336,
          child: OsmMap(
            center: const LatLng(16.84, 96.17),
            zoom: 12,
            markers: markers,
            interactive: false,
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 300),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.borderLight),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.10),
                  blurRadius: 18,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              children: [
                Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: AppColors.slate200,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 10),
                _NearestStopsCard(state: state),
              ],
            ),
          ),
        ),
        Positioned(
          top: 14,
          left: 16,
          right: 16,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                button: true,
                label: strings.homeFindRoute,
                onTap: () => _openQuickAction(context, AppConfig.findRouteTab),
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  elevation: 3,
                  shadowColor: AppColors.primary.withValues(alpha: 0.18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(999),
                    onTap: () =>
                        _openQuickAction(context, AppConfig.findRouteTab),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 52),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          const Icon(Icons.search, color: AppColors.brand),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              strings.en
                                  ? 'Where do you want to go?'
                                  : 'ဘယ်ကို သွားချင်လဲ?',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.slate600,
                              ),
                            ),
                          ),
                          const Icon(
                            Icons.my_location,
                            color: AppColors.brand,
                            size: 20,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _homeChip(
                    Icons.directions_bus,
                    strings.homeBusLines,
                    AppConfig.routesTab,
                  ),
                  _homeChip(
                    Icons.chat_bubble_outline,
                    strings.tabAssistant,
                    AppConfig.assistantTab,
                  ),
                  _homeChip(
                    Icons.search,
                    strings.homeFindRoute,
                    AppConfig.findRouteTab,
                  ),
                ],
              ),
            ],
          ),
        ),
        const Positioned(
          left: 18,
          top: 186,
          child: Mascot(pose: MascotPose.wave, size: 92),
        ),
      ],
    );
  }

  Widget _homeChip(IconData icon, String label, int tabIndex) {
    return Material(
      color: Colors.white.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () => _openQuickAction(context, tabIndex),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: AppColors.brand),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 230),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickAction(IconData icon, String label, Color color, int tabIndex) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _openQuickAction(context, tabIndex),
      child: Container(
        decoration: UI.card(),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(height: 10),
            // Fixed-aspect grid cell: clamp scaling and ellipsize so a
            // large system font cannot overflow/clip the card.
            Flexible(
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openQuickAction(BuildContext context, int tabIndex) {
    // Open the three primary actions as independent routes. This keeps the
    // tap target reliable even when the optional YBS New tab is hidden and
    // avoids relying on a stale IndexedStack position from a saved build.
    if (tabIndex == AppConfig.findRouteTab) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const FindRoutePage(withScaffold: true),
        ),
      );
      return;
    }
    if (tabIndex == AppConfig.routesTab) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _QuickActionPage(
            title: context.read<AppState>().strings.homeBusLines,
            child: const RoutesPage(),
          ),
        ),
      );
      return;
    }
    if (tabIndex == AppConfig.assistantTab) {
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const _QuickActionPage(
            title: 'Assistant',
            child: AssistantPage(),
          ),
        ),
      );
      return;
    }
    _switchTab(context, tabIndex);
  }

  void _switchTab(BuildContext context, int index) {
    final switchTab = TabSwitcher.of(context);
    if (switchTab != null && index >= 0) switchTab(index);
  }

  Widget _tipCard((IconData, String, String, String) tip) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: UI.card(),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Mascot(pose: tip.$4, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tip.$2,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tip.$3,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.slate500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _travelTips = <(IconData, String, String, String)>[
  (
    Icons.info_outline,
    'ရာသီဥတု ပြင်ဆင်မှု',
    'နေပူရင် ဦးထုပ်/နေကာမျက်မှန်၊ မိုးရွာရင် ထီးဆောင်သွားပါ။',
    MascotPose.rain,
  ),
  (
    Icons.person_outline,
    'လုံခြုံရေး သတိပေးချက်',
    'လူကျပ်တဲ့အချိန်မှာ ခိတ်နှိုက်နဲ့ သူခိုးတွေကို အထူးသတိထားပါ။',
    MascotPose.sign,
  ),
  (
    Icons.navigation_outlined,
    'မှတ်တိုင်မကျော်စေရန်',
    'အိပ်ပျော်မသွားအောင် ဖုန်းအချက်ပေးသံ ပေးထားပါ။',
    MascotPose.sleepy,
  ),
  (
    Icons.credit_card,
    'YBS ကတ် အကြံပြုချက်',
    'ကတ်ထဲ ငွေကြိုတင်ဖြည့်ပြီး လက်ကျန်ငွေကို ပုံမှန်စစ်ဆေးပါ။',
    MascotPose.book,
  ),
];

/// InheritedWidget to let child pages switch bottom-nav tabs.
class _QuickActionPage extends StatelessWidget {
  final String title;
  final Widget child;
  const _QuickActionPage({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: child,
    );
  }
}

class TabSwitcher extends InheritedWidget {
  final void Function(int) onSwitch;
  const TabSwitcher({super.key, required this.onSwitch, required super.child});
  static void Function(int)? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabSwitcher>()?.onSwitch;
  @override
  bool updateShouldNotify(covariant InheritedWidget oldWidget) => false;
}

// ---------- Nearest stops card ----------
class _NearestStopsCard extends StatefulWidget {
  final AppState state;
  const _NearestStopsCard({required this.state});
  @override
  State<_NearestStopsCard> createState() => _NearestStopsCardState();
}

class _NearestStopsCardState extends State<_NearestStopsCard> {
  ({double lat, double lng})? _pos;
  bool _locating = false;
  String? _error;

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _error = null;
    });
    final p = await LocationService.instance.currentPosition();
    if (!mounted) return;
    if (p == null) {
      setState(() {
        _error =
            'တည်နေရာ မရရှိသေးပါ။ Location ဖွင့်ထားပြီး permission ကို Allow လုပ်ပါ။';
        _locating = false;
      });
      return;
    }
    setState(() {
      _pos = (lat: p.latitude, lng: p.longitude);
      _locating = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final nearest = _pos == null
        ? const <NearestStop>[]
        : nearestStops(state.stops, _pos!.lat, _pos!.lng, limit: 5);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.borderLight),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _locating ? null : _locate,
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(9),
                          decoration: BoxDecoration(
                            color: AppColors.rose.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.location_on,
                            size: 18,
                            color: AppColors.rose,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'အနီးနားမှတ်တိုင်များ',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                ),
                              ),
                              SizedBox(height: 2),
                              Text(
                                'ယခုနေရာအနီးရှိ မှတ်တိုင်များ',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppColors.slate500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _locating ? null : _locate,
                style: FilledButton.styleFrom(
                  backgroundColor: _pos == null
                      // rose-700: white text on rose is only 3.7:1.
                      ? const Color(0xFFBE123C)
                      : AppColors.slate100,
                  foregroundColor: _pos == null
                      ? Colors.white
                      : AppColors.slate600,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  minimumSize: const Size(0, 48),
                ),
                icon: _locating
                    ? const SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.gps_fixed, size: 13),
                label: Text(
                  _pos == null ? 'ယခု နေရာ' : 'ပြန်ရယူ',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_pos == null && _error == null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(
                color: AppColors.slate100,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                '“ယခုနေရာ” ကိုနှိပ်ပြီး သင့်အနီးရှိ မှတ်တိုင်များနှင့် ကားလိုင်းများကို ကြည့်ရှုနိုင်ပါသည်။',
                style: TextStyle(
                  fontSize: 12,
                  color: AppColors.slate500,
                  height: 1.35,
                ),
              ),
            ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: const TextStyle(fontSize: 12, color: Color(0xFFBE123C)),
              ),
            ),
          if (_pos != null && nearest.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'အနီးအနားမှာ မှတ်တိုင် မတွေ့ပါ။ ရန်ကုန်အတွင်း ရောက်မှ '
                'ထပ်စမ်းပါ၊ သို့မဟုတ် မှတ်တိုင်အမည်ဖြင့် ရှာပါ။',
                style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.slate600),
              ),
            ),
          ...nearest.map((e) => _stopRow(context, state, e)),
        ],
      ),
    );
  }

  Widget _stopRow(BuildContext context, AppState state, NearestStop entry) {
    final stop = entry.stop;
    final passing = state.routesForStop(stop.nameMm, limit: 6);
    // Compact card: name + distance on the first line, line badges as
    // small chips wrapping underneath. The old Row squeezed the name
    // between the icon and a wide distance pill (truncating it) and the
    // badges stretched into full-width bars.
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Nav.openStop(context, stop),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.bg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.borderLight),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.location_on_outlined,
                      size: 18,
                      color: AppColors.rose,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      stop.nameMm,
                      maxLines: 2,
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        height: 1.25,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Pill(
                    '${entry.distanceLabel} · လမ်းလျှောက် ${entry.walkMinutes} မိနစ်',
                    bg: AppColors.rose.withValues(alpha: 0.12),
                    fg: const Color(0xFFBE123C),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 26),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: passing.isEmpty
                      ? [
                          const Text(
                            'ကားလိုင်း မတွေ့ပါ',
                            style: TextStyle(
                              fontSize: 11,
                              color: AppColors.slate500,
                            ),
                          ),
                        ]
                      : passing
                            .map(
                              (r) => RouteBadge(
                                routeId: r.id,
                                color: r.color,
                                small: true,
                              ),
                            )
                            .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------- Recent searches ----------
class _RecentSearches extends StatefulWidget {
  final AppState state;
  const _RecentSearches({required this.state});
  @override
  State<_RecentSearches> createState() => _RecentSearchesState();
}

class _RecentSearchesState extends State<_RecentSearches> {
  List<TripHistoryItem> _history = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final h = await LocalStore.instance.tripHistory();
    if (mounted) setState(() => _history = h);
  }

  @override
  Widget build(BuildContext context) {
    if (_history.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(widget.state.strings.recentSearches, style: UI.sectionTitle),
            const Spacer(),
            TextButton.icon(
              onPressed: () async {
                await LocalStore.instance.clearTripHistory();
                _load();
              },
              icon: const Icon(Icons.delete_outline, size: 14),
              label: Text(widget.state.strings.clearHistory),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.slate600,
                minimumSize: const Size(0, 48),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._history.map(
          (item) => InkWell(
            onTap: () => _onTapItem(context, item),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: UI.card(),
              child: Row(
                children: [
                  Icon(
                    item.type == 'search'
                        ? Icons.search
                        : item.type == 'route'
                        ? Icons.directions_bus
                        : Icons.location_on_outlined,
                    size: 18,
                    color: AppColors.brand,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                        if (item.subtitle != null)
                          Text(
                            item.subtitle!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.slate500,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    timeAgo(item.timestamp),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.slate500,
                    ),
                  ),
                  IconButton(
                    tooltip: 'မှတ်တမ်း ဖျက်ရန်',
                    onPressed: () async {
                      await LocalStore.instance.removeTripHistory(item.id);
                      _load();
                    },
                    icon: const Icon(
                      Icons.close,
                      size: 18,
                      color: AppColors.slate500,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  void _onTapItem(BuildContext context, TripHistoryItem item) {
    switch (item.type) {
      case 'route':
        final r = widget.state.repo.routeById(item.routeId ?? '');
        if (r != null) Nav.openRoute(context, r);
        break;
      case 'stop':
        final stop = widget.state.stops
            .where((s) => s.nameMm == item.label)
            .firstOrNull;
        if (stop != null) Nav.openStop(context, stop);
        break;
      case 'search':
      default:
        // Push a fresh Find Route page pre-filled with the search. (The page
        // lives in a persistent IndexedStack, so simply switching tabs would
        // not re-read the pending search — a fresh route ensures it loads.)
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => FindRoutePage(
              initialStart: item.label,
              initialEnd: item.subtitle ?? '',
              withScaffold: true,
            ),
          ),
        );
        break;
    }
  }
}
