import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ybs_guide/widgets/mascot.dart';

List<String> _imageAssets(WidgetTester tester) => tester
    .widgetList<Image>(find.byType(Image))
    .map((image) => (image.image as AssetImage).assetName)
    .toList();

void main() {
  testWidgets('Animated wave mascot renders one whole 3D image and taps', (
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
    // One padded 3D pose, shown whole: no layers, no painted overlay.
    expect(_imageAssets(tester), ['assets/mascot/wave.png']);
    expect(tester.widget<Image>(find.byType(Image)).fit, BoxFit.contain);
    expect(
      find.descendant(
        of: find.byType(Mascot),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
    expect(find.bySemanticsLabel('မောင်ဝါ ကားလေး'), findsOneWidget);

    // Idle motion is visibly moving by itself: the transform offset
    // changes between frames without any tap.
    String idleOffset() => tester
        .widget<Transform>(
          find
              .descendant(
                of: find.byType(Mascot),
                matching: find.byType(Transform),
              )
              .first,
        )
        .transform
        .getTranslation()
        .toString();
    final before = idleOffset();
    await tester.pump(const Duration(milliseconds: 450));
    expect(idleOffset(), isNot(before));

    await tester.tap(find.byType(Mascot));
    await tester.pump();
    expect(taps, 1);
    // Tap swaps wave -> celebrate reaction pose with sparkles.
    expect(_imageAssets(tester), ['assets/mascot/celebrate.png']);
    expect(find.byIcon(Icons.favorite_rounded), findsWidgets);

    // After ~1.2 s it returns to the original pose. Fixed pumps
    // only: the idle animation repeats forever, so pumpAndSettle
    // would hang.
    await tester.pump(const Duration(milliseconds: 1300));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_imageAssets(tester), ['assets/mascot/wave.png']);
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
    // Motion off: no reaction-pose swap.
    expect(_imageAssets(tester), ['assets/mascot/wave.png']);
  });

  testWidgets('Sleepy and speaking mascots render as single images', (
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
    // No painted overlay on any pose.
    expect(
      find.descendant(
        of: find.byType(Mascot),
        matching: find.byType(CustomPaint),
      ),
      findsNothing,
    );
    for (final image in tester.widgetList<Image>(find.byType(Image))) {
      expect(image.fit, BoxFit.contain);
    }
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
    expect(MascotPose.values.length, 18);
    for (final pose in MascotPose.values) {
      expect(pose.asset, startsWith('assets/mascot/'));
      expect(pose.asset, endsWith('.png'));
      expect(pose.aspect, greaterThan(0));
      // Padded 3D poses are roughly square; none is a thin crop.
      expect(pose.aspect, greaterThan(0.7));
      expect(pose.aspect, lessThan(1.2));
    }
  });
}
