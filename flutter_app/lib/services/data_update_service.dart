import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

import '../config.dart';
import '../data/data_repository.dart';
import '../util/app_log.dart' show logError;

/// Remote route-data manifest (static JSON, see AppConfig.dataManifestUrl).
class DataManifest {
  final int dataVersion;
  final String routesUrl;
  final String? sha256;
  final String? notesMm;
  final String? notesEn;

  const DataManifest({
    required this.dataVersion,
    required this.routesUrl,
    this.sha256,
    this.notesMm,
    this.notesEn,
  });

  static DataManifest? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final version = map['dataVersion'];
    final url = map['routesUrl']?.toString() ?? '';
    if (version is! num || url.isEmpty) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return null;
    return DataManifest(
      dataVersion: version.toInt(),
      routesUrl: url,
      sha256: map['sha256']?.toString(),
      notesMm: map['notesMm']?.toString(),
      notesEn: map['notesEn']?.toString(),
    );
  }
}

enum DataUpdateStatus {
  /// Remote version is newer; [DataUpdateCheck.manifest] can be applied.
  updateAvailable,

  /// Already on the newest known data.
  upToDate,

  /// Manifest missing (404) — treated as no update published yet.
  noManifest,

  /// Network/other failure; bundled data keeps working.
  checkFailed,
}

class DataUpdateCheck {
  final DataUpdateStatus status;
  final int currentVersion;
  final DataManifest? manifest;
  const DataUpdateCheck(this.status, this.currentVersion, [this.manifest]);

  String get messageMm => switch (status) {
    DataUpdateStatus.updateAvailable =>
      'Data အသစ် ရှိပါတယ် (ဗားရှင်း ${manifest!.dataVersion})။ '
          'Download လုပ်ပြီး သုံးနိုင်ပါတယ်။',
    DataUpdateStatus.upToDate => 'Data က နောက်ဆုံးဗားရှင်း ဖြစ်နေပါပြီ။',
    DataUpdateStatus.noManifest => 'Data အသစ် မထုတ်ရသေးပါ။',
    DataUpdateStatus.checkFailed =>
      'Data စစ်လို့ မရပါ။ Internet စစ်ပြီး ထပ်စမ်းပါ။ '
          'လက်ရှိ data ကို ဆက်သုံးနိုင်ပါတယ်။',
  };
}

/// Pure version comparison (unit-tested).
bool isNewerDataVersion(int remote, int current) => remote > current;

class DataUpdateService {
  DataUpdateService._();
  static final DataUpdateService instance = DataUpdateService._();

  /// Version the app would use right now: downloaded override if newer,
  /// otherwise the bundled data.
  Future<int> currentDataVersion() async {
    final repoVersion = DataRepository.instance.activeDataVersion;
    var stored = await DataRepository.storedOverrideVersion();
    // A stored version whose override file is gone (cleared storage,
    // failed write) must not count as current: the app is running
    // bundled data, and counting it would suppress the very update
    // that would restore the newer data.
    if (stored != null &&
        !await (await DataRepository.overrideFile()).exists()) {
      stored = null;
    }
    final candidates = [
      AppConfig.bundledDataVersion,
      repoVersion,
      if (stored != null) stored,
    ];
    return candidates.reduce((a, b) => a > b ? a : b);
  }

  Future<DataUpdateCheck> check() async {
    final current = await currentDataVersion();
    try {
      final response = await http
          .get(
            Uri.parse(AppConfig.dataManifestUrl),
            headers: {'User-Agent': 'YBS-AI/${AppConfig.appVersion}'},
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 404) {
        return DataUpdateCheck(DataUpdateStatus.noManifest, current);
      }
      if (response.statusCode != 200) {
        return DataUpdateCheck(DataUpdateStatus.checkFailed, current);
      }
      final manifest = DataManifest.fromJson(
        json.decode(utf8.decode(response.bodyBytes)),
      );
      if (manifest == null) {
        return DataUpdateCheck(DataUpdateStatus.checkFailed, current);
      }
      return isNewerDataVersion(manifest.dataVersion, current)
          ? DataUpdateCheck(
              DataUpdateStatus.updateAvailable,
              current,
              manifest,
            )
          : DataUpdateCheck(DataUpdateStatus.upToDate, current, manifest);
    } catch (e, st) {
      logError('DataUpdateService.check', e, st);
      return DataUpdateCheck(DataUpdateStatus.checkFailed, current);
    }
  }

  /// Downloads, validates and stores the manifest's routes data, then
  /// reloads the repository so the new data is used immediately.
  /// Returns a Burmese result message; on any failure the existing
  /// data is left untouched.
  Future<(bool, String)> downloadAndApply(DataManifest manifest) async {
    try {
      final response = await http
          .get(
            Uri.parse(manifest.routesUrl),
            headers: {'User-Agent': 'YBS-AI/${AppConfig.appVersion}'},
          )
          .timeout(const Duration(seconds: 60));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return (false, 'Data download မအောင်မြင်ပါ။ ထပ်စမ်းကြည့်ပါ။');
      }
      final expectedSha = manifest.sha256?.trim().toLowerCase();
      if (expectedSha != null && expectedSha.isNotEmpty) {
        final actual = sha256.convert(response.bodyBytes).toString();
        if (actual != expectedSha) {
          return (false, 'Data file မမှန်ပါ (checksum မကိုက်ပါ)။ မသုံးပါ။');
        }
      }
      final text = utf8.decode(response.bodyBytes);
      final routeCount = DataRepository.validateRoutesBin(text);
      if (routeCount == null) {
        return (false, 'Data file ပုံစံ မမှန်ပါ။ လက်ရှိ data ကို ဆက်သုံးပါမယ်။');
      }
      await DataRepository.saveOverride(
        response.bodyBytes,
        manifest.dataVersion,
      );
      final repo = DataRepository.instance;
      repo.loaded = false;
      await repo.load(forceReload: true);
      if (!repo.usingOverrideData) {
        await DataRepository.clearOverride();
        repo.loaded = false;
        await repo.load(forceReload: true);
        return (false, 'Data အသစ် သုံးလို့ မရပါ။ လက်ရှိ data ကို ဆက်သုံးပါမယ်။');
      }
      return (
        true,
        'Data အသစ် သုံးနေပါပြီ (ဗားရှင်း ${manifest.dataVersion}၊ '
            'ကားလိုင်း $routeCount လိုင်း)။',
      );
    } catch (e, st) {
      logError('DataUpdateService.downloadAndApply', e, st);
      return (false, 'Data update မအောင်မြင်ပါ။ Internet စစ်ပြီး ထပ်စမ်းပါ။');
    }
  }
}
