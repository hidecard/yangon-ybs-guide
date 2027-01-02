// v3.7.2 phone-screenshot regressions: grey map tiles, clipped /
// overlapping stop labels, diagonal polyline across the map, garbled
// route-detail stats row, and incorrect stop search. Real stop
// names/coords from the bundled data (tools/routes_src).
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:ybs_guide/config.dart';
import 'package:ybs_guide/data/route_finder.dart';
import 'package:ybs_guide/models.dart';
import 'package:ybs_guide/pages/route_detail_page.dart';
import 'package:ybs_guide/state/app_state.dart';
import 'package:ybs_guide/theme.dart';
import 'package:ybs_guide/widgets/osm_map.dart';

BusStop _s(
  int id,
  String nameMm,
  String nameEn,
  String road,
  String township,
  double lat,
  double lng,
) => BusStop(
  id: id,
  lat: lat,
  lng: lng,
  nameEn: nameEn,
  nameMm: nameMm,
  roadEn: road,
  roadMm: road,
  townshipEn: township,
  townshipMm: township,
);

// Real bundled stops.
final _hleguZay = _s(
  1,
  'လှည်းကူးဈေး',
  'Hlegu Zay',
  'No. 1 Main Road',
  'Hlegu',
  17.096831,
  96.219037,
);
final _sinMinZay = _s(
  2,
  'ဆင်မင်းဈေး',
  'Sin Min Zay',
  'Lower Kyee Myin Daing Road',
  'Ahlone',
  16.790543,
  96.127962,
);
final _yoneShaeNorthDagon = _s(
  3,
  'ရုံးရှေ့',
  'Yone Shae',
  'Dagon University',
  'North Dagon',
  16.91497,
  96.210558,
);
final _yoneShaeShwePyithar = _s(
  4,
  'ရုံးရှေ့',
  'Yone Shae',
  'Hlawga Road',
  'Shwe Pyithar',
  16.872617,
  96.256527,
);
final _stop35 = _s(
  5,
  '၃၅',
  '35',
  'Dagon University',
  'North Dagon',
  16.912669,
  96.215129,
);
final _hledan = _s(
  6,
  'လှည်းတန်း',
  'Hledan',
  'Yangon-Insein Road',
  'Kamayut',
  16.828039,
  96.130264,
);
final _zawana = _s(
  7,
  'ဇဝန',
  'Zawana',
  'Lay Daung Kan Road',
  'Thingangyun',
  16.827762,
  96.187952,
);

void main() {
  group('stop search ranking (user: မှတ်တိုင်ရှာတာ မမှန်ပါ)', () {
    final options = buildDisambiguatedStops([
      _hleguZay,
      _sinMinZay,
      _yoneShaeNorthDagon,
      _yoneShaeShwePyithar,
      _stop35,
      _hledan,
      _zawana,
    ]);

    test('partial Burmese prefix finds the market stops first', () {
      final hits = searchStopOptions('လှည်းကူး', options);
      expect(hits.first.raw, 'လှည်းကူးဈေး');
      final market = searchStopOptions('ဆင်မင်း', options);
      expect(market.first.raw, 'ဆင်မင်းဈေး');
    });

    test('spaced / ZWSP / စျေး-spelling queries still match', () {
      expect(
        searchStopOptions('လှည်းကူး ဈေး', options).first.raw,
        'လှည်းကူးဈေး',
      );
      expect(
        searchStopOptions('ဆင်မင်း\u200Bစျေး', options).first.raw,
        'ဆင်မင်းဈေး',
      );
      expect(
        searchStopOptions('ရုံးရှေ့ မှတ်တိုင်', options).first.raw,
        'ရုံးရှေ့',
      );
    });

    test('exact name beats longer contains; prefix beats contains', () {
      final opts = buildDisambiguatedStops([
        _s(10, 'ဈေးကွက်', 'Zay Kwat', '', '', 16.80, 96.15),
        _s(11, 'ဆင်မင်းဈေး', 'Sin Min Zay', '', '', 16.81, 96.15),
        _s(12, 'ဈေး', 'Zay', '', '', 16.82, 96.15),
      ]);
      // Exact 'ဈေး' first, then prefix 'ဈေးကွက်', then contains.
      expect(searchStopOptions('ဈေး', opts).map((o) => o.raw).toList(), [
        'ဈေး',
        'ဈေးကွက်',
        'ဆင်မင်းဈေး',
      ]);
    });

    test('English name, road and township are searchable', () {
      expect(searchStopOptions('hlegu zay', options).first.raw, 'လှည်းကူးဈေး');
      expect(
        searchStopOptions('zay', options).map((o) => o.raw),
        containsAll(['လှည်းကူးဈေး', 'ဆင်မင်းဈေး']),
      );
      expect(searchStopOptions('ahlone', options).first.raw, 'ဆင်မင်းဈေး');
      expect(
        searchStopOptions('hlawga', options).first.township,
        'Shwe Pyithar',
      );
    });

    test('Latin digits find Burmese-digit stop and vice versa', () {
      expect(searchStopOptions('35', options).first.raw, '၃၅');
      expect(searchStopOptions('၃၅', options).first.raw, '၃၅');
    });

    test('same-name stops both shown with township; nearest first', () {
      final hits = searchStopOptions('ရုံးရှေ့', options);
      expect(hits.length, 2);
      expect(hits.map((o) => o.township).toSet(), {
        'North Dagon',
        'Shwe Pyithar',
      });
      // Standing in North Dagon: that ရုံးရှေ့ ranks first.
      final near = searchStopOptions(
        'ရုံးရှေ့',
        options,
        nearLat: 16.915,
        nearLng: 96.211,
      );
      expect(near.first.township, 'North Dagon');
      final nearOther = searchStopOptions(
        'ရုံးရှေ့',
        options,
        nearLat: 16.873,
        nearLng: 96.257,
      );
      expect(nearOther.first.township, 'Shwe Pyithar');
    });

    test('same-name kerbs within 350 m dedupe to one option', () {
      final kerb = _s(
        20,
        'ဆင်မင်းဈေး',
        'Sin Min Zay',
        'Other Road',
        'Ahlone',
        16.7915,
        96.1285,
      ); // ~110 m away
      final opts = buildDisambiguatedStops([_sinMinZay, kerb]);
      expect(opts.length, 1);
    });

    test('resolveStopName prefers prefix over earlier contains', () {
      expect(resolveStopName('ဈေး', ['ဆင်မင်းဈေး', 'ဈေးကွက်']), 'ဈေးကွက်');
      expect(resolveStopName('လှည်းကူး စျေး', ['လှည်းကူးဈေး']), 'လှည်းကူးဈေး');
    });

    test('routes-tab search: any stop, spaced query, tiers', () {
      BusRoute route(String id, List<BusStop> stops) => BusRoute(
        id: id,
        color: Colors.green,
        stops: [for (final s in stops) s.nameMm],
        stopsDetailed: stops,
      );
      final routes = [
        route('30', [_yoneShaeNorthDagon, _hledan, _zawana]),
        route('1', [_hleguZay, _hledan, _zawana]),
      ];
      final stops = [_hleguZay, _yoneShaeNorthDagon, _hledan, _zawana];
      // လှည်းတန်း is a middle stop on both routes: both found.
      expect(filterRoutesForQuery(routes, stops, 'လှည်းတန်း', {}).length, 2);
      // Spaced query matches the end stop of route 1 only, tier 1.
      expect(
        filterRoutesForQuery(
          routes,
          stops,
          'လှည်း ကူးဈေး',
          {},
        ).map((r) => r.id),
        ['1'],
      );
      expect(
        filterRoutesForQuery(routes, stops, 'hlegu', {}).map((r) => r.id),
        ['1'],
      );
    });
  });

  group('map geometry (diagonal line / clipped labels)', () {
    test('polyline splits on large gap, never closes last->first', () {
      // YBS 30 shape: terminus far south, then a return-leg stop
      // back near the start appended by name-dedupe.
      final points = [
        const LatLng(16.91497, 96.210558), // ရုံးရှေ့
        const LatLng(16.860, 96.180),
        const LatLng(16.780298, 96.134971), // သခင်မြပန်းခြံ area
        const LatLng(16.912669, 96.215129), // ၃၅ (17 km jump)
      ];
      final segments = routePolylineSegments(points, maxGapKm: 4);
      // First three are >4 km apart too in this coarse fixture, so
      // assert the invariant instead: no segment contains a jump.
      const distance = Distance();
      for (final segment in segments) {
        for (var i = 1; i < segment.length; i++) {
          expect(
            distance.as(LengthUnit.Kilometer, segment[i - 1], segment[i]),
            lessThanOrEqualTo(4),
          );
        }
      }
      final dense = routePolylineSegments([
        const LatLng(16.90, 96.20),
        const LatLng(16.89, 96.19),
        const LatLng(16.88, 96.18),
        const LatLng(16.78, 96.13), // >4 km jump
        const LatLng(16.77, 96.12),
      ]);
      expect(dense.length, 2);
      expect(dense.first.length, 3);
      expect(dense.last.length, 2);
    });

    test('turnaround terminus is farthest from start, not last unique', () {
      final raw = [
        const LatLng(16.91497, 96.210558), // ရုံးရှေ့ start
        const LatLng(16.860, 96.180),
        const LatLng(16.780298, 96.134971), // terminus area
        const LatLng(16.860, 96.180),
        const LatLng(16.912669, 96.215129), // ၃၅ return leg
      ];
      expect(turnaroundIndex(raw), 2);
    });

    test('label placement flips at edges and hides collisions', () {
      final bounds = LatLngBounds.fromPoints([
        const LatLng(16.78, 96.12),
        const LatLng(16.92, 96.22),
      ]);
      final points = [
        const LatLng(16.85, 96.215), // east edge -> label left
        const LatLng(16.85, 96.125), // west edge -> label right
        const LatLng(16.915, 96.17), // north edge -> label below
        const LatLng(16.8505, 96.1705), // priority centre
        const LatLng(16.851, 96.171), // collides with priority
      ];
      final placed = mapLabelPlacements(
        points: points,
        labelled: {0, 1, 2, 3, 4},
        bounds: bounds,
        priority: {3},
      );
      expect(placed[0], LabelSide.left);
      expect(placed[1], LabelSide.right);
      expect(placed[2], LabelSide.below);
      expect(placed[3], isNotNull);
      expect(placed.containsKey(4), isFalse); // hidden, dot only
    });

    test('mapLabelIndices honours explicit ends (terminus index)', () {
      final labelled = mapLabelIndices(count: 61, zoom: 12, ends: {0, 57});
      expect(labelled, {0, 57}); // not 60 (၃၅)
    });

    test('tile sources are the verified non-grey hosts', () {
      expect(AppConfig.osmTileUrl, contains('tile.openstreetmap.de'));
      expect(AppConfig.osmFallbackTileUrl, contains('arcgisonline.com'));
      expect(AppConfig.osmFallbackTileUrl, contains('{z}/{y}/{x}'));
      expect(AppConfig.appVersion, '3.7.3');
    });
  });

  group('route detail page at 390x844', () {
    testWidgets('stats row readable, map fits route, tiles configured', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // YBS 30-like out-and-back: start ရုံးရှေ့, terminus far south,
      // return leg ending at ၃၅ near the start.
      final stops = [
        _yoneShaeNorthDagon,
        _s(30, 'လှည်းတန်း', 'Hledan', '', '', 16.828039, 96.130264),
        _s(
          31,
          'သခင်မြပန်းခြံ',
          'Thakhin Mya Pan Cha',
          '',
          '',
          16.780298,
          96.134971,
        ),
        _s(32, 'လှည်းတန်း', 'Hledan', '', '', 16.828039, 96.130264),
        _stop35,
      ];
      final route = BusRoute(
        id: '30',
        color: AppColors.brand,
        lineName: '(၃၀) ဒဂုံတက္ကသိုလ် - သခင်မြပန်းခြံ',
        stops: [for (final s in stops) s.nameMm],
        stopsDetailed: stops,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppState()..loading = false,
          child: MaterialApp(
            theme: AppTheme.light(),
            home: RouteDetailPage(route: route),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      // Stats: total (unique) + start + terminus, all visible.
      expect(find.text('စုစုပေါင်းမှတ်တိုင်'), findsOneWidget);
      expect(find.text('အစမှတ်တိုင်'), findsWidgets);
      expect(find.text('ဂိတ်ဆုံးမှတ်တိုင်'), findsWidgets);
      expect(find.text('သခင်မြပန်းခြံ'), findsWidgets);
      // Tile layer carries primary + fallback (no grey-only map).
      final tileLayer = tester.widget<TileLayer>(find.byType(TileLayer));
      expect(tileLayer.urlTemplate, AppConfig.osmTileUrl);
      expect(tileLayer.fallbackUrl, AppConfig.osmFallbackTileUrl);
      expect(find.textContaining('OpenStreetMap'), findsOneWidget);
    });
  });
}
