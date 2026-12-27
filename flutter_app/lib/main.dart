import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'config.dart';
import 'l10n/app_strings.dart';
import 'state/app_state.dart';
import 'services/local_store.dart';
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
    // Drop a speaking lock left stale by a killed/hung previous
    // process so the first announcement is never deferred behind it.
    await LocalStore.instance.clearStaleSpeakingLock().timeout(
      const Duration(seconds: 3),
    );
  } catch (e, st) {
    logError('main.clearStaleSpeakingLock', e, st);
  }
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

  final _pages = const [
    HomePage(),
    AssistantPage(),
    RoutesPage(),
    FindRoutePage(),
    FavoritesPage(),
  ];

  /// Tabs built so far. Pages are built lazily on first visit (faster
  /// startup — only Home builds at launch) and kept alive afterwards,
  /// preserving the old IndexedStack state behaviour.
  final Set<int> _visitedTabs = {0};

  static List<(IconData, IconData, String)> _navItems(AppStrings s) => [
    (Icons.home_outlined, Icons.home, s.tabHome),
    (Icons.chat_bubble_outline, Icons.chat_bubble, s.tabAssistant),
    (Icons.directions_bus_outlined, Icons.directions_bus, s.tabRoutes),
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

    // With the keyboard open the Scaffold lifts bottomNavigationBar above
    // it, so the floating pill (+ trip bar) would stack on top of the
    // keyboard and crush the page (worst on Assistant). Hide both while
    // typing; they return when the keyboard closes.
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.directions_bus,
                size: 18,
                color: Colors.white,
              ),
            ),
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
                  color: AppColors.slate600,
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
              child: IndexedStack(
                index: _index,
                children: [
                  for (var i = 0; i < _pages.length; i++)
                    if (_visitedTabs.contains(i))
                      _pages[i]
                    else
                      const SizedBox.shrink(),
                ],
              ),
            ),
          ),
          // Live trip progress (trip mode) — renders nothing when no trip
          // is active.
          if (!keyboardOpen) const TripBar(),
        ],
      ),
      bottomNavigationBar: keyboardOpen
          ? null
          : _YbsBottomNav(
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
    setState(() {
      _index = index;
      _visitedTabs.add(index);
    });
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
      // Top minimum too: without it the pill sat flush against the page /
      // trip bar above it and did not read as floating at all.
      minimum: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(32),
          // Border as well as shadow: on the near-white page background a
          // soft shadow alone left the pill's edge invisible.
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.12),
              blurRadius: 18,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List.generate(items.length, (i) {
            final item = items[i];
            final active = i == index;
            return Expanded(
              child: _NavItem(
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
      onTap: onTap,
      label: label,
      hint: active ? activeHint : inactiveHint,
      // The visible label is already the Semantics label above; without
      // this screen readers announce it twice.
      child: ExcludeSemantics(
        child: Material(
          // InkWell needs a Material ancestor or its splash is painted
          // behind the decorated Container and never seen. Radius matches
          // the pill highlight (28), not a squarer 16.
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(28),
            child: Container(
              // Fixed height (was minHeight): at large system font scales
              // the column grew and pushed page content up. Text scaling
              // is clamped below so the label still fits.
              height: 54,
              padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 4),
              decoration: BoxDecoration(
                color: active ? AppColors.brandLight : Colors.transparent,
                borderRadius: BorderRadius.circular(28),
              ),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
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
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.roseLight,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: const Icon(
                  Icons.cloud_off_outlined,
                  size: 40,
                  color: AppColors.rose,
                ),
              ),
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
            _BouncingBus(),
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
                  'အချက်အလက်များ ရယူနေပါသည်...',
                  style: TextStyle(color: AppColors.slate600, fontSize: 13),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BouncingBus extends StatefulWidget {
  const _BouncingBus();
  @override
  State<_BouncingBus> createState() => _BouncingBusState();
}

class _BouncingBusState extends State<_BouncingBus>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) =>
          Transform.translate(offset: Offset(0, -10 * _c.value), child: child),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(24),
        ),
        child: const Icon(Icons.directions_bus, size: 40, color: Colors.white),
      ),
    );
  }
}
