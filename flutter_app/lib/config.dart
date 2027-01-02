import 'package:flutter/material.dart';

/// Global app configuration and constants.
class AppConfig {
  // All API-dependent features were removed: the app is fully offline and
  // uses only bundled/local data (routes.bin, SQLite, local JSON).

  /// Keep the user-facing version aligned with pubspec.yaml.
  static const String appVersion = '3.7.2';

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

  /// Primary map tiles: OSM-DE. v3.7.1 used tile.openstreetmap.org
  /// only and rendered plain grey on the user's phone (no fallback,
  /// failed tiles cached). Both hosts below were verified to return
  /// real Yangon tiles; CARTO basemaps return a placeholder tile to
  /// non-browser clients and must not be used.
  static const String osmTileUrl =
      'https://tile.openstreetmap.de/{z}/{x}/{y}.png';

  /// Fallback tiles (Esri World Street Map, note {y}/{x} order),
  /// used automatically when a primary tile fails to load.
  static const String osmFallbackTileUrl =
      'https://server.arcgisonline.com/ArcGIS/rest/services/'
      'World_Street_Map/MapServer/tile/{z}/{y}/{x}';
  static const String osmUserAgent = 'net.arkaryan.ybs_ai';
}

/// Color palette — v3.7.0 approved design: emerald primary, white /
/// #F6F7F9 surfaces, ink text, amber only as a highlight.
class AppColors {
  static const Color bg = Color(0xFFF6F7F9);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color text = Color(0xFF0F2036); // ink
  static const Color textSecondary = Color(0xFF43566B);
  static const Color textMuted = Color(0xFF7C8DA0);
  static const Color border = Color(0xFFDCE3EB);
  static const Color borderLight = Color(0xFFE8EDF2);

  /// Emerald primary (#0A7E6B) and its darker pressed/text shade.
  static const Color brand = Color(0xFF0A7E6B);
  static const Color brandLight = Color(0xFFE4F2EE);
  static const Color brandHover = Color(0xFF065F50);

  /// Ink — dark chips, end-trip button, shadows.
  static const Color primary = Color(0xFF0F2036);

  static const Color emerald = Color(0xFF0A7E6B);
  static const Color emeraldDark = Color(0xFF065F50);
  static const Color emeraldLight = Color(0xFFE4F2EE);
  static const Color rose = Color(0xFFE11D48);
  static const Color roseLight = Color(0xFFFFF1F2);
  // Amber is a highlight only (stars, holiday banner, alerts).
  static const Color amber = Color(0xFFD97706);
  static const Color amberLight = Color(0xFFFEF3C7);
  static const Color blue = Color(0xFF2563EB);
  static const Color blueLight = Color(0xFFEFF6FF);
  static const Color violet = Color(0xFF7C3AED);
  static const Color slate100 = Color(0xFFEEF1F5);
  static const Color slate200 = Color(0xFFDCE3EB);
  static const Color slate300 = Color(0xFFB9C6D4);
  static const Color slate400 = Color(0xFF7C8DA0);
  static const Color slate500 = Color(0xFF5B6F84);
  static const Color slate600 = Color(0xFF43566B);
  static const Color slate700 = Color(0xFF2C3E55);
  static const Color slate800 = Color(0xFF1B2C42);
}
