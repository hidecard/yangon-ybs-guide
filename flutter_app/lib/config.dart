import 'package:flutter/material.dart';

/// Global app configuration and constants.
class AppConfig {
  // All API-dependent features were removed: the app is fully offline and
  // uses only bundled/local data (routes.bin, SQLite, local JSON).

  /// Keep the user-facing version aligned with pubspec.yaml.
  static const String appVersion = '3.6.4';

  // Stable bottom-navigation indices for quick actions and deep links.
  static const int homeTab = 0;
  static const int assistantTab = 1;
  static const int routesTab = 2;
  static const int findRouteTab = 3;
  static const int favoritesTab = 4;

  /// Version of the route data bundled in assets/routes.bin. The data
  /// update check compares this (or a newer downloaded override) against
  /// the remote manifest; bump when shipping a new routes.bin.
  static const int bundledDataVersion = 1;

  /// Static manifest describing the newest downloadable route data.
  /// Hosted in this repo so publishing data is just a commit; a 404 or
  /// unreachable host is treated as "no update".
  static const String dataManifestUrl =
      'https://raw.githubusercontent.com/hidecard/yangon-ybs-guide/main/'
      'flutter_app/assets/data/manifest.json';

  /// OSM tile URL (same as web Leaflet).
  static const String osmTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const String osmUserAgent = 'net.arkaryan.ybs_ai';
}

/// Color palette mirroring the web app's index.css.
class AppColors {
  static const Color bg = Color(0xFFF8FAFC);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color text = Color(0xFF0F172A);
  static const Color textSecondary = Color(0xFF475569);
  static const Color textMuted = Color(0xFF94A3B8);
  static const Color border = Color(0xFFE2E8F0);
  static const Color borderLight = Color(0xFFF1F5F9);

  /// The web "brand" accent = amber-600 (#d97706).
  static const Color brand = Color(0xFFD97706);
  static const Color brandLight = Color(0xFFFEF3C7);
  static const Color brandHover = Color(0xFFB45309);

  /// Primary dark (slate-900).
  static const Color primary = Color(0xFF0F172A);

  static const Color emerald = Color(0xFF10B981);
  static const Color emeraldDark = Color(0xFF047857);
  static const Color emeraldLight = Color(0xFFECFDF5);
  static const Color rose = Color(0xFFF43F5E);
  static const Color roseLight = Color(0xFFFFF1F2);
  static const Color amber = Color(0xFFD97706);
  static const Color amberLight = Color(0xFFFEF3C7);
  static const Color blue = Color(0xFF2563EB);
  static const Color blueLight = Color(0xFFEFF6FF);
  static const Color violet = Color(0xFF7C3AED);
  static const Color slate100 = Color(0xFFF1F5F9);
  static const Color slate200 = Color(0xFFE2E8F0);
  static const Color slate300 = Color(0xFFCBD5E1);
  static const Color slate400 = Color(0xFF94A3B8);
  static const Color slate500 = Color(0xFF64748B);
  static const Color slate600 = Color(0xFF475569);
  static const Color slate700 = Color(0xFF334155);
  static const Color slate800 = Color(0xFF1E293B);
}
