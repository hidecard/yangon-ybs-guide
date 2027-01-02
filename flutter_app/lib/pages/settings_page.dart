import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';
import '../state/app_state.dart';
import '../theme.dart';
import '../services/data_update_service.dart';
import '../services/notify_service.dart';
import '../services/voice_service.dart';
import '../data/daily_tips.dart';
import '../data/emergency_numbers.dart';
import '../data/holidays.dart';
import '../services/app_icon_service.dart';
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
      'အသံ စမ်းရန်၊ Offline အသံ pack ဒေါင်းရန်၊ vibration ဖွင့်/ပိတ်ရန်',
      const _VibrationSection(),
    ),
    _Section(
      Icons.emergency,
      AppColors.rose,
      'အရေးပေါ် နံပါတ်များ',
      'ရဲ 199 · မီးသတ် 191 · လူနာတင် 192 — တစ်ချက်နှိပ် ခေါ်ရန်',
      const _EmergencySection(),
    ),
    _Section(
      Icons.lightbulb_outline,
      AppColors.amber,
      'နေ့စဉ် အကြံလေး',
      'မနက်တိုင်း YBS အကြံလေး notification (ပိတ်ထားသည်)',
      const _DailyTipSection(),
    ),
    _Section(
      Icons.apps,
      AppColors.blue,
      'App Icon ရွေးချယ်မှု',
      'အဝါ / အစိမ်း / အပြာ icon ပြောင်းရန်',
      const _AppIconSection(),
    ),
    _Section(
      Icons.event_available,
      AppColors.amber,
      'ရုံးပိတ်ရက်များ ၂၀၂၆',
      'ပွဲတော်/ရုံးပိတ်ရက် အချိန်ဇယား သတိပေးချက်',
      const _HolidaySection(),
    ),
    _Section(
      Icons.psychology_outlined,
      AppColors.violet,
      'Assistant မှတ်ဉာဏ်',
      'အမြဲသွားနေကျ နေရာများ (ဖုန်းထဲမှာပဲ သိမ်းသည်)',
      const _AssistantMemorySection(),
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
      'အဖွဲ့အစည်းနှင့် စည်းကမ်းချက်များ',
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
      AppColors.emeraldDark,
      'ကိုယ်ရေးအချက်အလက် မူဝါဒ',
      'ဒေတာသိုလှောင်မှုနှင့် လုံခြုံရေး',
      const _PrivacySection(),
    ),
    _Section(
      Icons.auto_awesome,
      AppColors.brandHover,
      "What's New in V3.7.3",
      'ဗားရှင်းသစ် အချက်အလက်များ',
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
      body: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _sections.length + 1,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (_, i) {
          if (i == 0) {
            return const MascotPageHeader(
              title: 'ဆက်တင်များ',
              subtitle: 'အသံ၊ သတိပေးချက်နှင့် App ဆက်တင်များ',
              pose: MascotPose.settings,
            );
          }
          final s = _sections[i - 1];
          return _MenuRow(
            icon: s.icon,
            color: s.color,
            title: s.title,
            subtitle: s.subtitle,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => s.page),
            ),
          );
        },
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
      onTap: onTap,
      child: ExcludeSemantics(
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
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
                  const Icon(Icons.chevron_right, color: AppColors.slate500),
                ],
              ),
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
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: ListView(padding: const EdgeInsets.all(16), children: [child]),
    );
  }
}

Widget _card({required Widget child, Color? color}) => Container(
  padding: const EdgeInsets.all(16),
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
          color: AppColors.brandHover,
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
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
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
      Expanded(
        flex: 2,
        child: Text(
          k,
          style: const TextStyle(fontSize: 12, color: AppColors.slate600),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        flex: 3,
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
      Expanded(
        flex: 2,
        child: Text(
          k,
          style: const TextStyle(fontSize: 12, color: AppColors.slate600),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        flex: 3,
        child: Semantics(
          link: true,
          label: '$k: $url',
          onTap: () =>
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          child: InkWell(
            onTap: () =>
                launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
            child: ConstrainedBox(
              // Link text alone was a ~20dp target.
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  url,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: AppColors.brandHover,
                    decoration: TextDecoration.underline,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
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
  bool _checking = false;
  bool _applying = false;
  DataUpdateCheck? _updateCheck;
  String? _updateResult;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    _cacheSize = await context.read<AppState>().repo.cacheInfo();
    if (mounted) setState(() {});
  }

  Future<void> _checkUpdate() async {
    setState(() {
      _checking = true;
      _updateResult = null;
    });
    final check = await DataUpdateService.instance.check();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _updateCheck = check;
    });
  }

  Future<void> _applyUpdate() async {
    final manifest = _updateCheck?.manifest;
    if (manifest == null) return;
    setState(() => _applying = true);
    final (ok, message) = await DataUpdateService.instance.downloadAndApply(
      manifest,
    );
    if (!mounted) return;
    if (ok) {
      // Refresh app-wide state so every page sees the new data.
      await context.read<AppState>().reloadData();
      if (!mounted) return;
    }
    setState(() {
      _applying = false;
      _updateResult = message;
      if (ok) _updateCheck = null;
    });
    _init();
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
                          color: AppColors.slate500,
                        ),
                      ),
                    ),
                  if (_syncError != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          _syncError!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFFBE123C),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _syncStatus == 'done'
                            ? AppColors.emeraldDark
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
                    'Data အသစ် စစ်ရန်',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'လက်ရှိ data ဗားရှင်း: '
                    '${context.watch<AppState>().repo.activeDataVersion}'
                    '${context.watch<AppState>().repo.usingOverrideData ? ' (download လုပ်ထားသော data)' : ' (app ထဲက data)'}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.slate500,
                    ),
                  ),
                  if (_updateCheck != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _updateCheck!.messageMm,
                        style: const TextStyle(fontSize: 13, height: 1.4),
                      ),
                    ),
                  if (_updateResult != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _updateResult!,
                        style: const TextStyle(fontSize: 13, height: 1.4),
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _checking || _applying ? null : _checkUpdate,
                      icon: _checking
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_download_outlined),
                      label: Text(
                        _checking
                            ? 'စစ်နေပါတယ်...'
                            : 'Data အသစ် ရှိမရှိ စစ်ရန်',
                      ),
                    ),
                  ),
                  if (_updateCheck?.status ==
                      DataUpdateStatus.updateAvailable) ...[
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.emeraldDark,
                        ),
                        onPressed: _applying ? null : _applyUpdate,
                        icon: _applying
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.download_done),
                        label: Text(
                          _applying
                              ? 'Download လုပ်နေပါတယ်...'
                              : 'Data အသစ် Download လုပ်ပြီး သုံးရန်',
                        ),
                      ),
                    ),
                  ],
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
                  final result = await NotifyService.instance.speakTest();
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(result.messageMm)));
                  }
                },
                icon: const Icon(Icons.record_voice_over, size: 18),
                label: const Text('အသံ စမ်းရန်'),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.slate700,
                ),
                // 'app-settings:' is an iOS-only scheme and silently did
                // nothing on Android; use the native notification
                // settings channel (same as the daily-tip section).
                onPressed: () async {
                  final ok = await NotifyService.instance
                      .openNotificationSettings();
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Settings ဖွင့်မရပါ')),
                    );
                  }
                },
                icon: const Icon(Icons.settings, size: 18),
                label: const Text('Settings ကို ဖွင့်မည်'),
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
    if (!value) {
      // Turning it off must also dismiss an overlay already on screen;
      // previously it stayed floating until the trip ended.
      try {
        await FlutterOverlayWindow.closeOverlay();
      } catch (_) {
        // Overlay unavailable (web/iOS/no permission): nothing to close.
      }
    }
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
                labelText: 'ဘယ်လောက်အကွာအဝေးမှာ သတိပေးမလဲ',
                prefixIcon: Icon(Icons.social_distance),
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
                labelText: 'သတိပေးသံပုံစံ',
                prefixIcon: Icon(Icons.notifications_active_outlined),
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
                  color: _voiceEnabled ? AppColors.emerald : AppColors.slate500,
                ),
                title: const Text(
                  'အသံဖြင့် ကြေညာချက်',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'ရောက်တဲ့ မှတ်တိုင်၊ နောက် မှတ်တိုင်၊ ဆင်းရမည့် မှတ်တိုင် ရောက်ခါနီးချိန်တို့ကို တစ်ခါစီ မြန်မာအသံဖြင့် ကြေညာမည်',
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
              runSpacing: 8,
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
    if (mounted) {
      setState(() {
        _enabled = value;
        _loading = false;
      });
    }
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
                  color: _enabled ? AppColors.brand : AppColors.slate500,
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
            const SizedBox(height: 20),
            const _VoiceTestAndPack(),
          ],
        ),
      ),
    );
  }
}

// ---------------- Voice test + offline pack ----------------
class _VoiceTestAndPack extends StatefulWidget {
  const _VoiceTestAndPack();
  @override
  State<_VoiceTestAndPack> createState() => _VoiceTestAndPackState();
}

class _VoiceTestAndPackState extends State<_VoiceTestAndPack> {
  bool _testing = false;
  String? _testResult;
  bool _testOk = false;

  bool _downloading = false;
  bool _cancelled = false;
  VoicePackProgress? _progress;
  int _cacheCount = 0;
  int _cacheBytes = 0;
  String? _packResult;

  @override
  void initState() {
    super.initState();
    _refreshCache();
  }

  Future<void> _refreshCache() async {
    final stats = await VoiceService.instance.cacheStats();
    if (mounted) {
      setState(() {
        _cacheCount = stats.$1;
        _cacheBytes = stats.$2;
      });
    }
  }

  String get _cacheLabel {
    if (_cacheCount == 0) return 'Offline အသံ မဒေါင်းရသေးပါ';
    final mb = _cacheBytes / (1024 * 1024);
    final size = mb >= 1
        ? '${mb.toStringAsFixed(1)} MB'
        : '${(_cacheBytes / 1024).toStringAsFixed(0)} KB';
    return 'ဒေါင်းပြီး အသံ $_cacheCount ခု ($size)';
  }

  Future<void> _runTest() async {
    setState(() {
      _testing = true;
      _testResult = null;
    });
    VoiceTestResult result;
    try {
      result = await VoiceService.instance.testVoice();
    } catch (e) {
      result = VoiceTestResult(
        VoiceOutcome.playbackFailed,
        'online',
        false,
        detail: '$e',
      );
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testOk = result.ok;
      _testResult = result.messageMm;
    });
    _refreshCache();
  }

  Future<void> _downloadPack() async {
    final state = context.read<AppState>();
    final stopNames = state.stops
        .map((s) => s.nameMm.trim())
        .where((name) => name.isNotEmpty)
        .toSet();
    if (stopNames.isEmpty) {
      // Data not loaded yet: downloading only the test phrase and
      // then claiming the pack is ready would be a lie.
      setState(
        () => _packResult =
            'မှတ်တိုင် အချက်အလက် မရသေးပါ — ခဏစောင့်ပြီး ထပ်စမ်းပါ။',
      );
      return;
    }
    final phrases = <String>[
      // Exactly the three spoken forms per stop: arrived, next,
      // destination near. Nothing else is ever announced.
      for (final name in stopNames)
        ...VoiceService.announcementPhrasesForStop(name),
      ...VoiceService.packExtraPhrases,
    ];
    setState(() {
      _downloading = true;
      _cancelled = false;
      _packResult = null;
      _progress = VoicePackProgress(0, phrases.toSet().length, 0, 0);
    });
    VoicePackProgress result;
    try {
      result = await VoiceService.instance.downloadPack(
        phrases,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
        cancelled: () => _cancelled,
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _packResult =
            'ဒေါင်းရာမှာ အမှားဖြစ်ပါတယ် — ဒေါင်းပြီးသားတွေ သိမ်းထားပြီး '
            'ထပ်နှိပ်ရင် ကျန်တာပဲ ဆက်ဒေါင်းပါမယ်။';
      });
      _refreshCache();
      return;
    }
    if (!mounted) return;
    final saved = result.done - result.failed;
    setState(() {
      _downloading = false;
      _packResult = _cancelled
          ? 'ရပ်လိုက်ပါပြီ — ဒေါင်းပြီး $saved/${result.total} ခု '
                'သိမ်းထားပြီး နောက်မှ ဆက်ဒေါင်းနိုင်ပါတယ်။'
          : result.failed == 0
          ? 'Offline အသံ pack အဆင်သင့် ဖြစ်ပါပြီ — '
                'Internet မရှိလည်း ကြေညာချက် အသံ ထွက်ပါမယ်။'
          : 'ဒေါင်းပြီး $saved/${result.total} ခု။ '
                '${result.failed} ခု မအောင်မြင်ပါ — Internet စစ်ပြီး '
                'ထပ်ဒေါင်းပါ။ ဒေါင်းပြီးသားတွေ သိမ်းထားပြီး '
                'ထပ်နှိပ်ရင် ကျန်တာပဲ ဆက်ဒေါင်းပါမယ်။';
    });
    _refreshCache();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        const SizedBox(height: 8),
        const Text(
          'မြန်မာအသံ',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        const Text(
          'အသံ တကယ် ထွက်/မထွက် စမ်းနိုင်ပါတယ်။ Offline အသံ pack ကို '
          'ကြိုဒေါင်းထားရင် Internet မရှိချိန်မှာပါ မှတ်တိုင် ကြေညာချက် '
          'အသံ ထွက်ပါမယ်။ ကြေညာချက် ဖွင့်/ပိတ်ရန်မှာ Arrival Alert '
          'စိတ်ကြိုက်ဆက်တင်တွင် ရှိပါတယ်။',
          style: TextStyle(fontSize: 12, color: AppColors.slate500),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.brand),
            onPressed: _testing ? null : _runTest,
            icon: _testing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.record_voice_over),
            label: Text(_testing ? 'အသံ ဖွင့်နေပါတယ်...' : 'အသံ စမ်းရန်'),
          ),
        ),
        if (_testResult != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _testOk ? AppColors.emeraldLight : AppColors.amberLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _testResult!,
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Text(
          _cacheLabel,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
        ),
        if (_downloading && progress != null) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(value: progress.fraction),
          const SizedBox(height: 6),
          Text(
            'ဒေါင်းနေပါတယ် ${progress.done}/${progress.total} '
            '(${(progress.fraction * 100).toStringAsFixed(0)}%)'
            '${progress.failed > 0 ? ' · မအောင်မြင် ${progress.failed} ခု' : ''}',
            style: const TextStyle(fontSize: 12, color: AppColors.slate500),
          ),
        ],
        if (_packResult != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _packResult!,
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
          ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _downloading ? null : _downloadPack,
                icon: const Icon(Icons.download_for_offline_outlined),
                label: const Text('Offline အသံ pack ဒေါင်းရန်'),
              ),
            ),
            if (_downloading) ...[
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: _cancelled
                    ? null
                    : () => setState(() => _cancelled = true),
                child: Text(_cancelled ? 'ရပ်နေပါတယ်...' : 'ရပ်ရန်'),
              ),
            ],
          ],
        ),
        if (!_downloading && _cacheCount > 0)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () async {
                await VoiceService.instance.clearCache();
                if (mounted) {
                  setState(() => _packResult = 'အသံ cache ရှင်းပြီးပါပြီ။');
                }
                _refreshCache();
              },
              icon: const Icon(Icons.delete_outline, size: 16),
              label: const Text('အသံ cache ရှင်းရန်'),
            ),
          ),
      ],
    );
  }
}

// ---------------- Emergency numbers (36) ----------------
class _EmergencySection extends StatelessWidget {
  const _EmergencySection();

  Future<void> _dial(BuildContext context, EmergencyNumber e) async {
    final opened = await launchUrl(e.dialUri);
    if (!opened && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('ဖုန်းခေါ် app ဖွင့်မရပါ')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'အရေးပေါ် နံပါတ်များ',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.emergency,
              AppColors.rose,
              'အရေးပေါ် ဖုန်းနံပါတ်များ',
              'နှိပ်ရင် ဖုန်းခေါ်တဲ့ app ပွင့်လာပါမယ်၊ ခေါ်မခေါ် ကိုယ်တိုင် အတည်ပြုရပါမယ်',
            ),
            const SizedBox(height: 14),
            for (final e in kEmergencyNumbers) ...[
              Container(
                decoration: BoxDecoration(
                  color: AppColors.bg,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Material(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    leading: const Icon(Icons.call, color: Color(0xFFBE123C)),
                    title: Text(
                      e.labelMm,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(e.number),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _dial(context, e),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------- Daily tip notification (37) ----------------
class _DailyTipSection extends StatefulWidget {
  const _DailyTipSection();
  @override
  State<_DailyTipSection> createState() => _DailyTipSectionState();
}

class _DailyTipSectionState extends State<_DailyTipSection>
    with WidgetsBindingObserver {
  bool _enabled = false;
  bool _loading = true;
  bool _denied = false;
  bool _pendingEnable = false;
  String? _status;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from system Settings: if permission was granted there,
  // finish enabling without making the user toggle again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pendingEnable) {
      _finishEnable();
    }
  }

  Future<void> _finishEnable() async {
    final granted = await NotifyService.instance.notificationsEnabled();
    if (!granted) return;
    final ok = await NotifyService.instance.scheduleDailyTips();
    await LocalStore.instance.setDailyTipEnabled(ok);
    if (!mounted) return;
    setState(() {
      _enabled = ok;
      _denied = !ok;
      _pendingEnable = !ok;
      _status = ok
          ? 'ဖွင့်ပြီးပါပြီ — မနက် ၈ နာရီတိုင်း အကြံလေး ရောက်ပါမယ်'
          : 'Notification permission မရသေးပါ';
    });
  }

  Future<void> _load() async {
    final value = await LocalStore.instance.dailyTipEnabled();
    if (mounted) {
      setState(() {
        _enabled = value;
        _loading = false;
      });
    }
  }

  Future<void> _setEnabled(bool value) async {
    setState(() {
      _enabled = value;
      _status = null;
    });
    if (value) {
      final granted = await NotifyService.instance.requestPermission();
      final ok = granted && await NotifyService.instance.scheduleDailyTips();
      await LocalStore.instance.setDailyTipEnabled(ok);
      if (!mounted) return;
      setState(() {
        _enabled = ok;
        _denied = !ok;
        _pendingEnable = !ok;
        _status = ok
            ? 'ဖွင့်ပြီးပါပြီ — မနက် ၈ နာရီတိုင်း အကြံလေး ရောက်ပါမယ်'
            : 'Notification permission မရလို့ မဖွင့်နိုင်ပါ။ အောက်ခလုတ်နှိပ်ပြီး ဖုန်း Settings မှာ YBS AI notification ခွင့်ပြုပေးပါ';
      });
    } else {
      _denied = false;
      _pendingEnable = false;
      await LocalStore.instance.setDailyTipEnabled(false);
      await NotifyService.instance.cancelDailyTips();
      if (mounted) setState(() => _status = 'ပိတ်ပြီးပါပြီ');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'နေ့စဉ် အကြံလေး',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.lightbulb_outline,
              AppColors.amber,
              'နေ့စဉ် YBS အကြံလေး',
              'မနက် ၈ နာရီတိုင်း အသုံးဝင် အကြံလေး တစ်ခု ပို့ပေးပါမယ်',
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
                  _enabled
                      ? Icons.notifications_active
                      : Icons.notifications_off_outlined,
                  color: _enabled ? AppColors.amber : AppColors.slate500,
                ),
                title: const Text(
                  'နေ့စဉ် အကြံလေး notification',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  _enabled ? 'ဖွင့်ထားသည်' : 'ပိတ်ထားသည် (မူလ)',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 12),
              Text(_status!, style: const TextStyle(fontSize: 12)),
            ],
            if (_denied) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () =>
                    NotifyService.instance.openNotificationSettings(),
                icon: const Icon(Icons.settings_outlined),
                label: const Text('ဖုန်း Settings ဖွင့်ရန်'),
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'ဒီနေ့ အကြံလေး',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              dailyTipForDate(DateTime.now()),
              style: const TextStyle(fontSize: 13, color: AppColors.slate600),
            ),
          ],
        ),
      ),
    );
  }
}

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
      title: 'အဖွဲ့အစည်းနှင့် စည်းကမ်းချက်များ',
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
                  '၅။ App မှ ရရှိနိုင်သော အချက်အလက်များကို ကိုယ်တိုင်မှတ်ထားပြီး အခြားဝန်ဆောင်မှုများနှင့် မျှဝေပါ။',
                ),
                _condition(
                  '၆။ သတိပေးချက် မှတ်တိုင်နှင့် အခြေအနေကို အသုံးပြုသူများအနေနဲ့ မိမိတာဝန်ခံချက်ဖြင့် အသုံးပြုပါ။',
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
          child: Icon(Icons.circle, size: 6, color: AppColors.slate500),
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
              AppColors.brandHover,
              "What's New in V3.7.3",
              'ဗားရှင်းသစ် အချက်အလက်များ',
            ),
            const SizedBox(height: 8),
            const Center(child: Mascot(pose: MascotPose.cool, size: 104)),
            const SizedBox(height: 8),
            _feature(
              'v3.7.3 မြေပုံ မရရင်တောင် သုံးလို့ရအောင် ပြင်ချက်',
              'တခြား YBS app တွေ reference ယူပြီး အသေးစိတ် ပြင်ထားပါတယ်။ '
                  'မြေပုံ source ၅ ခုကို အလှည့်ကျ စမ်းပြီး အလုပ်လုပ်တဲ့ '
                  'source ကို မှတ်ထားပါမယ်၊ tiles လုံးဝ မရရင်တောင် '
                  'လမ်းကြောင်း၊ မှတ်တိုင်နှင့် အမည်များ မြေပုံပေါ်မှာ '
                  'ဆက်မြင်ရပြီး ထပ်စမ်းရန် ခလုတ် ပါပါမယ်။ '
                  'မှတ်တိုင်ရှာရာတွင် အကွာအဝေးနှင့် ဖြတ်သန်းသော '
                  'ကားလိုင်းများ ပြပေးပြီး မတွေ့ရင် အကြောင်းရင်း '
                  'ပြောပြပါမယ်၊ အမည်ရိုက်ပြီး မရွေးဘဲ ရှာရင်လည်း '
                  'အမှန်ဆုံး မှတ်တိုင်ကို အလိုအလျောက် ရွေးပေးပါမယ်။ '
                  'မှတ်တိုင် အသေးစိတ်မှာ မြေပုံနှင့် ဒီက စမည် / '
                  'ဒီကို သွားမည် ခလုတ်များ ပါလာပါတယ်။',
            ),
            _feature(
              'v3.7.2 မြေပုံနှင့် မှတ်တိုင်ရှာဖွေမှု ပြင်ချက်',
              'မြေပုံ မီးခိုးရောင် ဖြစ်နေတာ ပြင်ပြီး လမ်းကြောင်း တစ်ခုလုံး '
                  'တစ်ခါတည်း မြင်ရပါမယ်၊ မှတ်တိုင်အမည် label များ '
                  'မထပ်/မပြတ်တော့ပါ၊ လမ်းကြောင်းမျဉ်း ထောင့်ဖြတ် '
                  'ဆွဲထားတာ မရှိတော့ပါ၊ မှတ်တိုင်ရှာရာတွင် အမည် '
                  'အပိုင်းအစ/နေရာလွတ်/အင်္ဂလိပ်အမည်ဖြင့်ပါ ရှာနိုင်ပြီး '
                  'အနီးဆုံးနှင့် အမှန်ဆုံး ရလဒ် အရင် ပြပါမယ်။',
            ),
            _feature(
              'v3.7.1 UI/UX နှင့် လမ်းကြောင်း တိကျမှု ပြင်ချက်',
              'အနီးဆုံးမှတ်တိုင် ကတ်များ ကျစ်လျစ်ပြီး ထပ်နေတဲ့ မှတ်တိုင် '
                  'မပြတော့ပါ၊ မြေပုံ မှတ်တိုင်အမည်များ မထပ်အောင် '
                  'zoom အလိုက် ပြပါတယ်၊ Trip Mode နောက်မှတ်တိုင်/ကျန် '
                  'အရေအတွက် နေရာတိုင်းမှာ တူညီပါပြီ၊ လမ်းကြောင်း '
                  'ရလဒ်ကတ်များ မပြတ်တော့ပါ။',
            ),
            _feature(
              'v3.7.0 ဒီဇိုင်းအသစ် + Mascot',
              'မျက်နှာပြင်အားလုံး emerald ဒီဇိုင်းအသစ်၊ Home မြေပုံအရင် '
                  'ပုံစံ၊ Trip Mode မှာ နောက်မှတ်တိုင် အကြီးကြီး ပြပေးပြီး '
                  'page တိုင်းမှာ အသက်ဝင်တဲ့ YBS mascot လေး ပါလာပါတယ် — '
                  'နှိပ်ကြည့်ပါ၊ ခုန်ပြီး pose ပြောင်းပါမယ်။ အသံ၊ '
                  'လမ်းကြောင်း တိကျမှုနှင့် feature အားလုံး အရင်အတိုင်းပါ။',
            ),
            _feature(
              'v3.6.6 အသံ ပြန်ပြင်ချက်',
              'အသံ မထွက်တော့တဲ့ ပြဿနာ ပြင်ထားပါတယ် — အသံ လမ်းကြောင်း '
                  'တစ်ခုခု ရပ်နေရင်လည်း ကျန်တာ ဆက်အလုပ်လုပ်ပြီး '
                  'Settings အသံ စမ်းရန်မှာ Route/အကြောင်းရင်း ပြပေးပါတယ်။',
            ),
            _feature(
              'v3.6.5 ပိုကောင်းအောင် ပြင်ဆင်ချက်',
              'Feature အသစ် မဟုတ်ပါ — ရှိပြီးသားတွေကို ပိုမြန်၊ ပိုရှင်း၊ '
                  'အသံ ပိုစိတ်ချရအောင် ပြင်ထားပါတယ်။',
            ),
            _feature(
              'v3.6.4 အသံ ကြေညာချက်',
              'အသံ ထပ်နေ/ထပ်ပြောနေတာ ပြင်ထားပါတယ်။ အခုဆို ရောက်တဲ့ '
                  'မှတ်တိုင်၊ နောက် မှတ်တိုင်၊ ကိုယ်ဆင်းမည့် မှတ်တိုင် '
                  'ရောက်ခါနီးချိန်မှာပဲ တစ်ခါစီ ပြောပါမယ်။',
            ),
            _feature(
              'အသံ စမ်းရန်',
              'Settings → အသံနှင့် Vibration မှာ အသံ တကယ် ထွက်/မထွက် '
                  'စမ်းပြီး ရလဒ် ပြပေးပါတယ်။',
            ),
            _feature(
              'Offline အသံ pack',
              'မှတ်တိုင် ကြေညာချက် အသံတွေ ကြိုဒေါင်းထားရင် Internet '
                  'မရှိလည်း အသံ ထွက်ပါမယ်။',
            ),
            _feature(
              'Data အသစ် စစ်ရန်',
              'Settings → Application Data မှာ လမ်းကြောင်း data အသစ် '
                  'ရှိမရှိ စစ်ပြီး download လုပ်နိုင်ပါတယ်။',
            ),
            _feature(
              'အနီးဆုံး မှတ်တိုင်',
              'Home မှာ သင့်အနီးဆုံး မှတ်တိုင် ၅ ခုနဲ့ လမ်းလျှောက် '
                  'အချိန် ပြပေးပါတယ်။',
            ),
            _feature(
              'Trip Mode မြေပုံ animation',
              'ခရီးသွားနေတုန်း မြေပုံပေါ်က နေရာအမှတ်က ချောချောမွေ့မွေ့ '
                  'ရွေ့ပါမယ်။',
            ),
            _feature(
              'မှတ်တိုင်အနီး နေရာများ',
              'မှတ်တိုင် အသေးစိတ်မှာ ဈေး၊ ဆေးရုံ၊ ကျောင်း၊ ဘဏ် '
                  'အနီးအနား ရှာလို့ရပါတယ်။',
            ),
            _feature(
              'Assistant မေးခွန်း chip များ',
              'တစ်ချက်နှိပ်ရုံနဲ့ မေးခွန်း မေးနိုင်ပါတယ်။',
            ),
            _feature(
              'အရေးပေါ် နံပါတ်များ',
              'Settings မှာ ရဲ 199၊ မီးသတ် 191၊ လူနာတင် 192 '
                  'တစ်ချက်နှိပ် ခေါ်လို့ရပါတယ်။',
            ),
            _feature(
              'နေ့စဉ် အကြံလေး',
              'ဖွင့်ထားရင် မနက်တိုင်း YBS အကြံလေး notification '
                  'ရောက်ပါမယ် (မူလ ပိတ်ထားသည်)။',
            ),
            _feature(
              'လမ်းကြောင်း နှိုင်းယှဉ်ချက်',
              'လမ်းကြောင်း ရွေးချယ်စရာတွေကို အချိန်၊ ပြောင်းစီး၊ '
                  'မှတ်တိုင်၊ လမ်းလျှောက် နှိုင်းယှဉ် ပြပေးပါတယ်။',
            ),
            _feature(
              'မိသားစုဆီ ပို့ရန်',
              'Trip Mode မှာ လက်ရှိ မှတ်တိုင်နဲ့ ကျန်မှတ်တိုင်ကို '
                  'မိသားစုဆီ message ပို့နိုင်ပါတယ် (server မလို)။',
            ),
            _feature(
              'App Icon ရွေးချယ်မှု',
              'Settings မှာ icon အရောင် အဝါ/အစိမ်း/အပြာ ပြောင်းနိုင်ပါတယ်။',
            ),
            _feature(
              'ရုံးပိတ်ရက် သတိပေးချက်',
              'သင်္ကြန် စတဲ့ ရုံးပိတ်ရက် နီးရင် အချိန်ဇယား ကွာနိုင်ကြောင်း '
                  'Home မှာ သတိပေးပါမယ်။',
            ),
            _feature(
              'Assistant မှတ်ဉာဏ်',
              'အမြဲသွားနေကျ လမ်းကြောင်းကို မှတ်ထားပြီး အကြံပြု '
                  'ပေးပါမယ်။ ဖုန်းထဲမှာပဲ သိမ်းပြီး ရှင်းလို့ရပါတယ်။',
            ),
            _feature(
              'App ပိုသေး၊ ပိုမြန်',
              'App size လျှော့ချပြီး ဖွင့်တာ ပိုမြန်အောင် လုပ်ထားပါတယ်။',
            ),
            const Divider(),
            const SizedBox(height: 8),
            const Text(
              "What's new (English): voice test with honest result, "
              'offline voice pack, route-data update check, nearest '
              'stops on Home, smooth Trip Mode map marker, smaller '
              'and faster app, nearby places at stops, Assistant '
              'question chips, emergency numbers, opt-in daily tip '
              'notification, route comparison, '
              'family trip share, app icon choices, holiday schedule '
              'notices, Assistant frequent-route memory.',
              style: TextStyle(fontSize: 12, color: AppColors.slate500),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- App icon choices (48) ----------------
class _AppIconSection extends StatefulWidget {
  const _AppIconSection();
  @override
  State<_AppIconSection> createState() => _AppIconSectionState();
}

class _AppIconSectionState extends State<_AppIconSection> {
  AppIconChoice? _current;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    AppIconService.instance.current().then((c) {
      if (mounted) setState(() => _current = c);
    });
  }

  Future<void> _pick(AppIconChoice choice) async {
    if (_busy || choice == _current) return;
    setState(() => _busy = true);
    final ok = await AppIconService.instance.setIcon(choice);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (ok) _current = choice;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? 'Icon ပြောင်းပြီးပါပြီ။ Home screen မှာ စစ်ကြည့်ပါ။'
              : 'Icon ပြောင်းလို့ မရပါ။ မူလ icon အတိုင်း ထားထားပါတယ်။',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = {
      AppIconChoice.amber: AppColors.amber,
      AppIconChoice.green: AppColors.emerald,
      AppIconChoice.blue: AppColors.blue,
    };
    return SettingsSectionPage(
      title: 'App Icon ရွေးချယ်မှု',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.apps,
              AppColors.blue,
              'App Icon အရောင်',
              'နှိပ်ပြီး ရွေးပါ။ Launcher မှာ ခဏကြာမှ ပြောင်းနိုင်ပါတယ်။',
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final choice in AppIconChoice.values) ...[
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: _current == choice,
                      label: choice.labelMm,
                      onTap: _busy ? null : () => _pick(choice),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: _busy ? null : () => _pick(choice),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          decoration: BoxDecoration(
                            color: colors[choice]!.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _current == choice
                                  ? colors[choice]!
                                  : AppColors.borderLight,
                              width: _current == choice ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                Icons.directions_bus,
                                color: colors[choice],
                                size: 34,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                choice.labelMm,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              // Reserve the check row so selecting an icon
                              // does not make the row jump in height.
                              SizedBox(
                                height: 16,
                                child: _current == choice
                                    ? const Icon(
                                        Icons.check_circle,
                                        size: 16,
                                        color: AppColors.emeraldDark,
                                      )
                                    : null,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (choice != AppIconChoice.values.last)
                    const SizedBox(width: 10),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------- Holidays (52) ----------------
class _HolidaySection extends StatelessWidget {
  const _HolidaySection();
  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final upcoming = upcomingHoliday(now, withinDays: 60);
    return SettingsSectionPage(
      title: 'ရုံးပိတ်ရက်များ ၂၀၂၆',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.event_available,
              AppColors.amber,
              'ရုံးပိတ်ရက် အချိန်ဇယား',
              'ရက်စွဲများ အနီးစပ်ဆုံးသာ ဖြစ်ပြီး တရားဝင် ကြေညာချက်အရ '
                  'ကွာနိုင်ပါတယ်။ ကား/ရထား အချိန်ဇယား ကွာနိုင်ပါတယ်။',
            ),
            if (upcoming != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.amberLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  holidayBannerMm(upcoming, now),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.brandHover,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            for (final h in myanmarHolidays2026)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        h.nameMm,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                    Text(
                      '${h.start.month}/${h.start.day}'
                      '${h.end != h.start ? '–${h.end.month}/${h.end.day}' : ''}'
                      '${h.approximate ? ' (အနီးစပ်ဆုံး)' : ''}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.slate500,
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

// ---------------- Assistant memory (53) ----------------
class _AssistantMemorySection extends StatefulWidget {
  const _AssistantMemorySection();
  @override
  State<_AssistantMemorySection> createState() =>
      _AssistantMemorySectionState();
}

class _AssistantMemorySectionState extends State<_AssistantMemorySection> {
  bool _cleared = false;

  @override
  Widget build(BuildContext context) {
    return SettingsSectionPage(
      title: 'Assistant မှတ်ဉာဏ်',
      child: _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _cardHeader(
              Icons.psychology_outlined,
              AppColors.violet,
              'အမြဲသွားနေကျ နေရာများ',
              'Assistant က သင် အမြဲရှာတဲ့ လမ်းကြောင်းတွေကို မှတ်ထားပြီး '
                  'အကြံပြု chip ပြပေးပါတယ်။ ဒီအချက်အလက်က ဒီဖုန်းထဲမှာပဲ '
                  'ရှိပြီး ဘယ်ကိုမှ မပို့ပါ။',
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: Text(_cleared ? 'ရှင်းပြီးပါပြီ' : 'မှတ်ဉာဏ် ရှင်းရန်'),
                onPressed: _cleared
                    ? null
                    : () async {
                        await LocalStore.instance.clearAssistantMemory();
                        if (mounted) setState(() => _cleared = true);
                      },
              ),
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
            const ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.star, color: AppColors.amber, size: 36),
                  Icon(Icons.star, color: AppColors.amber, size: 36),
                  Icon(Icons.star, color: AppColors.amber, size: 36),
                  Icon(Icons.star, color: AppColors.amber, size: 36),
                  Icon(Icons.star, color: AppColors.amber, size: 36),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                // brandHover: white text on amber is 3.2:1.
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.brandHover,
                ),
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
                    // Dark donation card: slate300, not slate500.
                    color: AppColors.slate300,
                    fontSize: 12,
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
                    color: AppColors.slate300,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '$label နံပါတ် ကူးယူရန်',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: number));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('ကူးယူပြီးပါပြီ')));
            },
            icon: const Icon(Icons.copy, color: AppColors.slate300, size: 18),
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
          content: Text('Version စစ်မရပါ — Internet စစ်ပြီး ထပ်ကြိုးစားပါ။'),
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
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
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
        content: Text('Version စစ်မရပါ — Internet စစ်ပြီး ထပ်ကြိုးစားပါ။'),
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
