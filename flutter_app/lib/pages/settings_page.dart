import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../services/notify_service.dart';
import '../services/local_store.dart';
import '../widgets/mascot.dart';

class SupportPage extends StatelessWidget {
  const SupportPage({super.key});

  @override
  Widget build(BuildContext context) => const _DonationSection();
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  static final _sections = <_Section>[
    _Section(
      Icons.sync,
      AppColors.primary,
      'Application Data',
      'လမ်းကြောင်းနှင့် မှတ်တိုင် အချက်အလက် အပ်ဒိတ်လုပ်ရန်',
      _DataSection(),
    ),
    _Section(
      Icons.notifications_active,
      AppColors.amber,
      'အကြောင်းကြားချက် ဆက်တင်',
      'App ပိတ်ထားသည့်တိုင် သတိပေးချက် ရောက်စေရန်',
      const _NotifSetupSection(),
    ),
    _Section(
      Icons.tune,
      AppColors.primary,
      'Arrival Alert စိတ်ကြိုက်ဆက်တင်',
      'အကွာအဝေး၊ အသံနှင့် battery အသုံးပြုမှုကို ရွေးချယ်ရန်',
      const _ArrivalAlertPreferencesSection(),
    ),
    _Section(
      Icons.vibration,
      AppColors.brand,
      'အသံနှင့် Vibration',
      'မှတ်တိုင်ရောက်ခါနီး vibration ကို ဖွင့်/ပိတ်ရန်',
      const _VibrationSection(),
    ),
    _Section(
      Icons.language,
      AppColors.blue,
      'ဘာသာစကား',
      'App ဘာသာစကား — မြန်မာ / English',
      const _LanguageSection(),
    ),
    _Section(
      Icons.groups,
      AppColors.violet,
      'အဖွဲ့အစည်း နှင့် စည်းကမ်းချက်များ',
      'ဖန်တီးသူများနှင့် အသုံးပြုမှု စည်းကမ်းများ',
      const _TeamConditionsSection(),
    ),
    _Section(
      Icons.info_outline,
      AppColors.primary,
      'ဆော့ဝဲအကြောင်း',
      'App အသုံးပြုပုံနှင့် ဗားရှင်း',
      const _AboutSection(),
    ),
    _Section(
      Icons.privacy_tip,
      AppColors.emerald,
      'ကိုယ်ရေးအချက်အလက် မူဝါဒ',
      'ဒေတာသိုလှောင်မှုနှင့် လုံခြုံရေး',
      const _PrivacySection(),
    ),
    _Section(
      Icons.auto_awesome,
      const Color(0xFFF59E0B),
      'ဗားရှင်း 4.0.2 မှာ အသစ်ပါတာများ',
      'မောင်ဝါ အမြဲလှုပ်ရှားပြီး အသံ ထွက်ပါတယ်',
      const _WhatsNewSection(),
    ),
    _Section(
      Icons.star_rate_rounded,
      AppColors.amber,
      'Rate ပေးရန်',
      'Play Store မှာ ကြယ်ပေးပြီး အားပေးပါ',
      const _RatingSection(),
    ),
    _Section(
      Icons.favorite,
      AppColors.rose,
      'Support This Project',
      'YBS AI ကို ဆက်လက်ဖွံ့ဖြိုးရန် ကူညီပါ',
      const _DonationSection(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('ဆက်တင်များ')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const MascotBubble(
            pose: MascotPose.settings,
            mascotSize: 104,
            text: 'ဆက်တင်တွေ ဒီမှာပါ။ အသံ၊ ဘာသာစကား၊ သတိပေးချက်တွေ စိတ်ကြိုက် ပြင်လို့ရပါတယ်။',
          ),
          const SizedBox(height: 16),
          for (final s in _sections) ...[
            _MenuRow(
              icon: s.icon,
              color: s.color,
              title: s.title,
              subtitle: s.subtitle,
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => s.page),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

class _Section {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final Widget page;
  const _Section(this.icon, this.color, this.title, this.subtitle, this.page);
}

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _MenuRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: '$title — $subtitle',
      hint: 'အသေးစိတ်ဖွင့်ရန် နှိပ်ပါ',
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.borderLight),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: Colors.white, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.slate500,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, color: AppColors.slate400),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Generic detail page that wraps a section's content in its own Scaffold.
class SettingsSectionPage extends StatelessWidget {
  final String title;
  final Widget child;
  const SettingsSectionPage({
    super.key,
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 10),
            child: Mascot(pose: MascotPose.book, size: 40, animated: false),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [child]),
    );
  }
}

Widget _card({required Widget child, Color? color}) => Container(
  padding: const EdgeInsets.all(20),
  decoration: UI.card(color: color),
  child: child,
);

Widget _cardHeader(
  IconData icon,
  Color bg,
  String title,
  String sub, {
  Color iconColor = Colors.white,
}) {
  return Row(
    children: [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      const SizedBox(width: 14),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
            Text(
              sub,
              style: const TextStyle(fontSize: 13, color: AppColors.slate500),
            ),
          ],
        ),
      ),
    ],
  );
}

Widget _step(int n, String title, String desc) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.amber,
          shape: BoxShape.circle,
        ),
        child: Text(
          '$n',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              desc,
              style: const TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ],
        ),
      ),
    ],
  ),
);

Widget _kv(String k, String v) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 100,
        child: Text(
          k,
          style: const TextStyle(fontSize: 12, color: AppColors.slate400),
        ),
      ),
      Expanded(
        child: Text(
          v,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
      ),
    ],
  ),
);

Widget _link(String k, String url) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 100,
        child: Text(
          k,
          style: const TextStyle(fontSize: 12, color: AppColors.slate400),
        ),
      ),
      Expanded(
        child: InkWell(
          onTap: () =>
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          child: Text(
            url,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: AppColors.brand,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    ],
  ),
);

Widget _feature(String title, String desc) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Icon(Icons.check_circle, size: 16, color: AppColors.emerald),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            Text(
              desc,
              style: const TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ],
        ),
      ),
    ],
  ),
);

// ---------------- Application Data ----------------
class _DataSection extends StatefulWidget {
  const _DataSection();
  @override
  State<_DataSection> createState() => _DataSectionState();
}

class _DataSectionState extends State<_DataSection> {
  String _syncStatus = 'idle';
  String? _cacheSize;
  String? _syncError;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _cacheSize = await context.read<AppState>().repo.cacheInfo();
    if (mounted) setState(() {});
  }

  Future<void> _sync() async {
    setState(() {
      _syncStatus = 'updating';
      _syncError = null;
    });
    final state = context.read<AppState>();
    await state.reloadData();
    if (!mounted) return;
    _cacheSize = await state.repo.cacheInfo();
    if (!mounted) return;
    final error = state.initError;
    setState(() {
      _syncError = error;
      _syncStatus = error == null ? 'done' : 'error';
    });
    if (error == null) {
      Future.delayed(const Duration(seconds: 2), () {
        if (mounted) setState(() => _syncStatus = 'idle');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'Application Data',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.sync,
              AppColors.primary,
              'Application Data',
              'လမ်းကြောင်းနှင့် မှတ်တိုင်အချက်အလက်များ အပ်ဒိတ်လုပ်ရန်',
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Offline Database',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                  if (_cacheSize != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Local cache: $_cacheSize',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.slate400,
                        ),
                      ),
                    ),
                  if (_syncError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _syncError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.rose,
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _syncStatus == 'done'
                            ? AppColors.emerald
                            : AppColors.primary,
                      ),
                      onPressed: _syncStatus == 'updating' ? null : _sync,
                      child: Text(
                        _syncStatus == 'updating'
                            ? 'ခဏစောင့်ပါ...'
                            : _syncStatus == 'done'
                            ? '✓ Sync အောင်မြင်ပါသည်'
                            : _syncStatus == 'error'
                            ? 'ထပ်မံ Update လုပ်မည်'
                            : 'လမ်းကြောင်းများ Update လုပ်မည်',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Notification Setup ----------------
class _NotifSetupSection extends StatelessWidget {
  const _NotifSetupSection();
  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'အကြောင်းကြားချက် ဆက်တင်',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.notifications_active,
              AppColors.amber,
              'အကြောင်းကြားချက် ဆက်တင်',
              'Arrival Alert ဖွင့်ထားချိန်တွင် မှတ်တိုင်အနီးရောက်လျှင် သတိပေးရန်',
            ),
            const SizedBox(height: 14),
            const Text(
              'Arrival Alert ကို အမှန်တကယ်အသုံးပြုနေချိန်တွင်သာ GPS နှင့် background service ကို ဖွင့်ပါသည်။ '
              'သတိပေးချက် မလွတ်စေရန် အောက်ပါအဆင့်များကို စစ်ဆေးပေးပါ -',
              style: TextStyle(fontSize: 13, color: AppColors.slate600),
            ),
            const SizedBox(height: 14),
            _step(
              1,
              'Battery (ဘက်ထရီ) သတိပေးချက်',
              'Settings → Battery → Battery optimization သို့သွားပါ။ "YBS AI" ကို ရှာပြီး "Don\'t optimize" (သို့မဟုတ် "Unrestricted") ဟု သတ်မှတ်ပါ။',
            ),
            _step(
              2,
              'Notification (အကြောင်းကြားချက်) ခွင့်ပြု',
              'Settings → Apps → YBS AI → Notifications သို့သွားပါ။ "Show notifications" ကို ဖွင့်ပါ။ "Arrival Alerts" channel ကို "Important" သို့မဟုတ် "Urgent" သတ်မှတ်ပါ.',
            ),
            _step(
              3,
              'Background data (ဒေတာ) ခွင့်ပြု',
              'Settings → Apps → YBS AI → Mobile data သို့သွားပါ။ "Allow background data" ကို ဖွင့်ပါ သို့မဟုတ် "Data usage while Data saver is on" ကို ခွင့်ပြုပါ။',
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.amberLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.info_outline, color: AppColors.amber, size: 16),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Arrival Alert ကို ဖွင့်ထားသော ခရီးစဉ်အတွက်သာ App ပိတ်ထားချိန်တွင် မှတ်တိုင်အနီးရောက်သတိပေးချက် ရရှိပါမည်။ ခရီးပြီးလျှင် service ကို အလိုအလျောက် ရပ်ပေးပါသည်။',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF92400E),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  await NotifyService.instance.requestPermission();
                  final available =
                      await NotifyService.instance.speakTest();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          available
                              ? 'မြန်မာအသံ တွေ့ပါတယ် — စမ်းသပ်အသံ ဖွင့်ပြီးပါပြီ။'
                              : 'ဒီဖုန်းမှာ မြန်မာအသံ မရှိလို့ online အသံ သုံးထားပါတယ် — အသံထွက်ရပါမယ်။',
                        ),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.record_voice_over, size: 18),
                label: const Text('မြန်မာအသံ (TTS) စမ်းသပ်မည်'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.slate700,
                ),
                onPressed: () => launchUrl(
                  Uri.parse('app-settings:'),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.settings, size: 18),
                label: const Text('Setting ကို ဖွင့်မည်'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VibrationSection extends StatefulWidget {
  const _VibrationSection();
  @override
  State<_VibrationSection> createState() => _VibrationSectionState();
}

class _ArrivalAlertPreferencesSection extends StatefulWidget {
  const _ArrivalAlertPreferencesSection();

  @override
  State<_ArrivalAlertPreferencesSection> createState() =>
      _ArrivalAlertPreferencesSectionState();
}

class _ArrivalAlertPreferencesSectionState
    extends State<_ArrivalAlertPreferencesSection> {
  int _distance = 200;
  String _mode = LocalStore.alertModeBoth;
  bool _batterySaver = false;
  int _pollSeconds = LocalStore.defaultPollSeconds;
  bool _overlayEnabled = false;
  bool _voiceEnabled = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final store = LocalStore.instance;
    final values = await Future.wait<Object>([
      store.arrivalAlertDistanceMeters(),
      store.arrivalAlertMode(),
      store.arrivalBatterySaver(),
      store.arrivalPollSeconds(),
      store.overlayEnabled(),
      store.voiceAnnouncementsEnabled(),
    ]);
    if (!mounted) return;
    setState(() {
      _distance = values[0] as int;
      _mode = values[1] as String;
      _batterySaver = values[2] as bool;
      _pollSeconds = values[3] as int;
      _overlayEnabled = values[4] as bool;
      _voiceEnabled = values[5] as bool;
      _loading = false;
    });
  }

  Future<void> _setPollSeconds(int seconds) async {
    setState(() => _pollSeconds = seconds);
    await LocalStore.instance.setArrivalPollSeconds(seconds);
  }

  Future<void> _setVoiceEnabled(bool value) async {
    setState(() => _voiceEnabled = value);
    await LocalStore.instance.setVoiceAnnouncementsEnabled(value);
  }

  Future<void> _setOverlayEnabled(bool value) async {
    setState(() => _overlayEnabled = value);
    await LocalStore.instance.setOverlayEnabled(value);
  }

  Future<void> _setDistance(int? value) async {
    if (value == null) return;
    setState(() => _distance = value);
    await LocalStore.instance.setArrivalAlertDistanceMeters(value);
  }

  Future<void> _setMode(String? value) async {
    if (value == null) return;
    setState(() => _mode = value);
    await LocalStore.instance.setArrivalAlertMode(value);
  }

  Future<void> _setBatterySaver(bool value) async {
    setState(() => _batterySaver = value);
    await LocalStore.instance.setArrivalBatterySaver(value);
  }

  String _modeLabel(String mode) {
    switch (mode) {
      case LocalStore.alertModeSound:
        return 'အသံ + Notification';
      case LocalStore.alertModeVibration:
        return 'Vibration + Silent Notification';
      default:
        return 'အသံ + Vibration';
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.watch<AppState>().strings;
    return SettingsSectionPage(
      title: 'Arrival Alert စိတ်ကြိုက်ဆက်တင်',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.tune,
              AppColors.primary,
              'Arrival Alert စိတ်ကြိုက်ဆက်တင်',
              'ခရီးသွားနေစဉ် သတိပေးပုံကို ရွေးချယ်ပါ',
            ),
            const SizedBox(height: 18),
            const Text(
              'ဘယ်လောက်အကွာအဝေးမှာ သတိပေးမလဲ',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              initialValue: _distance,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.social_distance),
                border: OutlineInputBorder(),
              ),
              items: const [100, 200, 300, 500]
                  .map(
                    (meters) => DropdownMenuItem(
                      value: meters,
                      child: Text('$meters m အလို'),
                    ),
                  )
                  .toList(),
              onChanged: _loading ? null : _setDistance,
            ),
            const SizedBox(height: 16),
            const Text(
              'သတိပေးသံပုံစံ',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _mode,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.notifications_active_outlined),
                border: OutlineInputBorder(),
              ),
              items: [
                for (final mode in [
                  LocalStore.alertModeBoth,
                  LocalStore.alertModeSound,
                  LocalStore.alertModeVibration,
                ])
                  DropdownMenuItem(value: mode, child: Text(_modeLabel(mode))),
              ],
              onChanged: _loading ? null : _setMode,
            ),
            const SizedBox(height: 10),
            Material(
              color: Colors.transparent,
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _batterySaver,
                onChanged: _loading ? null : _setBatterySaver,
                secondary: Icon(
                  _batterySaver ? Icons.battery_saver : Icons.battery_full,
                  color: _batterySaver ? AppColors.emerald : AppColors.slate500,
                ),
                title: const Text(
                  'Battery Saver Mode',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'GPS စစ်ဆေးမှု ကြားကာလကို ၃ ဆ ပိုရှည်စေမည်',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
            Material(
              color: Colors.transparent,
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _voiceEnabled,
                onChanged: _loading ? null : _setVoiceEnabled,
                secondary: Icon(
                  _voiceEnabled
                      ? Icons.record_voice_over
                      : Icons.voice_over_off,
                  color: _voiceEnabled
                      ? AppColors.emerald
                      : AppColors.slate500,
                ),
                title: const Text(
                  'အသံဖြင့် ကြေညာချက်',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'မှတ်တိုင်ရောက်ပြီ၊ နီးပြီ၊ ဆင်းရမည့်မှတ်တိုင် ရောက်ခါနီးပြီ စသည်တို့ကို မြန်မာအသံဖြင့် ကြေညာမည်',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              strings.gpsIntervalTitle,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final seconds in LocalStore.pollSecondsOptions)
                  ChoiceChip(
                    label: Text(strings.secondsLabel(seconds)),
                    selected: _pollSeconds == seconds,
                    onSelected: _loading
                        ? null
                        : (selected) {
                            if (selected) _setPollSeconds(seconds);
                          },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              strings.gpsIntervalHint,
              style: const TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
            const SizedBox(height: 10),
            Material(
              color: Colors.transparent,
              child: SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _overlayEnabled,
                onChanged: _loading ? null : _setOverlayEnabled,
                secondary: const Icon(
                  Icons.picture_in_picture_alt_outlined,
                  color: AppColors.slate500,
                ),
                title: Text(
                  strings.overlayToggleTitle,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  strings.overlayToggleSubtitle,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'မှတ်ချက် — အကွာအဝေးနည်းလျှင် သတိပေးချိန်ပိုတိကျသော်လည်း GPS နှင့် battery အသုံးပြုမှု ပိုများနိုင်ပါသည်။',
              style: TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ],
        ),
      ),
    );
  }
}

class _VibrationSectionState extends State<_VibrationSection> {
  bool _enabled = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final value = await LocalStore.instance.vibrationEnabled();
    if (mounted) setState(() { _enabled = value; _loading = false; });
  }

  Future<void> _setEnabled(bool value) async {
    setState(() => _enabled = value);
    await LocalStore.instance.setVibrationEnabled(value);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'အသံနှင့် Vibration',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.vibration,
              AppColors.brand,
              'Vibration ဆက်တင်',
              'Arrival Alert ရောက်လာချိန် ဖုန်းတုန်မလား ရွေးချယ်ပါ',
            ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: AppColors.bg,
                borderRadius: BorderRadius.circular(16),
              ),
              child: SwitchListTile.adaptive(
                value: _enabled,
                onChanged: _loading ? null : _setEnabled,
                secondary: Icon(
                  _enabled ? Icons.vibration : Icons.mobile_off,
                  color: _enabled ? AppColors.brand : AppColors.slate400,
                ),
                title: const Text(
                  'Arrival Alert Vibration',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  _enabled ? 'မှတ်တိုင်နီးလျှင် ဖုန်းတုန်မည်' : 'ဖုန်းမတုန်ပါ',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _enabled
                    ? () => NotifyService.instance.triggerArrival(
                        'Vibration စမ်းသပ်မှု ဖြစ်ပါတယ်',
                      )
                    : null,
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('Vibration စမ်းသပ်မည်'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Language ----------------
class _LanguageSection extends StatelessWidget {
  const _LanguageSection();

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final strings = state.strings;
    return SettingsSectionPage(
      title: strings.languageTitle,
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.language,
              AppColors.blue,
              strings.languageTitle,
              strings.languageSubtitle,
            ),
            const SizedBox(height: 14),
            // RadioGroup (not RadioListTile.groupValue, which is
            // deprecated in current Flutter) owns the selection state.
            RadioGroup<String>(
              groupValue: state.language,
              onChanged: (v) {
                if (v != null) state.setLanguage(v);
              },
              child: Column(
                children: [
                  RadioListTile<String>(
                    value: LocalStore.languageBurmese,
                    secondary: const Icon(
                      Icons.translate,
                      color: AppColors.slate500,
                    ),
                    title: Text(strings.languageBurmese),
                    subtitle: const Text(
                      'မူရင်း ဘာသာစကား',
                      style: TextStyle(fontSize: 12),
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                  RadioListTile<String>(
                    value: LocalStore.languageEnglish,
                    secondary: const Icon(
                      Icons.language,
                      color: AppColors.slate500,
                    ),
                    title: Text(strings.languageEnglish),
                    subtitle: const Text(
                      'Main menus and labels in English (stop and route data stays Burmese)',
                      style: TextStyle(fontSize: 12),
                    ),
                    contentPadding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'မှတ်ချက် — ဘာသာစကားပြောင်းလဲမှုသည် ပင်မ menu နှင့် အဓိက စာမျက်နှာများတွင် ချက်ချင်း သက်ရောက်ပါမည်။ မှတ်တိုင်/လိုင်း အချက်အလက်များမှာ မူရင်း မြန်မာလိုပင် ဖြစ်ပါသည်။',
              style: TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Team & Conditions ----------------
class _TeamConditionsSection extends StatelessWidget {
  const _TeamConditionsSection();
  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'အဖွဲ့အစည်း နှင့် စည်းကမ်းချက်များ',
      child: Column(
        children: [
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _cardHeader(
                  Icons.groups,
                  AppColors.violet,
                  'အဖွဲ့အစည်း',
                  'YBS AI ကို ဖန်တီးသူများ',
                ),
                const SizedBox(height: 16),
                _kv('Founder & Developer', 'Arkar Yan'),
                _kv('Design', 'YBS AI Team'),
                _kv('Contact', 'info@arkaryan.net'),
                _link('Website', 'https://www.arkaryan.net/'),
                _link('TikTok', 'https://www.tiktok.com/@ybs.ai.mm'),
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 14),
                const Text(
                  'YBS AI Team သည် ရန်ကုန်မြို့တော် အများပြည်သူ၏ ကားလိုင်းသုံးစွဲအတွက် '
                  'လွယ်ကူပြီး အဆင်ပြေသော ဝန်ဆောင်မှုတစ်ခုကို ပံ့ပိုးပေးရန် ရည်မှန်းထားပါသည်။',
                  style: TextStyle(fontSize: 13, color: AppColors.slate600),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _cardHeader(
                  Icons.description,
                  AppColors.violet,
                  'စည်းကမ်းချက်များ',
                  'ဝန်ဆောင်မှုကို အသုံးပြုရာတွင်',
                ),
                const SizedBox(height: 14),
                _condition(
                  '၁။ ဤ app သည် ရန်ကုန်မြို့တော် အများပြည်သူ ကားလိုင်း (YBS) အချက်အလက်များကို လွယ်ကူစွာ ရှာဖွေနိုင်ရန် ရည်ရွယ်ပါသည်။',
                ),
                _condition(
                  '၂။ လမ်းကြောင်း၊ အချိန်၊ ကားလိုင်းအချက်အလက်များသည် ခန့်မှန်းချက်သာ ဖြစ်ပြီး တကယ့်အခြေအနေနှင့် ကွဲလွဲနိုင်ပါသည်။',
                ),
                _condition(
                  '၃။ အသုံးပြုသူများသည် မိမိတာဝန်ခံချက်ဖြင့် အသုံးပြုရမည့် ဝန်ဆောင်မှုဖြစ်ပါသည်။',
                ),
                _condition(
                  '၄။ အချက်အလက်မှားယွင်းပါက အကြံပြုချက်ပေးပို့ရန် တိုက်တွန်းအပ်ပါသည်။',
                ),
                _condition(
                  '၅။ App မှ ရရှိနိုင်သော အချက်အလက်များကို ကိုယ်တိုက်မှတ်ထားပြီး အခြားဝန်ဆောင်မှုများနှင့် မျှဝေပါ။',
                ),
                _condition(
                  '၆။ သတိပေးချက် မှတ်တိုင်နှင့် အခြေအနေကို အသုံးပြုသူများအနေနဲ့ မိမိတာဝန်ခံချက် ဖြင့် အသုံးပြုပါ။',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _condition(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 6),
          child: Icon(Icons.circle, size: 6, color: AppColors.slate400),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 13, color: AppColors.slate600),
          ),
        ),
      ],
    ),
  );
}

// ---------------- About Software ----------------
class _AboutSection extends StatelessWidget {
  const _AboutSection();
  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'ဆော့ဝဲအကြောင်း',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.info_outline,
              AppColors.primary,
              'About Software',
              'YBS AI အကြောင်း',
            ),
            const SizedBox(height: 16),
            _kv('App Name', 'YBS AI'),
            _kv('Version', AppConfig.appVersion),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _checkForUpdate(context),
                icon: const Icon(Icons.system_update, size: 18),
                label: const Text('Version အသစ် စစ်ရန်'),
              ),
            ),
            const SizedBox(height: 6),
            _kv('Platform', 'Flutter (Android / iOS / Web)'),
            _kv('Developer', 'Arkar Yan'),
            _kv('Contact', 'info@arkaryan.net'),
            _link('Website', 'https://www.arkaryan.net/'),
            _link('Facebook', 'https://www.facebook.com/share/1d9kEym9Wq/'),
            _link('TikTok', 'https://www.tiktok.com/@ybs.ai.mm'),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.amber),
                onPressed: () => launchUrl(
                  Uri.parse(
                    'https://play.google.com/store/apps/details?id=net.arkaryan.ybs_ai',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.star_rate_rounded),
                label: const Text('Play Store မှာ Rate ပေးမည်'),
              ),
            ),
            const SizedBox(height: 14),
            const Divider(),
            const SizedBox(height: 14),
            const Text(
              'YBS AI သည် ရန်ကုန်မြို့ရှိ အများပြည်သူ ကားလိုင်းများကို လမ်းကြောင်းရှာဖွေခြင်း၊ '
              'မြေပုံကြည့်ရှုခြင်း၊ အချိန်နှင့်အလိုက် ကားရောက်မည့်ခန့်မှန်းချက်နှင့် သတိပေးစနစ်များ ပါဝင်သော '
              'အခမဲ့ ဝန်ဆောင်မှု ဖြစ်ပါသည်။',
              style: TextStyle(fontSize: 13, color: AppColors.slate600),
            ),
            const SizedBox(height: 12),
            const Text(
              'ဤ app သည် လူမှုရေးရာ၊ ကျန်းမာရေး၊ ပညာရေး နှင့် အခြားအခင်းအကျင်းများအတွက် '
              'လမ်းကြောင်းရှာဖွေရန် အသုံးပြုနိုင်ပါသည်။ လမ်းကြောင်းများသည် မကြာခဏပြောင်းလဲပါသည်။ '
              'အချက်အလက်များသည် ခန့်မှန်းချက်သာဖြစ်ပါသည်။',
              style: TextStyle(fontSize: 13, color: AppColors.slate600),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Privacy Policy ----------------
class _PrivacySection extends StatelessWidget {
  const _PrivacySection();
  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'ကိုယ်ရေးအချက်အလက် မူဝါဒ',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.privacy_tip,
              AppColors.emerald,
              'ကိုယ်ရေးအချက်အလက် မူဝါဒ',
              'ဒေတာသိုလှောင်မှုနှင့် လုံခြုံရေး',
            ),
            const SizedBox(height: 14),
            _privacy(
              'ကားလိုင်းနှင့် မှတ်တိုင်အချက်အလက်များကို offline အသုံးပြုနိုင်ရန် ဖုန်းထဲတွင် သိမ်းထားပါသည်။',
            ),
            _privacy(
              'Favorite၊ saved trip နှင့် recent search များကို ဖုန်းထဲတွင်သာ သိမ်းထားပြီး Settings မှ ဖျက်နိုင်ပါသည်။',
            ),
            _privacy(
              'Location permission မတောင်းမီ app ထဲတွင် အသုံးပြုပုံကို ရှင်းပြပြီး သဘောတူညီချက် တောင်းပါသည်။ Near Me၊ map၊ live tracking၊ လမ်းလျှောက်လမ်းညွှန်နှင့် Arrival Alert အတွက် သင့်ဖုန်း၏ တိကျသော location ကို အသုံးပြုပါသည်။ GPS ကို server သို့ မပို့၊ မရောင်း၊ third party နှင့် မမျှဝေပါ။',
            ),
            _privacy(
              'Arrival Alert ကို သင်ကိုယ်တိုင် ဖွင့်ထားချိန်တွင်သာ app နောက်ကွယ်နှင့် screen ပိတ်ထားချိန်၌ background location service အလုပ်လုပ်ပြီး alert ပြီးလျှင် ရပ်ပေးပါသည်။',
            ),
            _privacy(
              'App သည် API/server သို့ မည်သည့်အချက်အလက်မှ မပို့ပါ — လုပ်ဆောင်ချက်အားလုံး ဖုန်းထဲတွင်သာ (offline) လုပ်ဆောင်ပါသည်။',
            ),
            _privacy(
              'ကိုယ်ရေးအချက်အလက်များကို မရောင်းချပါ။ မေးမြန်းရန် info@arkaryan.net သို့ ဆက်သွယ်နိုင်ပါသည်။',
            ),
            const SizedBox(height: 14),
            const Divider(),
            const SizedBox(height: 14),
            const Text(
              'အပြည့်အစုံကို flutter_app/PRIVACY_POLICY.md တွင် ဖတ်ရှုနိုင်ပါသည်။ Data practice ပြောင်းလဲပါက ဤစာမျက်နှာကို update လုပ်ပါမည်။',
              style: TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _privacy(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Icon(Icons.lock, size: 14, color: AppColors.emerald),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 13, color: AppColors.slate600),
          ),
        ),
      ],
    ),
  );
}

// ---------------- What's New ----------------
class _WhatsNewSection extends StatelessWidget {
  const _WhatsNewSection();
  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: "What's New",
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.auto_awesome,
              const Color(0xFFF59E0B),
              "ဗားရှင်း 4.0.2 မှာ အသစ်ပါတာများ",
              'မောင်ဝါ အမြဲလှုပ်ရှားပြီး အသံ ထွက်ပါတယ်',
            ),
            const SizedBox(height: 16),
            _feature(
              'မောင်ဝါ ကားလေး',
              '3D mascot လေးက သူ့ဘာသာ အမြဲ လှုပ်ရှားနေပြီး နှိပ်လိုက်ရင် ပုံစံ အသစ်တစ်မျိုး ပြောင်းပြပါမယ်။',
            ),
            _feature(
              'UI အသစ်',
              'Pastel cream နောက်ခံ၊ ထောင့်ဝိုင်း card ကြီးများ၊ အောက်ဘက် nav အလယ်မှာ မောင်ဝါ မျက်နှာ ပါလာပါပြီ။',
            ),
            _feature(
              'Assistant အသံ',
              'မောင်ဝါ အဖြေတွေကို မြန်မာအသံဖြင့် ဖတ်ပြပေးပါမယ်။ Assistant ခေါင်းစဉ်မှာ အသံဖွင့်/ပိတ် ရွေးလို့ရပါတယ်။',
            ),
            _feature(
              'မြန်မာအသံ ကြေညာချက်',
              'မှတ်တိုင်ရောက်ပြီ၊ နီးပြီ၊ ဆင်းရမည့်မှတ်တိုင် ရောက်ခါနီးပြီ စသည်တို့ကို အသံဖြင့် ကြေညာပါမယ်။ Settings မှာ ပိတ်လို့ ရပါတယ်။',
            ),
            _feature(
              'ကား + ရထား လမ်းကြောင်း',
              'ကား+ရထား ပေါင်းရှာလို့ ရပါတယ်။',
            ),
            _feature(
              'ခရီးစပါ — အကုန် Auto',
              'ခရီးစပါ နှိပ်ရင် GPS၊ မြေပုံ location၊ သတိပေးချက် အကုန် auto ပွင့်ပြီး ရပ်ရင် အကုန် auto ရပ်ပါမယ်။',
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Rating ----------------
class _RatingSection extends StatelessWidget {
  const _RatingSection();
  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'Rate ပေးရန်',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.star_rate_rounded,
              AppColors.amber,
              'App ကို Rate ပေးပါ',
              'သင့်အားပေးမှုက app ကို ဆက်ဖွံ့ဖြိုးဖို့ ကူညီပါတယ်',
            ),
            const SizedBox(height: 16),
            const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.star, color: AppColors.amber, size: 36),
                Icon(Icons.star, color: AppColors.amber, size: 36),
                Icon(Icons.star, color: AppColors.amber, size: 36),
                Icon(Icons.star, color: AppColors.amber, size: 36),
                Icon(Icons.star, color: AppColors.amber, size: 36),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(backgroundColor: AppColors.amber),
                onPressed: () => launchUrl(
                  Uri.parse(
                    'https://play.google.com/store/apps/details?id=net.arkaryan.ybs_ai',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.star_rate_rounded),
                label: const Text('Play Store မှာ Rate ပေးမည်'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Donation ----------------
class _DonationSection extends StatelessWidget {
  const _DonationSection();

  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'Support',
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.primary, AppColors.slate800],
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.auto_awesome,
                    color: Color(0xFFFBBF24),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Support This Project',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'Developer ကို ကော်ဖီတစ်ခွက် ဝယ်တိုက်မလား ☕',
                        style: TextStyle(
                          color: AppColors.slate300,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text(
              'Ads မပါတာမို့ Developer ကို ကော်ဖီတစ်ခွက် ဝယ်တိုက်မလား ☕ YBS AI App ကို အမြဲတမ်း အခမဲ့ သုံးနိုင်အောင်နဲ့ Server စရိတ်တွေအတွက် မိမိတတ်နိုင်သမျှ ပါဝင်ကူညီနိုင်ပါတယ်ခင်ဗျာ။',
              style: TextStyle(
                color: AppColors.slate300,
                fontSize: 13,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 16),
            _payRow(context, 'Kpay', '09446941632', 'Acc = Hmwe Kyu Kyu'),
            const SizedBox(height: 8),
            _payRow(context, 'Wave Pay', '09758430371', 'Acc = Arkar Yan'),
          ],
        ),
      ),
    );
  }

  Widget _payRow(
    BuildContext context,
    String label,
    String number,
    String accountName,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    color: AppColors.slate400,
                    fontSize: 11,
                  ),
                ),
                Text(
                  number,
                  style: const TextStyle(
                    color: Colors.white,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  accountName,
                  style: const TextStyle(
                    color: AppColors.slate400,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: number));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('ကူးယူပြီးပါပြီ')));
            },
            icon: const Icon(Icons.copy, color: AppColors.slate400, size: 18),
          ),
        ],
      ),
    );
  }
}


/// Checks GitHub for the newest release and compares it with the running
/// version. Needs internet; failures are reported plainly.
Future<void> _checkForUpdate(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.showSnackBar(
    const SnackBar(content: Text('Version အသစ် စစ်နေပါတယ်...')),
  );
  try {
    final response = await http
        .get(
          Uri.parse(
            'https://api.github.com/repos/hidecard/yangon-ybs-guide/releases/latest',
          ),
          headers: {'Accept': 'application/vnd.github+json'},
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('Version စစ်မရပါ — internet စစ်ပြီး ထပ်ကြိုးစားပါ။'),
        ),
      );
      return;
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final tag = (data['tag_name'] as String? ?? '').replaceFirst('v', '');
    final url = data['html_url'] as String? ?? '';
    if (tag.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Version အချက်အလက် မရပါ။')),
      );
      return;
    }
    if (_isNewerVersion(tag, AppConfig.appVersion)) {
      if (!context.mounted) return;
      final open = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Version အသစ် ရှိပါတယ်'),
          content: Text(
            'လက်ရှိ version ${AppConfig.appVersion} ဖြစ်ပြီး '
            'version $tag အသစ် ထွက်ထားပါတယ်။',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('နောက်မှ'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Update လုပ်ရန်'),
            ),
          ],
        ),
      );
      if (open == true && url.isNotEmpty) {
        await launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        );
      }
    } else {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'နောက်ဆုံး version ${AppConfig.appVersion} ကို သုံးနေပါတယ်။',
          ),
        ),
      );
    }
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Version စစ်မရပါ — internet စစ်ပြီး ထပ်ကြိုးစားပါ။'),
      ),
    );
  }
}

bool _isNewerVersion(String latest, String current) {
  List<int> parts(String v) =>
      v.split('.').map((e) => int.tryParse(e) ?? 0).toList();
  final a = parts(latest);
  final b = parts(current);
  for (var i = 0; i < a.length || i < b.length; i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}
