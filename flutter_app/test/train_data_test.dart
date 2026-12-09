// Train data-loading tests, split out of widget_test.dart: these are the
// only tests that await real asset loads (rootBundle), and keeping them in
// their own suite isolates them from the app-shell widget tests.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ybs_guide/data/train_repository.dart';
import 'package:ybs_guide/pages/train_pages.dart';

void main() {
  test('Train JSON loads routes, stations, and timetables', () async {
    await TrainDataRepository.instance.load();
    expect(TrainDataRepository.instance.routes, isNotEmpty);
    expect(TrainDataRepository.instance.stations, isNotEmpty);
    expect(
      TrainDataRepository.instance.routes.first.stationSchedules,
      isNotEmpty,
    );
    expect(
      TrainDataRepository.instance.stations.first.latitude,
      inInclusiveRange(-90, 90),
    );
  });

  testWidgets('Train detail uses current timetable marker only', (
    WidgetTester tester,
  ) async {
    await TrainDataRepository.instance.load();
    final route = TrainDataRepository.instance.routes.firstWhere(
      (item) => item.stationSchedules.length > 1,
    );
    await tester.pumpWidget(
      MaterialApp(home: TrainRouteDetailPage(route: route)),
    );
    await tester.pump();
    expect(find.text('LIVE TRAIN STATUS'), findsNothing);
    expect(find.textContaining('လက်ရှိအချိန်'), findsOneWidget);
    expect(find.byIcon(Icons.train), findsWidgets);
  });

  testWidgets('Station location stays on one readable coordinate line', (
    WidgetTester tester,
  ) async {
    await TrainDataRepository.instance.load();
    final station = TrainDataRepository.instance.stations.first;
    await tester.pumpWidget(
      MaterialApp(home: TrainStationDetailPage(station: station)),
    );
    await tester.pump();

    final coordinates =
        '${station.latitude.toStringAsFixed(6)}, ${station.longitude.toStringAsFixed(6)}';
    final coordinateText = tester.widget<Text>(find.text(coordinates));
    expect(coordinateText.maxLines, 1);
    expect(coordinateText.softWrap, isFalse);
    expect(find.text('တည်နေရာ'), findsOneWidget);
    expect(find.text('Maps'), findsOneWidget);
  });

}
