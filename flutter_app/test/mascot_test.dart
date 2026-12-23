import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ybs_guide/widgets/mascot.dart';

List<String> _imageAssets(WidgetTester tester) => tester
    .widgetList<Image>(find.byType(Image))
    .map((image) => (image.image as AssetImage).assetName)
    .toList();

void main() {
  testWidgets('Animated wave mascot renders base + arm layers and taps', (
    WidgetTester tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Mascot(
              pose: MascotPose.wave,
              size: 120,
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(Mascot), findsOneWidget);
    // Character-part motion: body layer + separate waving-arm layer.
    expect(_imageAssets(tester), [
      'assets/mascot/wave-base.png',
      'assets/mascot/wave-arm.png',
    ]);
    // Blink eyelids are painted over the eyes.
    expect(
      find.descendant(
        of: find.byType(Mascot),
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('မောင်ဝါ ကားလေး'), findsOneWidget);

    await tester.tap(find.byType(Mascot));
    await tester.pump();
    expect(taps, 1);

    // Fixed pumps only: idle/blink/arm animations repeat forever, so
    // pumpAndSettle would hang. Advance past one blink cycle instead.
    await tester.pump(const Duration(milliseconds: 2900));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(Mascot), findsOneWidget);
  });

  testWidgets('Static mascot is a single still image, tap still fires', (
    WidgetTester tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Mascot(
              pose: MascotPose.wave,
              size: 120,
              animated: false,
              onTap: () => taps++,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(_imageAssets(tester), ['assets/mascot/wave.png']);
    expect(
      find.descendant(
        of: find.byType(Mascot),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );

    await tester.tap(find.byType(Mascot));
    await tester.pump();
    expect(taps, 1);
  });

  testWidgets('Sleepy pose never blinks; speaking mascot still renders', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Mascot(pose: MascotPose.sleepy, size: 100),
              Mascot(pose: MascotPose.assistant, size: 100, speaking: true),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(_imageAssets(tester), [
      'assets/mascot/sleepy.png',
      'assets/mascot/assistant.png',
    ]);
    // Only the assistant pose gets a blink painter.
    expect(
      find.descendant(
        of: find.byType(Mascot).last,
        matching: find.byType(CustomPaint),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(Mascot).first,
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
  });

  testWidgets('MascotBubble shows mascot and Burmese speech text', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: MascotBubble(
            pose: MascotPose.guide,
            text: 'မင်္ဂလာပါ! ကျွန်တော် မောင်ဝါပါ။',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(Mascot), findsOneWidget);
    expect(find.text('မင်္ဂလာပါ! ကျွန်တော် မောင်ဝါပါ။'), findsOneWidget);
  });

  test('Every mascot pose points at a bundled asset path', () {
    for (final pose in MascotPose.values) {
      expect(pose.asset, startsWith('assets/mascot/'));
      expect(pose.asset, endsWith('.png'));
      expect(pose.aspect, greaterThan(0));
      expect(pose.aspect, lessThan(1));
    }
  });
}
