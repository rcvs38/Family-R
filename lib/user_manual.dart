import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'localization.dart';
import 'models.dart';

const MethodChannel _systemChannel = MethodChannel('com.familyr.family_r/system');
const String kFamilyRPackageName = 'com.familyr.family_r';

/// Opens the Android system "App info" screen for Family-R.
Future<bool> openPhoneAppSettings() async {
  try {
    final result = await _systemChannel.invokeMethod<bool>('openAppSettings');
    if (result == true) return true;
  } catch (_) {}
  try {
    final ok = await launchUrl(
      Uri.parse('package:$kFamilyRPackageName'),
      mode: LaunchMode.externalApplication,
    );
    return ok;
  } catch (_) {
    return false;
  }
}

class UserManualScreen extends StatelessWidget {
  const UserManualScreen({super.key});

  static const List<String> _sectionKeys = [
    '1',
    '2',
    '3',
    '4',
    '5',
    '6',
    '7',
    '8',
    '9',
    '10',
    '11',
    '12',
    '13',
    '14',
    '15',
  ];

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          l.t('manual_title'),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(14, MediaQuery.paddingOf(context).top + kToolbarHeight + 8, 14, 28),
        children: [
          glassCard(
            child: Row(
              children: [
                const Icon(Icons.menu_book, color: Color(0xFF4ADE80), size: 28),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.t('manual_title'),
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l.t('manual_subtitle'),
                        style: const TextStyle(fontSize: 12, color: Colors.white70),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _sectionKeys.length; i++) ...[
            _ManualSectionCard(
              index: i,
              number: _sectionKeys[i],
              titleKey: 'manual_section${_sectionKeys[i]}_title',
              bodyKey: 'manual_section${_sectionKeys[i]}_body',
              showSettingsButton: i == 0,
            ),
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 10),
          for (final n in const ['16', '17', '18']) ...[
            _ManualSectionCard(
              index: 0,
              number: n,
              titleKey: 'manual_section${n}_title',
              bodyKey: 'manual_section${n}_body',
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

class _ManualSectionCard extends StatelessWidget {
  final int index;
  final String number;
  final String titleKey;
  final String bodyKey;
  final bool showSettingsButton;

  const _ManualSectionCard({
    required this.index,
    required this.number,
    required this.titleKey,
    required this.bodyKey,
    this.showSettingsButton = false,
  });

  Future<void> _openSettings(BuildContext context) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await openPhoneAppSettings();
    if (!ok) {
      messenger.showSnackBar(SnackBar(content: Text(l.t('manual_settings_open_failed'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return glassCard(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: PageStorageKey<String>('manual_section_$number'),
          initiallyExpanded: index == 0,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          backgroundColor: Colors.transparent,
          collapsedBackgroundColor: Colors.transparent,
          iconColor: const Color(0xFF4ADE80),
          collapsedIconColor: const Color(0xFF2AA8A8),
          textColor: Colors.white,
          collapsedTextColor: Colors.white,
          shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          collapsedShape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
          title: Text(
            l.t(titleKey),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)),
          ),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l.t(bodyKey),
                style: const TextStyle(fontSize: 13, color: Colors.white, height: 1.45),
              ),
            ),
            if (showSettingsButton) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2AA8A8),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () => _openSettings(context),
                  icon: const Icon(Icons.settings),
                  label: Text(
                    l.t('manual_open_settings'),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
