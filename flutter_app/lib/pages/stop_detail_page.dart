import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';
import '../data/nearby_places.dart';
import '../models.dart';
import '../state/app_state.dart';
import '../services/location_service.dart';
import '../theme.dart';
import '../util/nav.dart';
import '../widgets/route_badge.dart';
import '../widgets/mascot.dart';
import '../widgets/osm_map.dart';
import 'find_route_page.dart';
import 'package:latlong2/latlong.dart';

class StopDetailPage extends StatefulWidget {
  final BusStop stop;
  const StopDetailPage({super.key, required this.stop});
  @override
  State<StopDetailPage> createState() => _StopDetailPageState();
}

class _StopDetailPageState extends State<StopDetailPage> {
  bool _showAllLines = false;

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final stop = widget.stop;
    // Each route has separate forward/backward entries (ids like "1" and
    // "1_suffix"). Show each base line number only once so the stop page
    // doesn't list the same route twice for its two directions.
    final seenLines = <String>{};
    final passing = <BusRoute>[];
    for (final r in state.routes) {
      if (!r.stops.contains(stop.nameMm)) continue;
      final base = r.id.split('_').first;
      if (seenLines.contains(base)) continue;
      seenLines.add(base);
      passing.add(r);
    }
    passing.sort((a, b) {
      final na = int.tryParse(a.id.split(' ').first);
      final nb = int.tryParse(b.id.split(' ').first);
      if (na != null && nb != null && na != nb) return na.compareTo(nb);
      return a.id.compareTo(b.id);
    });
    final visibleLines = _showAllLines || passing.length <= 12
        ? passing
        : passing.sublist(0, 12);
    final isFav = state.isFavStop(stop.id);

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              stop.nameMm,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            Text(
              stop.townshipMm,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.slate600),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: isFav ? 'အကြိုက်ဆုံး ဖြုတ်ရန်' : 'အကြိုက်ဆုံး ထည့်ရန်',
            onPressed: () => state.toggleFavStop(stop.id),
            icon: Icon(
              isFav ? Icons.star : Icons.star_border,
              color: isFav ? AppColors.amber : null,
            ),
          ),
        ],
      ),
      body: ListView(
        children: [
          // Stop map first (every YBS reference app shows the stop on
          // a map; this page showed raw coordinates only). Tiles may
          // fail -- the labelled marker stays on the schematic
          // background either way.
          SizedBox(
            height: 230,
            child: OsmMap(
              center: LatLng(stop.lat, stop.lng),
              zoom: 15,
              markers: [
                dotMarker(
                  LatLng(stop.lat, stop.lng),
                  color: AppColors.brand,
                  size: 16,
                  label: stop.nameMm,
                  subtitle: stop.townshipMm.isEmpty ? null : stop.townshipMm,
                  labelBold: true,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FindRoutePage(
                          initialStart: stop.nameMm,
                          withScaffold: true,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.trip_origin, size: 18),
                    label: const Text(
                      'ဒီက စမည်',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => FindRoutePage(
                          initialEnd: stop.nameMm,
                          withScaffold: true,
                        ),
                      ),
                    ),
                    icon: const Icon(Icons.place_outlined, size: 18),
                    label: const Text(
                      'ဒီကို သွားမည်',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.emeraldLight,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: Row(
              children: [
                const Mascot(pose: MascotPose.guide, size: 64),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'မှတ်တိုင်တည်နေရာ',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${stop.lat.toStringAsFixed(5)}, ${stop.lng.toStringAsFixed(5)}',
                        style: const TextStyle(
                          color: AppColors.slate600,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'မြေပုံဖွင့်မည်',
                  onPressed: () => _openMap(stop),
                  icon: const Icon(Icons.open_in_new, color: AppColors.brand),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _infoBox(
                        'မြို့နယ်',
                        stop.townshipMm.isEmpty ? '—' : stop.townshipMm,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _infoBox(
                        'လမ်း',
                        stop.roadMm.isEmpty ? '—' : stop.roadMm,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openWalkingDirections(stop),
                    icon: const Icon(Icons.directions_walk),
                    label: const Text('ဒီမှတ်တိုင်သို့ လမ်းလျှောက်လမ်းညွှန်'),
                  ),
                ),
                const SizedBox(height: 20),
                const Text('မှတ်တိုင်အနီး နေရာများ', style: UI.sectionTitle),
                const SizedBox(height: 4),
                const Text(
                  'နှိပ်ရင် မြေပုံ app မှာ ဒီမှတ်တိုင်အနီးက နေရာတွေ ရှာပြပေးပါမယ်',
                  style: TextStyle(fontSize: 12, color: AppColors.slate500),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final cat in kNearbyPlaceCategories)
                      ActionChip(
                        avatar: Icon(_nearbyIcon(cat.query), size: 16),
                        label: Text(cat.labelMm),
                        onPressed: () => _openNearby(cat, stop),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'ဖြတ်သန်းသွားသော ကားလိုင်းများ',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: UI.sectionTitle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Pill('${passing.length} လိုင်း'),
                  ],
                ),
                const SizedBox(height: 12),
                if (passing.isEmpty)
                  const Text(
                    'ဒီမှတ်တိုင်ကို ဖြတ်သန်းသော ကားလိုင်း မတွေ့ပါ။',
                    style: TextStyle(fontSize: 13, color: AppColors.slate600),
                  ),
                // Badge-only chips: the old tile repeated the number
                // ("100  YBS 100") and 63 of them filled the screen.
                // Show the first 12 lines, expand on demand.
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: visibleLines
                      .map(
                        (r) => RouteBadge(
                          routeId: r.id,
                          color: r.color,
                          small: true,
                          onTap: () => Nav.openRoute(context, r),
                        ),
                      )
                      .toList(),
                ),
                if (passing.length > 12)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: TextButton.icon(
                      onPressed: () =>
                          setState(() => _showAllLines = !_showAllLines),
                      icon: Icon(
                        _showAllLines ? Icons.expand_less : Icons.expand_more,
                        size: 18,
                      ),
                      label: Text(
                        _showAllLines
                            ? 'အနည်းငယ်သာ ပြရန်'
                            : 'ကျန် ${passing.length - 12} လိုင်း အားလုံး ပြရန်',
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  IconData _nearbyIcon(String query) {
    if (query.contains('market')) return Icons.storefront;
    if (query.contains('hospital')) return Icons.local_hospital;
    if (query.contains('school')) return Icons.school;
    if (query.contains('bank')) return Icons.account_balance;
    if (query.contains('restaurant')) return Icons.restaurant;
    return Icons.local_pharmacy;
  }

  Future<void> _openNearby(NearbyPlaceCategory cat, BusStop stop) async {
    final uri = nearbyPlacesSearchUri(cat, stop.lat, stop.lng);
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('မြေပုံ app ဖွင့်မရပါ')));
    }
  }

  Future<void> _openMap(BusStop stop) async {
    final uri = Uri.parse(
      'https://www.google.com/maps/search/?api=1'
      '&query=${stop.lat},${stop.lng}',
    );
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('မြေပုံ app ဖွင့်မရပါ')));
    }
  }

  Future<void> _openWalkingDirections(BusStop stop) async {
    final position = await LocationService.instance.currentPosition();
    if (!mounted) return;
    if (position == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('လမ်းလျှောက်လမ်းညွှန်အတွက် GPS ဖွင့်ပါ')),
      );
      return;
    }
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&origin=${position.latitude},${position.longitude}'
      '&destination=${stop.lat},${stop.lng}'
      '&travelmode=walking',
    );
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('လမ်းညွှန် app ဖွင့်မရပါ')));
    }
  }

  Widget _infoBox(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: UI.card(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: UI.label),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
