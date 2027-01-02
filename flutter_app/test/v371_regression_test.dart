// v3.7.1 phone-screenshot regressions: badge stretching, nearest-stop
// duplicates, map label clutter, trip next-stop contradictions.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ybs_guide/data/nearest_stops.dart';
import 'package:ybs_guide/data/route_finder.dart';
import 'package:ybs_guide/data/trip_progress.dart';
import 'package:ybs_guide/models.dart';
import 'package:ybs_guide/services/local_store.dart';
import 'package:ybs_guide/widgets/osm_map.dart';
import 'package:ybs_guide/widgets/route_badge.dart';

BusStop _s(int id, String name, double lat, double lng) => BusStop(
  id: id,
  lat: lat,
  lng: lng,
  nameEn: name,
  nameMm: name,
  roadEn: '',
  roadMm: '',
  townshipEn: '',
  townshipMm: '',
);

void main() {
  group('nearest stops dedupe (home screenshot)', () {
    test('same-name kerb entries within 350m appear once, nearest wins', () {
      // User at 16.8000,96.1500. Market stop at ~100m and its opposite
      // kerb ~190m; another same-name stop 2km away is a different place.
      final stops = [
        _s(1, 'ဆင်မင်းဈေး', 16.8009, 96.1500),
        _s(2, 'ဆင်မင်းဈေး', 16.8017, 96.1500),
        _s(3, 'သီရိမင်္ဂလာဈေး', 16.8016, 96.1500),
        _s(4, 'သီရိမင်္ဂလာဈေး', 16.8025, 96.1500),
        _s(5, 'ဆင်မင်းဈေး', 16.8180, 96.1500),
      ];
      final result = nearestStops(stops, 16.8000, 96.1500, limit: 5);
      final names = result.map((e) => e.stop.nameMm).toList();
      expect(names.where((n) => n == 'ဆင်မင်းဈေး').length, 2); // near + far
      expect(names.where((n) => n == 'သီရိမင်္ဂလာဈေး').length, 1);
      expect(result.first.stop.id, 1);
      expect(result.map((e) => e.stop.id), isNot(contains(2)));
      expect(result.map((e) => e.stop.id), isNot(contains(4)));
    });
  });

  group('trip progress single source (hero vs banner screenshot)', () {
    // Boarding + 8 intermediate + destination = 10 stops, plan says 9.
    final names = [
      'ဆင်မင်းဈေး',
      'ဂွတ်တော',
      for (var i = 0; i < 7; i++) 'S$i',
      'လှည်းတန်း',
    ];
    test('before boarding: next=boarding, remaining=plan stop count 9', () {
      final v = tripProgressView(names, 0);
      expect(v.currentStop, isNull);
      expect(v.nextStop, 'ဆင်မင်းဈေး');
      expect(v.remaining, 9);
      expect(v.fraction, 0);
    });
    test('after boarding: current=boarding, next=ဂွတ်တော, remaining 9', () {
      final v = tripProgressView(names, 1);
      expect(v.currentStop, 'ဆင်မင်းဈေး');
      expect(v.nextStop, 'ဂွတ်တော');
      expect(v.remaining, 9);
    });
    test('counts down to 1 at destination, index clamped', () {
      expect(tripProgressView(names, 9).remaining, 1);
      expect(tripProgressView(names, 9).nextStop, 'လှည်းတန်း');
      expect(tripProgressView(names, 99).index, 9);
      expect(tripProgressView(names, -3).index, 0);
      expect(tripProgressView(const [], 0).remaining, 0);
    });
    test('overlay payload agrees with the view', () {
      final payload = LocalStore.tripOverlayPayload({
        'index': 0,
        'stops': [
          for (final n in names) {'name': n, 'lat': 16.8, 'lng': 96.15},
        ],
      });
      expect(payload['nextStop'], 'ဆင်မင်းဈေး');
      expect(payload['currentStop'], isNull);
      expect(payload['remaining'], 9);
    });
  });

  group('map label density (116-stop route screenshot)', () {
    test('zoom 12 labels only ends + priority', () {
      final labelled = mapLabelIndices(
        count: 116,
        zoom: 12,
        priority: {40, 41},
      );
      expect(labelled, {0, 115, 40, 41});
    });
    test('labels get denser with zoom but stay spaced', () {
      final z13 = mapLabelIndices(count: 116, zoom: 13);
      final z15 = mapLabelIndices(count: 116, zoom: 15);
      final z17 = mapLabelIndices(count: 116, zoom: 17);
      expect(z13.length, lessThan(z15.length));
      expect(z15.length, lessThan(z17.length));
      expect(z13.length, lessThan(15));
      expect(z17, containsAll([0, 115]));
    });
    test('short plan at zoom 13 labels ends + next only', () {
      final labelled = mapLabelIndices(count: 10, zoom: 13, priority: {1});
      expect(labelled, {0, 9, 1});
    });
  });

  group('route badge layout (full-width bar screenshot)', () {
    testWidgets('badge in a Wrap keeps intrinsic width, chips inline', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  RouteBadge(routeId: '117', color: Colors.green, small: true),
                  RouteBadge(routeId: '130', color: Colors.green, small: true),
                  RouteBadge(routeId: '141', color: Colors.green, small: true),
                ],
              ),
            ),
          ),
        ),
      );
      final sizes = tester
          .widgetList(find.byType(RouteBadge))
          .map((w) => tester.getSize(find.byWidget(w)))
          .toList();
      for (final size in sizes) {
        expect(size.width, lessThan(80)); // was ~240 full-width bar
        expect(size.height, 28);
      }
      // All three on one line (same y).
      final ys = tester
          .widgetList(find.byType(RouteBadge))
          .map((w) => tester.getTopLeft(find.byWidget(w)).dy)
          .toSet();
      expect(ys.length, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('long variant badge stays visible, not a sliver', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Wrap(
              spacing: 8,
              children: [
                Pill('အကောင်းဆုံးရွေးချယ်မှု', icon: Icons.star),
                Pill('အသွားလမ်း', icon: Icons.swap_horiz),
                RouteBadge(routeId: '117', color: Colors.green, small: true),
                Pill('တိုက်ရိုက်'),
              ],
            ),
          ),
        ),
      );
      final badge = tester.getSize(find.byType(RouteBadge));
      expect(badge.width, greaterThanOrEqualTo(36));
      expect(find.text('117'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('route-find accuracy audit fixes', () {
    test('parser: မှာ is not origin, အထိ/က are dest/origin', () {
      final names = ['လှည်းတန်း', 'ဆူးလေ'];
      final r = extractStopsFromText(
        'ဆူးလေမှာ ဆင်းမယ် လှည်းတန်းကနေ စီးမယ်',
        names,
      );
      expect(r?['start'], 'လှည်းတန်း');
      expect(r?['end'], 'ဆူးလေ');
      final r2 = extractStopsFromText('ဆူးလေအထိ လှည်းတန်းက စီးမယ်', names);
      expect(r2?['start'], 'လှည်းတန်း');
      expect(r2?['end'], 'ဆူးလေ');
    });
    test('parser: same stop both ends, spaced names', () {
      final names = ['လှည်းတန်း', 'ဆူးလေ'];
      final r = extractStopsFromText('ဆူးလေကနေ ဆူးလေကို သွားမယ်', names);
      expect(r?['start'], 'ဆူးလေ');
      expect(r?['end'], 'ဆူးလေ');
      final r2 = extractStopsFromText('လှည်း တန်း ကနေ ဆူး လေ ကို', names);
      expect(r2?['start'], 'လှည်းတန်း');
      expect(r2?['end'], 'ဆူးလေ');
    });
    test('walk minutes: per-leg ceil summed', () {
      BusRoute route(String id) => BusRoute(
        id: id,
        color: Colors.blue,
        stops: const ['A', 'B'],
        stopsDetailed: [_s(1, 'A', 16.8, 96.15), _s(2, 'B', 16.81, 96.15)],
      );
      final steps = [
        PathStep(
          route: route('1'),
          fromStop: 'A',
          toStop: 'B',
          walkFromStop: 'X',
          walkDistanceKm: 0.1,
        ),
        PathStep(
          route: route('2'),
          fromStop: 'A',
          toStop: 'B',
          walkFromStop: 'Y',
          walkDistanceKm: 0.1,
        ),
      ];
      expect(
        planWalkMinutes(steps),
        steps[0].walkMinutes + steps[1].walkMinutes,
      );
    });
    test('dedupe: same line forward+return is one plan, best kept', () {
      final stops = [
        _s(1, 'A', 16.80, 96.15),
        _s(2, 'M', 16.82, 96.15),
        _s(3, 'Z', 16.84, 96.15),
      ];
      final route = BusRoute(
        id: '41',
        color: Colors.blue,
        stops: const ['A', 'M', 'Z'],
        stopsDetailed: stops,
      );
      SearchResult plan(bool ret) {
        final step = PathStep(
          route: route,
          fromStop: 'A',
          toStop: 'Z',
          isReturn: ret,
        );
        return SearchResult(
          steps: [step],
          transferCount: 0,
          totalDistance: calculatePathDistance([step], stops),
        );
      }

      expect(dedupePlans([plan(false), plan(true)]).length, 1);
    });
    test('BFS transfers off a route that reaches destination', () {
      // Winding direct A->T->...->Z vs alight at T onto fast T->Z.
      final a = _s(1, 'A', 16.80, 96.15);
      final t = _s(2, 'T', 16.81, 96.15);
      final far = _s(3, 'F', 16.90, 96.25);
      final z = _s(4, 'Z', 16.82, 96.15);
      final winding = BusRoute(
        id: '30',
        color: Colors.blue,
        stops: const ['A', 'T', 'F', 'Z'],
        stopsDetailed: [a, t, far, z],
      );
      final fast = BusRoute(
        id: '41',
        color: Colors.blue,
        stops: const ['T', 'Z'],
        stopsDetailed: [t, z],
      );
      final results = performBFS('A', 'Z', [winding, fast], [a, t, far, z]);
      expect(results, isNotEmpty);
      expect(results.first.steps.length, 2); // transfer plan ranked first
      expect(results.first.steps.last.route.id, '41');
    });
  });
}
