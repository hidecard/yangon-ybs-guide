// Tests for the P0/P1/P2 parsing-hardening fixes.
//
// NOTE: written without a Flutter SDK available in the audit environment,
// so these have NOT been run yet — run `flutter test` on a Flutter machine.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ybs_guide/data/route_finder.dart';
import 'package:ybs_guide/models.dart';
import 'package:ybs_guide/services/api_service.dart';
import 'package:ybs_guide/services/local_store.dart';

BusRoute _route(String id, List<String> stops) => BusRoute(
  id: id,
  color: Colors.blue,
  stops: stops,
  stopsDetailed: const [],
);

void main() {
  group('BusStop/BusRoute null-safety (P0 fix)', () {
    test('BusStop.fromJson tolerates missing and mistyped fields', () {
      final s = BusStop.fromJson({'id': 'x', 'lat': null});
      expect(s.id, 0);
      expect(s.lat, 0.0);
      expect(s.nameMm, '');
    });

    test('BusRoute.fromJson skips malformed detailed stops', () {
      final r = BusRoute.fromJson({
        'id': 7,
        'stops': ['A', 42, ''],
        'stops_detailed': [
          {'id': 1, 'lat': 16.8, 'lng': 96.1},
          'not-a-map',
          42,
        ],
      });
      expect(r.id, '7');
      expect(r.stops, ['A', '42']);
      expect(r.stopsDetailed.length, 1);
    });
  });

  group('PathStep/FavoriteTrip null-safety (P2 R7)', () {
    test('PathStep.fromJson tolerates a missing route', () {
      final step = PathStep.fromJson({'from_stop': 'A'});
      expect(step.fromStop, 'A');
      expect(step.toStop, '');
      expect(step.route.id, '');
    });

    test('FavoriteTrip.fromJson skips malformed steps', () {
      final fav = FavoriteTrip.fromJson({
        'id': 9,
        'steps': [
          {'from_stop': 'A', 'to_stop': 'B'},
          'junk',
        ],
        'created_at': 'not-a-number',
      });
      expect(fav.id, '9');
      expect(fav.steps.length, 1);
      expect(fav.createdAt, 0);
    });
  });

  group('TripHistoryItem null-safety (P2 R8)', () {
    test('fromJson tolerates missing fields', () {
      final item = TripHistoryItem.fromJson({'label': 5});
      expect(item.id, '');
      expect(item.label, '5');
      expect(item.timestamp, 0);
      expect(item.subtitle, isNull);
    });
  });

  group('BusUpdate numeric-string fields (P1 R4)', () {
    test('numeric stop/note/userId do not throw', () {
      final u = BusUpdate.fromJson({
        'routeId': 36,
        'stop': 123,
        'note': 4.5,
        'userId': 999,
        'type': 'started',
      });
      expect(u.routeId, '36');
      expect(u.stop, '123');
      expect(u.userId, '999');
    });
  });

  group('performBFS (P2 R10)', () {
    final routes = [
      _route('1', ['A', 'B', 'C']),
      _route('2', ['C', 'D', 'E']),
      _route('3', ['E', 'F', 'G']),
      _route('4', ['G', 'H', 'I']),
    ];

    test('direct route still found', () {
      final results = performBFS('A', 'C', routes, const []);
      expect(results, isNotEmpty);
      expect(results.first.transferCount, 0);
      expect(results.first.steps.single.route.id, '1');
    });

    test('one-transfer route still found', () {
      final results = performBFS('A', 'E', routes, const []);
      expect(results, isNotEmpty);
      expect(results.first.transferCount, 1);
    });

    test('three-transfer route now found (maxTransfers raised to 4)', () {
      final results = performBFS('A', 'I', routes, const []);
      expect(results, isNotEmpty);
      expect(results.first.transferCount, 3);
    });

    test('no route returns empty', () {
      expect(performBFS('A', 'ZZZ', routes, const []), isEmpty);
    });
  });
}
