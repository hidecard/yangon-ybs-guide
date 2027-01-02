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
  LatLng _center = const LatLng(16.8, 96.15);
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
    if (widget.stops.isNotEmpty) {
      final lat =
          widget.stops.map((s) => s.lat).reduce((a, b) => a + b) /
          widget.stops.length;
      final lng =
          widget.stops.map((s) => s.lng).reduce((a, b) => a + b) /
          widget.stops.length;
      _center = LatLng(lat, lng);
    }
    _updateNearby(_center);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _locate();
    });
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
    final limited = found.take(40).toList(growable: false);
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
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, state, _) {
        final markers = _nearby.map((e) {
          final (displayName, subtitle) = getDisambiguatedStopDisplay(
            e.$1,
            state.stops,
          );
          return dotMarker(
            LatLng(e.$1.lat, e.$1.lng),
            color: AppColors.blue,
            size: 14,
            label: displayName,
            subtitle: subtitle,
          );
        }).toList();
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
                flex: 3,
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
                        _updateNearby(cam.center);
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
                      left: 14,
                      bottom: 10,
                      child: Mascot(pose: MascotPose.phone, size: 76),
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
                flex: 2,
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
                          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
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
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.amber.shade800,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 8),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: AppColors.brand,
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
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          'အနီးဆုံးမှတ်တိုင်များ (${_nearby.length})',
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
