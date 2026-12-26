import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ybs_guide/main.dart';
import 'package:ybs_guide/state/app_state.dart';
import 'package:ybs_guide/widgets/trip_bar.dart';
import 'package:ybs_guide/widgets/trip_overlay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bottom nav hides while the keyboard is open', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState()..loading = false;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: RootShell()),
      ),
    );
    await tester.pump();
    expect(find.text('ပင်မ'), findsOneWidget);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.reset);
    await tester.pump();
    // Nav pill (and trip bar) must not stack above the keyboard.
    expect(find.text('ပင်မ'), findsNothing);
    expect(find.byType(TripBar), findsNothing);
  });

  testWidgets('trip bar is a compact floating card, not a full-width slab', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'ybs_trip_state': json.encode({
        'active': true,
        'destination': 'ဆူးလေ',
        'routeLabel': 'YBS 36',
        'index': 0,
        'announced': -1,
        'distanceMeters': 1500,
        'stops': [
          {'name': 'လှည်းတန်း', 'lat': 16.82, 'lng': 96.13, 'kind': 'stop'},
          {'name': 'ဆူးလေ', 'lat': 16.77, 'lng': 96.16, 'kind': 'stop'},
        ],
      }),
    });
    final state = AppState()..loading = false;
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          home: Scaffold(body: Column(children: [TripBar()])),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('လှည်းတန်း'), findsOneWidget);
    // Distance uses km at/above 1 km, like the overlay.
    expect(find.textContaining('~1.5 km'), findsOneWidget);
    expect(find.text('ခရီးရပ်မယ်'), findsOneWidget);
    // Two-row card: well under the old ~110dp three-row bar.
    expect(tester.getSize(find.byType(TripBar)).height, lessThan(96));
  });

  testWidgets('overlay card fits its window height without overflow', (
    tester,
  ) async {
    expect(tripOverlayHeightDp, lessThan(118));
    await tester.pumpWidget(
      const MaterialApp(
        home: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: 400,
            height: tripOverlayHeightDp,
            child: TripOverlayWidget(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byIcon(Icons.close), findsOneWidget);
  });
}
