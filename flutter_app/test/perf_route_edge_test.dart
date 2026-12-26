// Performance/accuracy polish: route-finder + Assistant parser edges.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ybs_guide/data/data_repository.dart';
import 'package:ybs_guide/data/route_finder.dart';
import 'package:ybs_guide/models.dart';
import 'package:ybs_guide/state/app_state.dart';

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

BusRoute _route(String id, List<BusStop> stops, {String? operator}) => BusRoute(
  id: id,
  color: Colors.blue,
  operator: operator,
  stops: [for (final s in stops) s.nameMm],
  stopsDetailed: stops,
);

void main() {
  final a = _s(1, 'A', 16.800, 96.150);
  final b = _s(2, 'B', 16.810, 96.150);
  final c = _s(3, 'C', 16.820, 96.150);
  final d = _s(4, 'D', 16.830, 96.150);

  group('performBFS edges', () {
    test('same origin/destination returns no loop ride', () {
      final loop = _route('1', [a, b, c, a]);
      expect(performBFS('A', 'A', [loop], [a, b, c]), isEmpty);
      expect(performBFS('', 'B', [loop], [a, b, c]), isEmpty);
      expect(performBFS('A', '', [loop], [a, b, c]), isEmpty);
    });

    test('no route returns empty', () {
      final r = _route('1', [a, b]);
      expect(performBFS('A', 'D', [r], [a, b, c, d]), isEmpty);
      expect(performBFS('D', 'A', [r], [a, b, c, d]), isEmpty);
    });

    test('walking-only destination yields no ride-away-and-back plan', () {
      // B is ~200 m from A (walkable). The only bus boards at B, loops
      // to C and returns to B — that must not be offered as A->B.
      final nearB = _s(2, 'B', 16.8018, 96.150);
      final loop = _route('1', [nearB, c, nearB]);
      expect(performBFS('A', 'B', [loop], [a, nearB, c]), isEmpty);
    });

    test('direct bus still found when destination is also walkable', () {
      final nearB = _s(2, 'B', 16.8018, 96.150);
      final direct = _route('1', [a, nearB]);
      final plans = performBFS('A', 'B', [direct], [a, nearB]);
      expect(plans, isNotEmpty);
      expect(plans.first.steps.single.route.id, '1');
    });

    test('transfer plans never revisit an alighted stop', () {
      final r1 = _route('1', [a, b]);
      final r2 = _route('2', [b, a, c]); // B->A->C loop bait
      final r3 = _route('3', [b, d]);
      final plans = performBFS('A', 'D', [r1, r2, r3], [a, b, c, d]);
      expect(plans, isNotEmpty);
      for (final plan in plans) {
        final alighted = [for (final s in plan.steps) s.toStop];
        expect(alighted.toSet().length, alighted.length);
        expect(alighted, isNot(contains('A')));
      }
    });

    test('consecutive duplicate stop names make no zero-length leg', () {
      final dupB = _s(5, 'B', 16.810, 96.150);
      final r = _route('1', [a, b, dupB, c]);
      final plans = performBFS('A', 'C', [r], [a, b, c]);
      expect(plans.first.steps.single.fromStop, 'A');
      expect(plans.first.steps.single.toStop, 'C');
    });
  });

  group('ranking ties', () {
    test('fully tied plans order deterministically by route id', () {
      SearchResult plan(String id) {
        final step = PathStep(
          route: _route(id, [a, b]),
          fromStop: 'A',
          toStop: 'B',
        );
        return SearchResult(
          steps: [step],
          transferCount: 0,
          totalDistance: calculatePathDistance([step], [a, b]),
        );
      }

      final forward = buildAlternativePlans([plan('2'), plan('1')]);
      final reversed = buildAlternativePlans([plan('1'), plan('2')]);
      expect(forward.first.steps.first.route.id, '1');
      expect(reversed.first.steps.first.route.id, '1');
      expect(comparePlansByScore(plan('1'), plan('2')), isNegative);
      expect(comparePlansByScore(plan('2'), plan('1')), isPositive);
    });

    test('planStopCount uses shortest span on out-and-back route', () {
      final r = _route('1', [a, b, c, b, d]);
      expect(
        planStopCount([PathStep(route: r, fromStop: 'B', toStop: 'D')]),
        1,
      );
      expect(
        planStopCount([PathStep(route: r, fromStop: 'A', toStop: 'B')]),
        1,
      );
    });
  });

  group('Assistant parser edges', () {
    final names = ['မြေနီကုန်း', 'ဆူးလေ', 'လှည်းတန်း'];

    test('single origin not flipped by later ဘယ်ကို', () {
      final r = extractStopsFromText('မြေနီကုန်းကနေ ဘယ်ကိုသွားရမလဲ', names);
      expect(r?['start'], 'မြေနီကုန်း');
      expect(r?['end'], isNull);
    });

    test('bare destination with သွားချင်တယ်', () {
      final r = extractStopsFromText('ဆူးလေ သွားချင်တယ်', names);
      expect(r?['end'], 'ဆူးလေ');
      expect(r?['start'], isNull);
    });

    test('ကိုယ် is not the destination particle ကို', () {
      final r = extractStopsFromText(
        'လှည်းတန်းကနေ ဆူးလေ ကိုယ်တိုင်သွားမယ်',
        names,
      );
      expect(r?['start'], 'လှည်းတန်း');
      expect(r?['end'], 'ဆူးလေ');
    });

    test('particle-marked occurrence wins over earlier mention', () {
      final r = extractStopsFromText(
        'ဆူးလေ အနီးက မြေနီကုန်းကနေ ဆူးလေကို သွားချင်တယ်',
        names,
      );
      expect(r?['start'], 'မြေနီကုန်း');
      expect(r?['end'], 'ဆူးလေ');
    });

    test('empty text / duplicate-heavy name list', () {
      expect(extractStopsFromText('   ', names), isNull);
      final dupes = [...names, ...names, ''];
      final r = extractStopsFromText('မြေနီကုန်းကနေ ဆူးလေကို', dupes);
      expect(r?['start'], 'မြေနီကုန်း');
      expect(r?['end'], 'ဆူးလေ');
    });
  });

  group('stop search / resolve', () {
    test('resolveStopName exact, contained, suffix, fuzzy', () {
      final names = ['မြေနီကုန်း', 'ဆူးလေ', 'လှည်းတန်း'];
      expect(resolveStopName('မြေနီ ကုန်း', names), 'မြေနီကုန်း');
      expect(resolveStopName('မြေနီကုန်းမှတ်တိုင်', names), 'မြေနီကုန်း');
      expect(resolveStopName('မြေနီကုံး', names), 'မြေနီကုန်း');
      expect(resolveStopName('မသိသောနေရာ', names), isNull);
      expect(resolveStopName('', names), isNull);
    });

    test('searchStopOptions prefix before contains, limit honoured', () {
      final options = [
        const StopOption(raw: 'မြေနီကုန်း', display: 'မြေနီကုန်း [စမ်း]'),
        const StopOption(raw: 'ကုန်းလမ်း', display: 'ကုန်းလမ်း'),
        const StopOption(raw: 'ဆူးလေ', display: 'ဆူးလေ'),
      ];
      final hits = searchStopOptions('ကုန်း', options);
      expect(hits.first.raw, 'ကုန်းလမ်း');
      expect(hits.length, 2);
      expect(searchStopOptions('ကုန်း', options, limit: 1).length, 1);
      expect(searchStopOptions('', options), isEmpty);
      expect(searchStopOptions('ကုန်း', options, limit: 0), isEmpty);
    });

    test('searchStopOptions fuzzy fallback for near-miss spelling', () {
      final options = [
        const StopOption(raw: 'မြေနီကုန်း', display: 'မြေနီကုန်း'),
        const StopOption(raw: 'ဆူးလေ', display: 'ဆူးလေ'),
      ];
      final hits = searchStopOptions('မြေနီကုံး', options);
      expect(hits.map((o) => o.raw), contains('မြေနီကုန်း'));
    });
  });

  group('line query + routes filter', () {
    final routes = [
      _route('89 (Min Nanda Rd.)', [a, b]),
      _route('89 (Myin Taw Thar Rd.)', [a, c]),
      _route('41', [a, d], operator: 'YRTC'),
      _route('30', [b, c]),
    ];

    test('routesForLineQuery leading zeros and Burmese digits', () {
      expect(routesForLineQuery('89', routes).length, 2);
      expect(routesForLineQuery('089', routes).length, 2);
      expect(routesForLineQuery('၀၈၉', routes).length, 2);
      expect(routesForLineQuery('YBS 41', routes).single.id, '41');
      expect(routesForLineQuery('ဆူးလေ', routes), isEmpty);
      expect(routesForLineQuery('', routes), isEmpty);
    });

    test('filterRoutesForQuery favorites first, then line number', () {
      final all = filterRoutesForQuery(routes, [a, b, c, d], '', {'41'});
      expect(all.first.id, '41');
      expect(all.skip(1).map((r) => r.id), [
        '30',
        '89 (Min Nanda Rd.)',
        '89 (Myin Taw Thar Rd.)',
      ]);
      expect(
        filterRoutesForQuery(routes, [a, b, c, d], 'yrtc', {}).single.id,
        '41',
      );
      expect(filterRoutesForQuery(routes, [a, b, c, d], 'zzz', {}), isEmpty);
    });
  });

  group('distance', () {
    test('antipodal and identical points are finite', () {
      expect(getDistance(0, 0, 0, 180).isFinite, isTrue);
      expect(getDistance(16.8, 96.15, 16.8, 96.15), 0);
    });
  });

  group('AppState / repository edges', () {
    tearDown(() {
      DataRepository.instance.routes = [];
      DataRepository.instance.stops = [];
    });

    test('routesForStop index + limit', () {
      DataRepository.instance.routes = [
        _route('1', [a, b]),
        _route('2', [b, c]),
        _route('3', [c, d]),
      ];
      final state = AppState();
      expect(state.routesForStop('B').map((r) => r.id), ['1', '2']);
      expect(state.routesForStop('B', limit: 1).single.id, '1');
      expect(state.routesForStop('ZZZ'), isEmpty);
    });

    test('pending search: no notify when nothing pending', () {
      final state = AppState();
      var notifications = 0;
      state.addListener(() => notifications++);
      expect(state.getPendingSearchAndClear(), (null, null));
      expect(notifications, 0);
      state.setPendingSearch('A', 'B');
      state.setPendingSearch('A', 'B'); // duplicate: no extra notify
      expect(notifications, 1);
      expect(state.getPendingSearchAndClear(), ('A', 'B'));
      expect(notifications, 2);
    });

    test('findDirectRoutes same endpoint and detailed-less route', () async {
      DataRepository.instance.routes = [
        const BusRoute(
          id: '9',
          color: Colors.blue,
          stops: ['A', 'B', 'A'],
          stopsDetailed: [],
        ),
      ];
      DataRepository.instance.stops = [a, b];
      final repo = DataRepository.instance;
      expect(await repo.findDirectRoutes('A', 'A'), isEmpty);
      expect((await repo.findDirectRoutes('A', 'B')).single.id, '9');
      expect(await repo.findDirectRoutes('B', 'C'), isEmpty);
    });
  });
}
