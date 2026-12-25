// Route-search accuracy: ranking, distance consistency, parser roles.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ybs_guide/data/route_compare.dart';
import 'package:ybs_guide/data/route_finder.dart';
import 'package:ybs_guide/models.dart';

BusStop _s(int id, String name, double lat, double lng) => BusStop(
  id: id, lat: lat, lng: lng, nameEn: name, nameMm: name,
  roadEn: '', roadMm: '', townshipEn: '', townshipMm: '',
);

/// Route A->...->Z through [mids]; coordinates spaced ~1.11 km apart in lat.
BusRoute _route(String id, List<BusStop> stops) => BusRoute(
  id: id, color: Colors.blue,
  stops: [for (final s in stops) s.nameMm], stopsDetailed: stops,
);

SearchResult _plan(BusRoute r, String from, String to) {
  final step = PathStep(route: r, fromStop: from, toStop: to);
  return SearchResult(
    steps: [step], transferCount: 0,
    totalDistance: calculatePathDistance([step], r.stopsDetailed),
  );
}

void main() {
  // Slow winding line 30: A -> far detour -> Z (longer travelled distance).
  final slow = _route('30', [
    _s(1, 'A', 16.80, 96.15), _s(2, 'M1', 16.84, 96.19),
    _s(3, 'M2', 16.82, 96.17), _s(4, 'Z', 16.84, 96.15),
  ]);
  // Fast direct line 41: A -> Z shorter path, same endpoints.
  final fast = _route('41', [
    _s(1, 'A', 16.80, 96.15), _s(5, 'N1', 16.82, 96.15),
    _s(4, 'Z', 16.84, 96.15),
  ]);

  test('recommended is fastest, not first result (30 vs 41 regression)', () {
    final plans = buildAlternativePlans([_plan(slow, 'A', 'Z'), _plan(fast, 'A', 'Z')]);
    expect(plans.first.steps.first.route.id, '41');
    expect(estimateTravelMinutes(plans.first),
        lessThan(estimateTravelMinutes(plans.last)));
    final compared = comparePlans(plans);
    expect(compared.first.isFastest, isTrue);
  });

  test('distance consistent: card = leg sum = plan distance', () {
    final p = _plan(slow, 'A', 'Z');
    expect(p.totalDistance, closeTo(estimatePlanDistanceKm(p.steps), 1e-9));
    expect(p.totalDistance, closeTo(legDistanceKm(p.steps.first), 1e-9));
    // Travelled distance exceeds straight-line A->Z.
    expect(p.totalDistance, greaterThan(getDistance(16.80, 96.15, 16.84, 96.15)));
  });

  test('stop count is board->alight span', () {
    expect(planStopCount(_plan(slow, 'A', 'Z').steps), 3);
    expect(planStopCount(_plan(fast, 'A', 'Z').steps), 2);
  });

  test('duplicate plans removed', () {
    final dup = dedupePlans([_plan(fast, 'A', 'Z'), _plan(fast, 'A', 'Z')]);
    expect(dup.length, 1);
  });

  test('parser: destination-first Burmese keeps roles', () {
    final names = ['လှည်းတန်း', 'ဆင်မင်းဈေး'];
    final r = extractStopsFromText('ဆင်မင်းဈေးကို လှည်းတန်းကနေ သွားချင်တယ်', names);
    expect(r?['start'], 'လှည်းတန်း');
    expect(r?['end'], 'ဆင်မင်းဈေး');
    final r2 = extractStopsFromText('လှည်းတန်းကနေ ဆင်မင်းဈေးကို ဘယ်လိုသွားရမလဲ', names);
    expect(r2?['start'], 'လှည်းတန်း');
    expect(r2?['end'], 'ဆင်မင်းဈေး');
  });

  test('parser: single destination / origin', () {
    final names = ['လှည်းတန်း', 'ဆင်မင်းဈေး'];
    expect(extractStopsFromText('ဆင်မင်းဈေးကို သွားချင်တယ်', names)?['end'], 'ဆင်မင်းဈေး');
    expect(extractStopsFromText('လှည်းတန်းကနေ သွားမယ်', names)?['start'], 'လှည်းတန်း');
  });
}
