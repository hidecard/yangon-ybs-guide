import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../config.dart';
import '../data/route_finder.dart' show filterRoutesForQuery;
import '../models.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../util/nav.dart';
import '../widgets/route_badge.dart';
import '../widgets/ui_states.dart';
import '../widgets/mascot.dart';
import '../widgets/osm_map.dart' show turnaroundIndex;
import 'package:latlong2/latlong.dart';

class RoutesPage extends StatefulWidget {
  const RoutesPage({super.key});
  @override
  State<RoutesPage> createState() => _RoutesPageState();
}

class _RoutesPageState extends State<RoutesPage> {
  String _search = '';
  // Owned controller: the clear button previously only reset _search,
  // leaving the typed text visible in the (uncontrolled) field.
  final _searchController = TextEditingController();
  Timer? _searchDebounce;

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    // Debounce: filter+sort+list rebuild per keystroke janked typing
    // on low-end phones. Empty<->non-empty rebuilds immediately so
    // the clear icon and empty state stay responsive.
    final wasEmpty = _search.isEmpty;
    _search = value;
    _searchDebounce?.cancel();
    if (wasEmpty != value.isEmpty) {
      setState(() {});
    } else {
      _searchDebounce = Timer(const Duration(milliseconds: 200), () {
        if (mounted) setState(() {});
      });
    }
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() => _search = '');
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    // Cached haystacks/sort keys in the data layer (see
    // filterRoutesForQuery) instead of rebuilding a stop map and
    // re-lowercasing every field on every build.
    final filtered = filterRoutesForQuery(
      state.routes,
      state.stops,
      _search,
      state.favRoutes,
    );

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
          child: MascotPageHeader(
            title: state.strings.tabRoutes,
            subtitle: state.strings.en
                ? 'Every YBS line, its stops and fare'
                : 'YBS လိုင်းအားလုံး၊ မှတ်တိုင်နှင့် ကားခ',
            pose: MascotPose.search,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _searchController,
            onChanged: _onSearchChanged,
            decoration: InputDecoration(
              hintText:
                  'လိုင်းနံပါတ်၊ မှတ်တိုင် သို့မဟုတ် မြို့နယ်ဖြင့် ရှာရန်',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'ဖျက်မည်',
                      onPressed: _clearSearch,
                      icon: const Icon(Icons.clear),
                    ),
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? YbsEmptyView(
                  icon: Icons.route_outlined,
                  title: _search.trim().isEmpty
                      ? 'လမ်းကြောင်း မရှိသေးပါ'
                      : 'ရှာဖွေမှု ရလဒ်မတွေ့ပါ',
                  message: _search.trim().isEmpty
                      ? 'လမ်းကြောင်းအချက်အလက်များကို ပြန်လည် Update လုပ်ပါ။'
                      : 'ကားလိုင်းနံပါတ်၊ မှတ်တိုင် သို့မဟုတ် မြို့နယ်အမည်ဖြင့် ထပ်စမ်းပါ။',
                  actionLabel: _search.trim().isEmpty
                      ? null
                      : 'ရှာဖွေမှု ဖျက်မည်',
                  onAction: _search.trim().isEmpty ? null : _clearSearch,
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  itemCount: filtered.length,
                  // RepaintBoundary per card: scrolling repaints only
                  // the cards entering the viewport, not the list.
                  itemBuilder: (_, i) => RepaintBoundary(
                    child: _routeCard(context, state, filtered[i]),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _routeCard(BuildContext context, AppState state, BusRoute r) {
    final isFav = state.isFavRoute(r.id);
    final start = r.stops.isNotEmpty ? r.stops.first : '—';
    // End = turnaround terminus, not stops.last: the raw sequence is
    // out-and-back, so last is a return-leg stop near the start and
    // cards read "လှည်းကူးဈေး -> လှည်းကူးဈေး".
    final terminusIdx = turnaroundIndex([
      for (final s in r.stopsDetailed) LatLng(s.lat, s.lng),
    ]);
    final end = terminusIdx >= 0 && terminusIdx < r.stops.length
        ? r.stops[terminusIdx]
        : r.stops.isNotEmpty
        ? r.stops.last
        : '—';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: UI.card(),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => Nav.openRoute(context, r),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  RouteBadge(routeId: r.id, color: r.color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if ((r.operator ?? '').isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Pill(r.operator!, icon: Icons.credit_card),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: isFav
                        ? 'အကြိုက်ဆုံး ဖြုတ်ရန်'
                        : 'အကြိုက်ဆုံး ထည့်ရန်',
                    onPressed: () => state.toggleFavRoute(r.id),
                    icon: Icon(
                      isFav ? Icons.star : Icons.star_border,
                      // slate300 star was near-invisible (1.5:1).
                      color: isFav ? AppColors.amber : AppColors.slate500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _stopLine(AppColors.slate300, start),
              const SizedBox(height: 8),
              _stopLine(AppColors.brand, end),
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 8),
              Row(
                children: [
                  Text(
                    '${r.stops.length} မှတ်တိုင်',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.slate500,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const Spacer(),
                  const Text(
                    'အသေးစိတ်ကြည့်မည်',
                    style: TextStyle(
                      fontSize: 12,
                      // brandHover: brand amber is 3.2:1 as small text.
                      color: AppColors.brandHover,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: AppColors.brandHover,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stopLine(Color dot, String text) {
    return Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
