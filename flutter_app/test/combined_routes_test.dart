// Tests for Bus+Train combined routing (see lib/data/combined_routes.dart).
//
// NOTE: written without a Flutter SDK available in the audit environment,
// so these have NOT been run yet — run `flutter test` on a Flutter machine.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ybs_guide/data/combined_routes.dart';
import 'package:ybs_guide/data/route_finder.dart';
import 'package:ybs_guide/models.dart';
import 'package:ybs_guide/train_models.dart';

Map<String, dynamic> _schedule(
  String slug,
  String title,
  String time,
  String lat,
  String lng,
) => {
  'slug': slug,
  'title': title,
  'time': time,
  'latitude': lat,
  'longitude': lng,
};

Map<String, dynamic> _routeJson(
  String slug,
  String title,
  List<Map<String, dynamic>> schedules,
) => {
  'slug': slug,
  'title': title,
  'type': {'text': 'မြို့တွင်း', 'color': '8B5CF6'},
  'station_schedules': schedules,
};

TrainRoute _yangonRoute({String slug = 'za-9', String title = 'ဇ-၉'}) =>
    TrainRoute.fromJson(
      _routeJson(slug, title, [
        _schedule(
          's-a',
          'ရန်ကုန်ဘူတာကြီး',
          '05:30 AM',
          '16.781076',
          '96.161943',
        ),
        _schedule(
          's-b',
          'ပုဇွန်တောင်ဘူတာ',
          '05:35 AM',
          '16.786135',
          '96.174893',
        ),
        _schedule(
          's-c',
          'မလွှကုန်းဘူတာ',
          '05:40 AM',
          '16.802728',
          '96.181566',
        ),
      ]),
    );

TrainRoute _intercityRoute() => TrainRoute.fromJson(
  _routeJson('pyay-1', 'ပြည် ၁', [
    _schedule('s-a', 'ရန်ကုန်ဘူတာကြီး', '05:30 AM', '16.781076', '96.161943'),
    // Pyay: far outside the Yangon box.
    _schedule('s-p', 'ပြည်ဘူတာ', '01:30 PM', '18.824096', '95.215855'),
  ]),
);

void main() {
  group('Yangon train-route filter', () {
    test('keeps an all-Yangon route, excludes an intercity route', () {
      final yangon = _yangonRoute();
      final intercity = _intercityRoute();
      expect(isYangonTrainRoute(yangon), isTrue);
      expect(isYangonTrainRoute(intercity), isFalse);
      expect(
        yangonTrainRoutes([yangon, intercity]).map((r) => r.slug),
        ['za-9'],
      );
    });

    test('rejects a route with a station missing coordinates', () {
      final noCoords = TrainRoute.fromJson(
        _routeJson('xx-1', 'ဇ-၁', [
          _schedule('s-a', 'ရန်ကုန်ဘူတာကြီး', '05:30 AM', '', ''),
        ]),
      );
      expect(isYangonTrainRoute(noCoords), isFalse);
    });

    test('rejects a route with no stations at all', () {
      final empty = TrainRoute.fromJson(_routeJson('xx-2', 'ဇ-၂', []));
      expect(isYangonTrainRoute(empty), isFalse);
    });

    test('bundled data has exactly 23 all-Yangon routes', () {
      final file = File('assets/train/route_details.json.gz');
      final raw =
          json.decode(utf8.decode(gzip.decode(file.readAsBytesSync())))
              as List;
      final routes = raw
          .whereType<Map>()
          .map((m) => TrainRoute.fromJson(Map<String, dynamic>.from(m)))
          .toList();
      expect(routes.length, 74);
      expect(yangonTrainRoutes(routes).length, 23);
    });
  });

  group('trainRouteAsBusRoute', () {
    test('preserves station order, names and coordinates', () {
      final route = trainRouteAsBusRoute(_yangonRoute());
      expect(route.id, 'train:za-9');
      expect(route.lineName, 'ရထား ဇ-၉');
      expect(route.stops, [
        'ရန်ကုန်ဘူတာကြီး',
        'ပုဇွန်တောင်ဘူတာ',
        'မလွှကုန်းဘူတာ',
      ]);
      expect(route.stopsDetailed.length, 3);
      expect(route.stopsDetailed[1].nameMm, 'ပုဇွန်တောင်ဘူတာ');
      expect(route.stopsDetailed[1].lat, closeTo(16.786135, 1e-6));
      expect(route.stopsDetailed[1].lng, closeTo(96.174893, 1e-6));
      // Synthetic ids are unique negative ints.
      final ids = route.stopsDetailed.map((s) => s.id).toSet();
      expect(ids.length, 3);
      expect(ids.every((id) => id < 0), isTrue);
    });

    test('ids never collide across routes', () {
      final combined = combinedRoutesAndStops(
        const [],
        const [],
        [_yangonRoute(), _yangonRoute(slug: 'za-8', title: 'ဇ-၈')],
      );
      final ids = combined.stops.map((s) => s.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(ids.every((id) => id < 0), isTrue);
    });
  });

  group('trainLegMinutes', () {
    test('returns the real schedule difference', () {
      final route = _yangonRoute();
      expect(
        trainLegMinutes(route, 'ရန်ကုန်ဘူတာကြီး', 'ပုဇွန်တောင်ဘူတာ'),
        5,
      );
      expect(
        trainLegMinutes(route, 'ရန်ကုန်ဘူတာကြီး', 'မလွှကုန်းဘူတာ'),
        10,
      );
    });

    test('returns null for a reversed leg or an unparseable time', () {
      final route = _yangonRoute();
      expect(
        trainLegMinutes(route, 'ပုဇွန်တောင်ဘူတာ', 'ရန်ကုန်ဘူတာကြီး'),
        isNull,
      );
      expect(trainLegMinutes(route, 'ရန်ကုန်ဘူတာကြီး', 'မရှိသောဘူတာ'), isNull);
      final badTime = TrainRoute.fromJson(
        _routeJson('xx-3', 'ဇ-၃', [
          _schedule('s-a', 'ရန်ကုန်ဘူတာကြီး', 'soon', '16.781076', '96.161943'),
          _schedule('s-b', 'ပုဇွန်တောင်ဘူတာ', '05:35 AM', '16.786135', '96.174893'),
        ]),
      );
      expect(
        trainLegMinutes(badTime, 'ရန်ကုန်ဘူတာကြီး', 'ပုဇွန်တောင်ဘူတာ'),
        isNull,
      );
    });

    test('parseTrainTimeMinutes handles AM/PM and noon/midnight', () {
      expect(parseTrainTimeMinutes('12:00 AM'), 0);
      expect(parseTrainTimeMinutes('12:00 PM'), 12 * 60);
      expect(parseTrainTimeMinutes('07:05 AM'), 7 * 60 + 5);
      expect(parseTrainTimeMinutes('01:30 PM'), 13 * 60 + 30);
      expect(parseTrainTimeMinutes('not a time'), isNull);
      expect(parseTrainTimeMinutes('25:00 AM'), isNull);
    });
  });

  group('PathStep isTrain persistence', () {
    test('round-trips through toJson/fromJson', () {
      final step = PathStep(
        route: trainRouteAsBusRoute(_yangonRoute()),
        fromStop: 'ရန်ကုန်ဘူတာကြီး',
        toStop: 'ပုဇွန်တောင်ဘူတာ',
        isTrain: true,
      );
      final restored = PathStep.fromJson(
        Map<String, dynamic>.from(json.decode(json.encode(step.toJson()))),
      );
      expect(restored.isTrain, isTrue);
      expect(restored.route.id, 'train:za-9');
    });

    test('old saved trips without the field derive isTrain from the id', () {
      final step = PathStep(
        route: trainRouteAsBusRoute(_yangonRoute()),
        fromStop: 'ရန်ကုန်ဘူတာကြီး',
        toStop: 'ပုဇွန်တောင်ဘူတာ',
        isTrain: true,
      );
      final oldJson = Map<String, dynamic>.from(step.toJson())
        ..remove('is_train');
      final restored = PathStep.fromJson(oldJson);
      expect(restored.isTrain, isTrue);
      final busStep = PathStep(
        route: const BusRoute(
          id: '89',
          color: Colors.blue,
          stops: ['A', 'B'],
          stopsDetailed: [],
        ),
        fromStop: 'A',
        toStop: 'B',
      );
      expect(PathStep.fromJson(busStep.toJson()).isTrain, isFalse);
    });
  });

  group('combined BFS smoke test', () {
    test('finds a bus + train plan via a short walk to the station', () {
      const busStopA = BusStop(
        id: 1,
        lat: 16.8000,
        lng: 96.1500,
        nameEn: 'A',
        nameMm: 'A',
        roadEn: '',
        roadMm: '',
        townshipEn: '',
        townshipMm: '',
      );
      const busStopX = BusStop(
        id: 2,
        lat: 16.8100,
        lng: 96.1600,
        nameEn: 'X',
        nameMm: 'X',
        roadEn: '',
        roadMm: '',
        townshipEn: '',
        townshipMm: '',
      );
      const busRoute = BusRoute(
        id: '1',
        color: Colors.blue,
        stops: ['A', 'X'],
        stopsDetailed: [busStopA, busStopX],
      );
      // Train station S1 sits ~70 m from bus stop X; S2 is far away.
      final train = TrainRoute.fromJson(
        _routeJson('ga-9', 'ဂ-၉', [
          _schedule('st-1', 'S1 ဘူတာ', '05:30 AM', '16.8105', '96.1605'),
          _schedule('st-2', 'S2 ဘူတာ', '05:45 AM', '16.8500', '96.2000'),
        ]),
      );
      final combined = combinedRoutesAndStops(
        [busRoute],
        [busStopA, busStopX],
        [train],
      );
      expect(combined.routes.length, 2);
      expect(combined.routes.last.id, 'train:ga-9');

      final results = performBFS(
        'A',
        'S2 ဘူတာ',
        combined.routes,
        combined.stops,
      );
      expect(results, isNotEmpty);
      final plan = results.first;
      expect(plan.steps.length, 2);
      expect(plan.steps[0].route.id, '1');
      expect(plan.steps[0].isTrain, isFalse);
      expect(plan.steps[1].isTrain, isTrue);
      expect(plan.steps[1].route.id, 'train:ga-9');
      expect(plan.steps[1].fromStop, 'S1 ဘူတာ');
      expect(plan.steps[1].toStop, 'S2 ဘူတာ');
      // The rider walks from bus stop X to station S1 before boarding.
      expect(plan.steps[1].hasWalkLeg, isTrue);
      expect(plan.steps[1].walkFromStop, 'X');
      // ETA uses the real 15-minute scheduled train leg.
      expect(trainLegMinutes(train, 'S1 ဘူတာ', 'S2 ဘူတာ'), 15);
      expect(estimateTravelMinutes(plan), greaterThan(15));
    });

    test('bus-only search is unchanged when no train routes are given', () {
      const busStopA = BusStop(
        id: 1,
        lat: 16.8000,
        lng: 96.1500,
        nameEn: 'A',
        nameMm: 'A',
        roadEn: '',
        roadMm: '',
        townshipEn: '',
        townshipMm: '',
      );
      const busStopX = BusStop(
        id: 2,
        lat: 16.8100,
        lng: 96.1600,
        nameEn: 'X',
        nameMm: 'X',
        roadEn: '',
        roadMm: '',
        townshipEn: '',
        townshipMm: '',
      );
      const busRoute = BusRoute(
        id: '1',
        color: Colors.blue,
        stops: ['A', 'X'],
        stopsDetailed: [busStopA, busStopX],
      );
      final combined = combinedRoutesAndStops(
        [busRoute],
        [busStopA, busStopX],
        [_intercityRoute()],
      );
      expect(combined.routes.length, 1);
      final results = performBFS('A', 'X', combined.routes, combined.stops);
      expect(results.length, 1);
      expect(results.first.steps.length, 1);
      expect(results.first.steps.first.isTrain, isFalse);
    });
  });
}
