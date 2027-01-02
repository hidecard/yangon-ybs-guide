import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ybs_guide/widgets/mascot.dart';

Widget _host({bool disableAnimations = false, String pose = MascotPose.wave}) {
  return MaterialApp(
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: disableAnimations),
      child: Scaffold(
        body: Center(child: Mascot(pose: pose, size: 96)),
      ),
    ),
  );
}

Offset _mascotCenter(WidgetTester tester) =>
    tester.getCenter(find.byKey(const ValueKey('mascot-tap')));

void main() {
  test('all 18 preview poses are named', () {
    expect(MascotPose.all.length, 18);
    expect(MascotPose.all.toSet().length, 18);
  });

  testWidgets('mascot idles visibly (bob moves it)', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 100));
    final a = tester.getTopLeft(find.byType(Image));
    await tester.pump(const Duration(milliseconds: 650));
    final b = tester.getTopLeft(find.byType(Image));
    // Bob amplitude is ±6.5% of 96dp ≈ ±6.2dp, so a quarter period
    // apart the image must have moved several dp vertically.
    expect((a.dy - b.dy).abs(), greaterThan(3));
    expect(find.byKey(const ValueKey('mascot-image-wave')), findsOneWidget);
  });

  testWidgets('tap jumps and swaps pose, tap again swaps back', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('mascot-tap')));
    await tester.pump(const Duration(milliseconds: 130));
    expect(
      find.byKey(const ValueKey('mascot-image-celebrate')),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.byKey(const ValueKey('mascot-tap')));
    await tester.pump(const Duration(milliseconds: 130));
    expect(find.byKey(const ValueKey('mascot-image-wave')), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('disableAnimations: no idle motion, tap still swaps', (
    tester,
  ) async {
    await tester.pumpWidget(_host(disableAnimations: true));
    await tester.pump(const Duration(milliseconds: 100));
    final a = tester.getTopLeft(find.byType(Image));
    await tester.pump(const Duration(milliseconds: 900));
    final b = tester.getTopLeft(find.byType(Image));
    expect(a, b);
    await tester.tap(find.byKey(const ValueKey('mascot-tap')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('mascot-image-celebrate')),
      findsOneWidget,
    );
    expect(_mascotCenter(tester), isNotNull);
  });

  testWidgets('small mascot still has a 48dp tap target', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(child: Mascot(pose: MascotPose.assistant, size: 40)),
        ),
      ),
    );
    final size = tester.getSize(find.byKey(const ValueKey('mascot-tap')));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });
}
