import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:ybs_guide/pages/assistant_page.dart';
import 'package:ybs_guide/pages/favorites_page.dart';
import 'package:ybs_guide/pages/find_route_page.dart';
import 'package:ybs_guide/pages/home_page.dart';
import 'package:ybs_guide/pages/routes_page.dart';
import 'package:ybs_guide/state/app_state.dart';
import 'package:ybs_guide/theme.dart';

/// v3.7.0 overflow check: every tab page at a narrow phone size with
/// enlarged text must lay out without RenderFlex overflow errors.
void main() {
  final pages = <String, Widget>{
    'home': const HomePage(),
    'assistant': const AssistantPage(),
    'lines': const RoutesPage(),
    'find': const FindRoutePage(),
    'favorites': const FavoritesPage(),
  };
  for (final entry in pages.entries) {
    testWidgets('${entry.key} fits 360x640 at textScale 1.3', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider(
          create: (_) => AppState(),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(360, 640),
                textScaler: TextScaler.linear(1.3),
              ),
              child: Scaffold(body: entry.value),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: entry.key);
    });
  }
}
