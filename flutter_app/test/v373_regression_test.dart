// v3.7.3: user said "မရပါ" after v3.7.2 and asked to reference
// other YBS apps and fix everything in detail. Map tile rotation +
// offline schematic state, picker distance/lines/empty state, and
// real-data stop-search defects found by probing all 1,573 options
// (English-name ranking, Burmese township aliases, mile/airport/
// university landmarks, same-name line attribution).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ybs_guide/config.dart';
import 'package:ybs_guide/data/data_repository.dart';
import 'package:ybs_guide/data/route_finder.dart';
import 'package:ybs_guide/main.dart';
import 'package:ybs_guide/models.dart';
import 'package:ybs_guide/pages/assistant_page.dart';
import 'package:ybs_guide/pages/favorites_page.dart';
import 'package:ybs_guide/pages/find_route_page.dart';
import 'package:ybs_guide/pages/map_picker_page.dart';
import 'package:ybs_guide/pages/route_detail_page.dart';
import 'package:ybs_guide/pages/route_plan_detail_page.dart';
import 'package:ybs_guide/pages/settings_page.dart';
import 'package:ybs_guide/pages/stop_detail_page.dart';
import 'package:ybs_guide/pages/train_pages.dart';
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

void main() {
  group('tile rotation', () {
    test('five verified sources, no CARTO/Wikimedia placeholders', () {
      expect(AppConfig.tileSources.length, 5);
      final urls = AppConfig.tileSources.map((t) => t.urlTemplate).join(' ');
      expect(urls, contains('tile.openstreetmap.de'));
      expect(urls, contains('arcgisonline.com'));
      expect(urls, contains('tile.openstreetmap.fr/hot'));
      expect(urls, contains('tile.openstreetmap.org'));
      expect(urls, contains('tile.opentopomap.org'));
      expect(urls, isNot(contains('cartocdn')));
      expect(urls, isNot(contains('wikimedia')));
      expect(AppConfig.appVersion, '3.7.3');
    });

    test('pairs advance by two and exhaust to offline', () {
      expect(nextTilePairIndex(0, {0}, 5), 2);
      expect(nextTilePairIndex(2, {0, 2}, 5), 4);
      expect(nextTilePairIndex(4, {0, 2, 4}, 5), 1);
      expect(nextTilePairIndex(1, {0, 2, 4, 1}, 5), 3);
      expect(nextTilePairIndex(3, {0, 1, 2, 3, 4}, 5), isNull);
    });

    testWidgets('tile failure keeps route, labels, banner, retry', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 300);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final points = [
        const LatLng(16.91497, 96.210558),
        const LatLng(16.780298, 96.134971),
      ];
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: OsmMap(
              center: points.first,
              zoom: 12,
              fitPoints: points,
              simulateTileFailure: true,
              polylines: routePolylines(points, color: AppColors.brand),
              markers: [
                dotMarker(
                  points.first,
                  color: AppColors.emerald,
                  label: 'ရုံးရှေ့',
                  labelBold: true,
                ),
                dotMarker(
                  points.last,
                  color: AppColors.rose,
                  label: 'သခင်မြပန်းခြံ',
                  labelBold: true,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
      expect(find.textContaining('tiles မရပါ'), findsOneWidget);
      expect(find.text('ထပ်စမ်းမည်'), findsOneWidget);
      expect(find.text('ရုံးရှေ့'), findsOneWidget);
      expect(find.text('သခင်မြပန်းခြံ'), findsOneWidget);
      // Button zoom exists (pinch-only excludes some users).
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byIcon(Icons.remove), findsOneWidget);
    });
  });

  test('turnaround uses precise distance, not rounded km', () {
    // Real YBS 30 coords: ကွင်းကျောင်း 16.57 km and သစ်တော
    // 17.18 km from ရုံးရှေ့ both round to 17 km in latlong2;
    // the terminus must be သစ်တော (index 2).
    final points = [
      const LatLng(16.91497, 96.210558),
      const LatLng(16.791815, 96.122913),
      const LatLng(16.782216, 96.127914),
      const LatLng(16.77839, 96.135596),
    ];
    expect(turnaroundIndex(points), 2);
    expect(kmBetween(points[0], points[2]), closeTo(17.18, 0.05));
  });

  group('stop search real-data defects', () {
    final stops = [
      _s(
        1,
        'ရုပ်ရှင်ရုံ',
        'Yoke Shin Yone',
        'Sule Pagoda Road',
        'Pabedan',
        16.776,
        96.158,
      ),
      _s(
        2,
        'ဆူးလေမြို့တော်ခန်းမ',
        'Sule City Hall',
        'Sule Pagoda Road',
        'Kyauktada',
        16.774,
        96.159,
      ),
      _s(
        3,
        '(၁၀၆)',
        '106',
        'Kabar Aye Pagoda Road',
        'Mayangone',
        16.857,
        96.155,
      ),
      _s(
        4,
        'ကမ္ဘာအေးဘုရားလမ်း',
        'Kabar Aye Paya Lan',
        'Kabar Aye Pagoda Road',
        'Mayangone',
        16.857,
        96.156,
      ),
      _s(
        5,
        '(၁၀) မိုင်',
        'Sal Mile',
        'Dagon University',
        'North Dagon',
        16.913092,
        96.211567,
      ),
      _s(
        6,
        'ရုံးရှေ့',
        'Yone Shae',
        'Dagon University',
        'North Dagon',
        16.91497,
        96.210558,
      ),
      _s(
        7,
        'ရုံးရှေ့',
        'Yone Shae',
        'Hlawga Road',
        'Shwe Pyithar',
        16.872617,
        96.256527,
      ),
      _s(8, 'သုခ', 'Thukha', 'Insein Road', 'Hlaing', 16.838, 96.128),
      _s(
        9,
        'သမကုန်း',
        'Thama Kone',
        'Yangon-Pathein Road',
        'Hlaing Tharyar',
        16.86,
        96.09,
      ),
      _s(10, 'လေတပ်', 'Lay Tat', 'Pyay Road', 'Mingalardon', 16.90, 96.13),
      _s(11, 'ဒလတံတား', 'Dala Bridge', 'Dala', 'Dala', 16.76, 96.16),
    ];
    BusRoute route(String id, List<BusStop> detailed, {String? lineName}) =>
        BusRoute(
          id: id,
          color: Colors.green,
          lineName: lineName,
          stops: [for (final s in detailed) s.nameMm],
          stopsDetailed: detailed,
        );
    final options = buildDisambiguatedStops(
      stops,
      routes: [
        route('30', [stops[5], stops[4]]),
        route('41', [stops[6]]),
        route('Dala - Twante', [stops[10]]),
        route('train:ga-3', [stops[3]], lineName: 'ရထား ဂ-၃'),
      ],
    );

    test('English name prefix beats road word-start', () {
      expect(
        searchStopOptions('sule', options).first.raw,
        'ဆူးလေမြို့တော်ခန်းမ',
      );
      expect(
        searchStopOptions('kabar aye', options).first.raw,
        'ကမ္ဘာအေးဘုရားလမ်း',
      );
    });

    test('Burmese township query finds that township, not fuzzy garbage', () {
      final hits = searchStopOptions('လှိုင်', options);
      expect(hits.first.township, 'Hlaing');
      expect(hits.first.raw, isNot('ဆီဆိုင်'));
    });

    test('landmarks: 10 mile, Dagon University, airport honest empty', () {
      expect(searchStopOptions('10 mile', options).first.raw, '(၁၀) မိုင်');
      final uni = searchStopOptions('ဒဂုံတက္ကသိုလ်', options);
      expect(uni.map((o) => o.raw), contains('ရုံးရှေ့'));
      expect(searchStopOptions('လေဆိပ်', options), isEmpty);
      expect(searchStopOptions('airport', options), isEmpty);
      expect(searchStopOptions('xyzqq', options), isEmpty);
    });

    test('typo English finds Dala via context token fuzzy', () {
      final hits = searchStopOptions('dalla', options);
      expect(hits.map((o) => o.raw), contains('ဒလတံတား'));
    });

    test('lines are per-stop by proximity, labels preformatted', () {
      final yoneShae = options.where((o) => o.raw == 'ရုံးရှေ့').toList();
      expect(yoneShae.length, 2);
      final northDagon = yoneShae.firstWhere(
        (o) => o.township == 'North Dagon',
      );
      final shwePyithar = yoneShae.firstWhere(
        (o) => o.township == 'Shwe Pyithar',
      );
      expect(northDagon.lines, ['YBS 30']);
      expect(shwePyithar.lines, ['YBS 41']);
      final dala = options.firstWhere((o) => o.raw == 'ဒလတံတား');
      expect(dala.lines, ['Dala - Twante']); // never "YBS Dala - Twante"
      final kabarAye = options.firstWhere((o) => o.raw == 'ကမ္ဘာအေးဘုရားလမ်း');
      expect(kabarAye.lines, ['ရထား ဂ-၃']); // never raw train:ga-3
    });
  });

  group('picker and stop detail at phone sizes', () {
    setUp(() {
      DataRepository.instance.routes = [
        BusRoute(
          id: '30',
          color: AppColors.brand,
          stops: const ['ရုံးရှေ့', 'လှည်းတန်း'],
          stopsDetailed: [
            _s(
              1,
              'ရုံးရှေ့',
              'Yone Shae',
              'Dagon University',
              'North Dagon',
              16.91497,
              96.210558,
            ),
            _s(
              2,
              'လှည်းတန်း',
              'Hledan',
              'Yangon-Insein Road',
              'Kamayut',
              16.828039,
              96.130264,
            ),
          ],
        ),
      ];
      DataRepository.instance.stops =
          DataRepository.instance.routes.first.stopsDetailed;
    });
    tearDown(() {
      DataRepository.instance.routes = [];
      DataRepository.instance.stops = [];
    });

    for (final size in [const Size(390, 844), const Size(360, 640)]) {
      testWidgets('find route picker shows lines; empty explains ($size)', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ChangeNotifierProvider(
            create: (_) => AppState()..loading = false,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(body: FindRoutePage()),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        final fields = find.byType(TextField);
        await tester.enterText(fields.first, 'လှည်းတန်း');
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('YBS 30'), findsWidgets);
        await tester.enterText(fields.first, 'xyzqq');
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('မှတ်တိုင် မတွေ့ပါ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('stop detail has map and start/go actions ($size)', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ChangeNotifierProvider(
            create: (_) => AppState()..loading = false,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: StopDetailPage(stop: DataRepository.instance.stops.last),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
        expect(find.byType(OsmMap), findsOneWidget);
        expect(find.text('ဒီက စမည်'), findsOneWidget);
        expect(find.text('ဒီကို သွားမည်'), findsOneWidget);
        expect(find.text('YBS 30'), findsNothing); // badge shows raw id
        expect(find.text('30'), findsWidgets);
      });
    }
  });

  group('every page fits phone sizes, light and dark', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      final stops = [
        _s(
          1,
          'ရုံးရှေ့',
          'Yone Shae',
          'Dagon University',
          'North Dagon',
          16.91497,
          96.210558,
        ),
        _s(
          2,
          'လှည်းတန်း',
          'Hledan',
          'Yangon-Insein Road',
          'Kamayut',
          16.828039,
          96.130264,
        ),
        _s(
          3,
          'သခင်မြပန်းခြံ',
          'Thakhin Mya',
          'Kyee Myin Daing Kannar Road',
          'Ahlone',
          16.77839,
          96.135596,
        ),
      ];
      DataRepository.instance.routes = [
        BusRoute(
          id: '30',
          color: AppColors.brand,
          lineName: '(၃၀) ဒဂုံတက္ကသိုလ် - သခင်မြပန်းခြံ',
          operator: 'BDL',
          stops: [for (final stop in stops) stop.nameMm],
          stopsDetailed: stops,
        ),
      ];
      DataRepository.instance.stops = stops;
    });
    tearDown(() {
      DataRepository.instance.routes = [];
      DataRepository.instance.stops = [];
    });

    final pages = <String, Widget Function()>{
      'root': () => const RootShell(),
      'assistant': () => const Scaffold(body: AssistantPage()),
      'favorites': () => const Scaffold(body: FavoritesPage()),
      'settings': () => const SettingsPage(),
      'train-home': () => const Scaffold(body: TrainHomePage()),
      'train-routes': () => const TrainRoutesPage(standalone: true),
      'train-stations': () => const TrainStationsPage(standalone: true),
      'map-picker': () => MapPickerPage(
        stops: DataRepository.instance.stops,
        title: 'မြေပုံမှ ရွေးမည်',
      ),
      'route-detail': () =>
          RouteDetailPage(route: DataRepository.instance.routes.first),
      'route-plan': () => RoutePlanDetailPage(
        steps: [
          PathStep(
            route: DataRepository.instance.routes.first,
            fromStop: 'ရုံးရှေ့',
            toStop: 'သခင်မြပန်းခြံ',
          ),
        ],
      ),
    };

    for (final size in [const Size(390, 844), const Size(360, 640)]) {
      for (final dark in [false, true]) {
        for (final entry in pages.entries) {
          testWidgets('${entry.key} fits $size dark=$dark', (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);
            await tester.pumpWidget(
              ChangeNotifierProvider(
                create: (_) => AppState()..loading = false,
                child: MaterialApp(
                  // The app itself forces the light emerald theme;
                  // dark here proves layout survives a dark
                  // Material theme / system-dark surroundings.
                  theme: dark ? ThemeData.dark() : AppTheme.light(),
                  home: MediaQuery(
                    data: MediaQueryData(
                      size: size,
                      textScaler: TextScaler.linear(
                        size.width < 380 ? 1.3 : 1.0,
                      ),
                    ),
                    child: entry.value(),
                  ),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 500));
            expect(
              tester.takeException(),
              isNull,
              reason: '${entry.key} $size dark=$dark',
            );
          });
        }
      }
    }
  });
}
