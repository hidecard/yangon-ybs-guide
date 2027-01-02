import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import '../config.dart';
import '../data/route_finder.dart';
import '../models.dart';
import '../services/location_service.dart';
import '../state/app_state.dart';
import '../widgets/osm_map.dart';
import '../widgets/mascot.dart';

/// Pick a stop by panning the map; shows stops within 1km of center.
class MapPickerPage extends StatefulWidget {
  final List<BusStop> stops;
  final String title;
  const MapPickerPage({super.key, required this.stops, required this.title});
  @override
  State<MapPickerPage> createState() => _MapPickerPageState();
}

class _MapPickerPageState extends State<MapPickerPage> {
  final _controller = MapController();
  // Yangon centre until GPS answers -- averaging every stop put the
  // first frame wherever outliers dragged it.
  LatLng _center = const LatLng(16.84, 96.17);
  Timer? _panDebounce;
  List<(BusStop, double)> _nearby = [];
  bool _locating = false;

  // The single nearest stop to the current map centre (any distance),
  // shown in the confirm bar so the user can pick with one tap even when
  // no stop falls inside the 1 km list below.
  BusStop? _nearest;
  double _nearestKm = 0;

  @override
  void initState() {
    super.initState();
    _updateNearby(_center);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _locate();
    });
  }

  @override
  void dispose() {
    _panDebounce?.cancel();
    super.dispose();
  }

  void _updateNearby(LatLng center) {
    BusStop? nearest;
    var nearestKm = double.infinity;
    final found = <(BusStop, double)>[];
    for (final s in widget.stops) {
      final d = getDistance(center.latitude, center.longitude, s.lat, s.lng);
      if (d < nearestKm) {
        nearestKm = d;
        nearest = s;
      }
      if (d <= 1.0) found.add((s, d));
    }
    found.sort((a, b) => a.$2.compareTo(b.$2));
    // One row per stop name: opposite kerbs of the same stop filled
    // the list with duplicates at different distances.
    final seenNames = <String>{};
    final limited = found
        .where((e) => seenNames.add(e.$1.nameMm))
        .take(40)
        .toList(growable: false);
    if (mounted) {
      setState(() {
        _nearby = limited;
        _nearest = nearest;
        _nearestKm = nearestKm;
      });
    }
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final p = await LocationService.instance.currentPosition();
    if (!mounted) return;
    setState(() => _locating = false);
    if (p != null) {
      final c = LatLng(p.latitude, p.longitude);
      _controller.move(c, 15);
      _center = c;
      _updateNearby(c);
    } else if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'တည်နေရာ မရပါ။ မြေပုံကို ရွှေ့ပြီး မှတ်တိုင် ရွေးနိုင်ပါသည်။',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, state, _) {
        // Label only the 8 nearest stops; labelling all 40 within
        // 1 km produced an unreadable pile of overlapping pills.
        // The rest stay as dots and are named in the list below.
        final markers = [
          for (var i = 0; i < _nearby.length; i++)
            dotMarker(
              LatLng(_nearby[i].$1.lat, _nearby[i].$1.lng),
              color: AppColors.blue,
              size: 14,
              label: i < 8
                  ? getDisambiguatedStopDisplay(_nearby[i].$1, state.stops).$1
                  : null,
              subtitle: i < 8
                  ? getDisambiguatedStopDisplay(_nearby[i].$1, state.stops).$2
                  : null,
            ),
        ];
        markers.add(
          dotMarker(
            _center,
            color: AppColors.brand,
            border: Colors.white,
            size: 18,
            label: 'ရွေးချယ်မည့်နေရာ',
          ),
        );

        return Scaffold(
          appBar: AppBar(
            title: Text(
              widget.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16),
            ),
          ),
          body: Column(
            children: [
              Expanded(
                flex: 5,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    OsmMap(
                      controller: _controller,
                      center: _center,
                      zoom: 14,
                      markers: markers,
                      onPositionChanged: (cam, _) {
                        _center = cam.center;
                        // Debounce: scanning every stop + setState on
                        // every pan frame janked low-end phones.
                        _panDebounce?.cancel();
                        _panDebounce = Timer(
                          const Duration(milliseconds: 180),
                          () {
                            if (mounted) _updateNearby(_center);
                          },
                        );
                      },
                    ),
                    // Center crosshair
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: AppColors.brand.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                        border: Border.all(color: AppColors.brand, width: 2),
                      ),
                    ),
                    const Positioned(
                      left: 10,
                      bottom: 96,
                      child: IgnorePointer(
                        child: Mascot(pose: MascotPose.phone, size: 56),
                      ),
                    ),
                    Positioned(
                      right: 12,
                      bottom: 12,
                      // Full-size FAB: .small is a 40dp target.
                      child: FloatingActionButton(
                        tooltip: 'လက်ရှိနေရာသို့ သွားရန်',
                        onPressed: _locating ? null : _locate,
                        backgroundColor: Colors.white,
                        foregroundColor: AppColors.brand,
                        child: _locating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.my_location),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: Container(
                  color: AppColors.bg,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Confirm bar: the nearest stop to the map centre,
                      // with its distance. Beyond 1 km the pick is still
                      // allowed, but a warning makes the distance clear.
                      if (_nearest != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                          decoration: const BoxDecoration(
                            color: AppColors.brandLight,
                            border: Border(
                              bottom: BorderSide(color: AppColors.borderLight),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'အနီးဆုံး မှတ်တိုင်: ${_nearest!.nameMm} '
                                '(${_nearestKm < 1 ? '${(_nearestKm * 1000).round()} m' : '${_nearestKm.toStringAsFixed(1)} km'})',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (_nearestKm > 1)
                                Padding(
                                  padding: const EdgeInsets.only(top: 2),
                                  child: Text(
                                    'သတိ: အနီးဆုံး မှတ်တိုင်က ${_nearestKm.toStringAsFixed(1)} km ဝေးနေပါတယ်။ လမ်းလျှောက်ရတာ များနိုင်ပါတယ်။',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.amber.shade800,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 6),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.brand,
                                    minimumSize: const Size.fromHeight(48),
                                  ),
                                  onPressed: () =>
                                      Navigator.pop(context, _nearest),
                                  icon: const Icon(Icons.check, size: 16),
                                  label: const Text('ဒီမှတ်တိုင် ရွေးမယ်'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                        child: Text(
                          'အနီးဆုံးမှတ်တိုင်များ (${_nearby.length})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Expanded(
                        child: _nearby.isEmpty
                            ? const Center(
                                child: Text(
                                  'ဤနေရာအနီးတွင် မှတ်တိုင်မရှိပါ',
                                  style: TextStyle(color: AppColors.slate600),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                itemCount: _nearby.length,
                                itemBuilder: (_, i) {
                                  final s = _nearby[i].$1;
                                  final d = _nearby[i].$2;
                                  return Card(
                                    elevation: 0,
                                    margin: const EdgeInsets.only(bottom: 8),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(16),
                                      side: const BorderSide(
                                        color: AppColors.borderLight,
                                      ),
                                    ),
                                    child: ListTile(
                                      leading: const Icon(
                                        Icons.location_on_outlined,
                                        color: AppColors.brand,
                                      ),
                                      title: Text(
                                        s.nameMm,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 14),
                                      ),
                                      subtitle: Text(
                                        s.townshipMm,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      trailing: Text(
                                        '${(d * 1000).toStringAsFixed(0)}m',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.brandHover,
                                        ),
                                      ),
                                      onTap: () => Navigator.pop(context, s),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
