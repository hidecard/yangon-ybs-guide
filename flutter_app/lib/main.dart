import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'config.dart';
import 'l10n/app_strings.dart';
import 'state/app_state.dart';
import 'services/notify_service.dart';
import 'services/background_alert_service.dart';
import 'util/app_log.dart' show logError;
import 'theme.dart';
import 'pages/home_page.dart';
import 'pages/routes_page.dart';
import 'pages/find_route_page.dart';
import 'pages/assistant_page.dart';
import 'pages/favorites_page.dart';
import 'pages/settings_page.dart';
import 'pages/train_pages.dart';
import 'widgets/location_disclosure.dart';
import 'widgets/mascot.dart';
import 'widgets/trip_bar.dart';
import 'widgets/trip_overlay.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Show the UI first. Platform-service setup (notifications, TTS,
  // background service) is best-effort and must never gate the first
  // frame: on some phones the TTS engine never answers, and awaiting it
  // here left the app on a black launch screen forever (the try/catch
  // below only handles errors, not a call that never returns).
  runApp(
    ChangeNotifierProvider(
      create: (_) => AppState()..init(),
      child: const YbsApp(),
    ),
  );
  unawaited(_initializePlatformServices());
}

/// Floating trip overlay entry point (flutter_overlay_window). Runs in
/// its own isolate/engine where no other plugins are registered — the
/// overlay widget only uses FlutterOverlayWindow channels (see
/// widgets/trip_overlay.dart).
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: TripOverlayWidget(),
    ),
  );
}

Future<void> _initializePlatformServices() async {
  // Service initialization is best-effort: notifications/background execution
  // can be unavailable on web or denied by the user, but must not block startup.
  try {
    await NotifyService.instance.init().timeout(const Duration(seconds: 8));
  } catch (e, st) {
    logError('main.initNotifyService', e, st);
  }
  try {
    await initBackgroundAlertService().timeout(const Duration(seconds: 8));
  } catch (e, st) {
    logError('main.initBackgroundAlertService', e, st);
  }
}

class YbsApp extends StatelessWidget {
  const YbsApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'YBS AI',
      debugShowCheckedModeBanner: false,
      // Keep the original light-mode visual design regardless of device theme.
      theme: AppTheme.light(),
      themeMode: ThemeMode.light,
      home: LocationDisclosureGate(
        child: TransportModeChooser(busPage: const RootShell()),
      ),
    );
  }
}

class RootShell extends StatefulWidget {
  const RootShell({super.key});
  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  int _index = 0;

  // v4 order: Home, Routes, မောင်ဝါ Assistant (center), Find Route,
  // Favorites. Keep in sync with AppConfig tab indices.
  final _pages = const [
    HomePage(),
    RoutesPage(),
    AssistantPage(),
    FindRoutePage(),
    FavoritesPage(),
  ];

  static List<(IconData, IconData, String)> _navItems(AppStrings s) => [
    (Icons.home_outlined, Icons.home, s.tabHome),
    (Icons.directions_bus_outlined, Icons.directions_bus, s.tabRoutes),
    // Center item renders the mascot face instead of this icon.
    (Icons.chat_bubble_outline, Icons.chat_bubble, 'မောင်ဝါ'),
    (Icons.search, Icons.search, s.tabFindRoute),
    (Icons.star_border, Icons.star, s.tabFavorites),
  ];

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final strings = state.strings;

    if (state.loading) {
      return const _SplashScreen();
    }
    if (state.initError != null) {
      return _StartupErrorScreen(message: state.initError!);
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            const Mascot(pose: MascotPose.wave, size: 38),
            const SizedBox(width: 10),
            const Text(
              'YBS AI',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.text,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: AppColors.slate100,
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                AppConfig.appVersion,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppColors.slate400,
                ),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Support This Project',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SupportPage()),
            ),
            icon: const Icon(Icons.favorite, color: AppColors.rose),
          ),
          IconButton(
            tooltip: strings.settingsTooltip,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: TabSwitcher(
              onSwitch: _selectTab,
              child: IndexedStack(index: _index, children: _pages),
            ),
          ),
          // Live trip progress (trip mode) — renders nothing when no trip
          // is active.
          const TripBar(),
        ],
      ),
      bottomNavigationBar: _YbsBottomNav(
        index: _index,
        items: _navItems(strings),
        onTap: _selectTab,
        currentPageHint: strings.currentPageHint,
        tapToOpenHint: strings.tapToOpenHint,
      ),
    );
  }

  void _selectTab(int index) {
    if (!mounted || index < 0 || index >= _pages.length) return;
    if (_index == index) return;
    setState(() => _index = index);
  }
}

class _YbsBottomNav extends StatelessWidget {
  final int index;
  final List<(IconData, IconData, String)> items;
  final ValueChanged<int> onTap;
  final String currentPageHint;
  final String tapToOpenHint;
  const _YbsBottomNav({
    required this.index,
    required this.items,
    required this.onTap,
    required this.currentPageHint,
    required this.tapToOpenHint,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(32),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.1),
              blurRadius: 18,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(items.length, (i) {
            final item = items[i];
            final active = i == index;
            return Expanded(
              child: i == AppConfig.assistantTab
                  ? _MascotNavItem(
                      active: active,
                      label: item.$3,
                      onTap: () => onTap(i),
                      activeHint: currentPageHint,
                      inactiveHint: tapToOpenHint,
                    )
                  : _NavItem(
                      active: active,
                      icon: active ? item.$2 : item.$1,
                      label: item.$3,
                      onTap: () => onTap(i),
                      activeHint: currentPageHint,
                      inactiveHint: tapToOpenHint,
                    ),
            );
          }),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final bool active;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String activeHint;
  final String inactiveHint;
  const _NavItem({
    required this.active,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.activeHint,
    required this.inactiveHint,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      hint: active ? activeHint : inactiveHint,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
          decoration: BoxDecoration(
            color: active ? AppColors.brandLight : Colors.transparent,
            borderRadius: BorderRadius.circular(28),
          ),
          child: AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 220),
            style: TextStyle(
              fontSize: 11,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              color: active ? AppColors.brand : AppColors.slate400,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 22,
                  color: active ? AppColors.brand : AppColors.slate400,
                ),
                const SizedBox(height: 4),
                Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Center bottom-nav item: မောင်ဝါ's face in an amber circle.
class _MascotNavItem extends StatelessWidget {
  final bool active;
  final String label;
  final VoidCallback onTap;
  final String activeHint;
  final String inactiveHint;
  const _MascotNavItem({
    required this.active,
    required this.label,
    required this.onTap,
    required this.activeHint,
    required this.inactiveHint,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: active,
      label: label,
      hint: active ? activeHint : inactiveHint,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(28),
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          decoration: BoxDecoration(
            color: active ? AppColors.brandLight : Colors.transparent,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppColors.brand,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: active ? AppColors.brandHover : AppColors.brandLight,
                    width: 2,
                  ),
                ),
                child: ClipOval(
                  child: Image.asset(
                    MascotPose.wave.asset,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const Icon(
                      Icons.directions_bus_rounded,
                      size: 22,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: active ? AppColors.brand : AppColors.slate400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StartupErrorScreen extends StatelessWidget {
  final String message;
  const _StartupErrorScreen({required this.message});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Mascot(pose: MascotPose.sleepy, size: 150),
              const SizedBox(height: 18),
              const Text(
                'YBS AI',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 20,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () => context.read<AppState>().init(),
                icon: const Icon(Icons.refresh),
                label: const Text('ပြန်လည်ကြိုးစားမည်'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.bg,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Mascot(pose: MascotPose.wave, size: 180),
            SizedBox(height: 18),
            Text(
              'YBS AI',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 20,
                color: AppColors.text,
              ),
            ),
            SizedBox(height: 8),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 8),
                Text(
                  'မောင်ဝါ ပြင်ဆင်နေပါတယ်...',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
