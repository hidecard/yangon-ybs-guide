import 'package:flutter/material.dart';

/// Global app configuration and constants.
class AppConfig {
  // All API-dependent features were removed: the app is fully offline and
  // uses only bundled/local data (routes.bin, SQLite, local JSON).

  /// Keep the user-facing version aligned with pubspec.yaml.
  static const String appVersion = '3.7.3';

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

  /// Map tile sources, in rotation order (v3.7.3). The user reported
  /// "မရပါ" again after v3.7.2: on a Myanmar ISP / VPN a single tile
  /// host can be blocked or hang, and flutter_map's default client
  /// has NO request timeout, so a hanging host left a grey map for
  /// minutes. OsmMap now tries these as primary+fallback pairs with
  /// an 8 s per-request timeout, rotates to the next pair after
  /// repeated failures, remembers the pair that worked for the rest
  /// of the session, and keeps route/stops/labels visible on a
  /// schematic background if every source fails.
  ///
  /// Every URL below was curl-verified (2027-01-03) to return a real
  /// 256x256 Yangon tile (z13 x=6284 y=3707): OSM-DE 39 KB PNG, Esri
  /// 32 KB JPEG, HOT 39 KB PNG, OSM.org 40 KB PNG, OpenTopoMap
  /// 50 KB PNG. CARTO basemaps return an identical 2 KB placeholder
  /// for every coordinate from a non-browser client and must not be
  /// used; Wikimedia returns 403. Bundling offline Yangon tiles
  /// z11-14 was evaluated and rejected: ~592 tiles / ~17 MB and bulk
  /// tile downloading violates OSM tile-usage policy.
  static const List<TileSource> tileSources = [
    TileSource(
      name: 'OSM-DE',
      urlTemplate: 'https://tile.openstreetmap.de/{z}/{x}/{y}.png',
      attribution: '© OpenStreetMap contributors',
      maxNativeZoom: 19,
    ),
    TileSource(
      name: 'Esri',
      // Note {y}/{x} order for ArcGIS tile services.
      urlTemplate:
          'https://server.arcgisonline.com/ArcGIS/rest/services/'
          'World_Street_Map/MapServer/tile/{z}/{y}/{x}',
      attribution: 'Esri, HERE, Garmin, © OpenStreetMap contributors',
      maxNativeZoom: 19,
    ),
    TileSource(
      name: 'HOT',
      urlTemplate: 'https://a.tile.openstreetmap.fr/hot/{z}/{x}/{y}.png',
      attribution: '© OpenStreetMap contributors, HOT',
      maxNativeZoom: 20,
    ),
    TileSource(
      name: 'OSM',
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      attribution: '© OpenStreetMap contributors',
      maxNativeZoom: 19,
    ),
    TileSource(
      name: 'OpenTopoMap',
      urlTemplate: 'https://tile.opentopomap.org/{z}/{x}/{y}.png',
      attribution: '© OpenStreetMap contributors, SRTM, OpenTopoMap (CC-BY-SA)',
      maxNativeZoom: 17,
    ),
  ];

  /// First rotation pair, kept for callers/tests that name them.
  static String get osmTileUrl => tileSources[0].urlTemplate;
  static String get osmFallbackTileUrl => tileSources[1].urlTemplate;
  static const String osmUserAgent = 'net.arkaryan.ybs_ai';
}

/// One map tile provider in the OsmMap rotation.
class TileSource {
  final String name;
  final String urlTemplate;
  final String attribution;
  final int maxNativeZoom;
  const TileSource({
    required this.name,
    required this.urlTemplate,
    required this.attribution,
    required this.maxNativeZoom,
  });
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
