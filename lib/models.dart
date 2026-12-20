import 'package:material_ui/material_ui.dart';
import 'localization.dart';

class BgScaffold extends StatelessWidget {
  final Widget child;
  final PreferredSizeWidget? appBar;
  final Widget? floatingActionButton;
  const BgScaffold({super.key, required this.child, this.appBar, this.floatingActionButton});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: appBar,
      floatingActionButton: floatingActionButton,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset('assets/images/bg_green.png', fit: BoxFit.cover),
          Container(color: Colors.black.withValues(alpha: 0.55)),
          SafeArea(child: child),
        ],
      ),
    );
  }
}

Widget glassCard({required Widget child, EdgeInsets? padding, Color? borderColor}) {
  return Container(
    padding: padding ?? const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFF0E2923).withValues(alpha: 0.80),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: borderColor ?? const Color(0xFF2AA8A8).withValues(alpha: 0.5), width: 1.2),
    ),
    child: child,
  );
}

enum ItemCategory { kisi, evIci, evKapisi, araba, laptopPc, cepTelefonu }

/// Legacy hardcoded title that was previously saved as the default indoor
/// camera. It is migrated to the localized "Ev İçi Kamera / Innenkamera /
/// Indoor Camera" name whenever old local data or cloud rows are loaded.
bool isLegacyIndoorCameraTitle(String name) {
  final trimmed = name.trim();
  return trimmed.startsWith('Frankfurt') &&
      trimmed.toLowerCase().contains('ev içi') &&
      trimmed.toLowerCase().contains('kamera');
}

/// Legacy hardcoded default person name ("Ahmet (Çocuk)") that must never be
/// shown anymore. Old records containing it are migrated to the localized
/// generic "Kişi 1 / Person 1" name.
bool isLegacyChildName(String name) {
  final trimmed = name.trim().toLowerCase();
  return trimmed == 'ahmet (çocuk)' || trimmed == 'ahmet (cocuk)';
}

/// Returns the localized generic person name ("Kişi 1" / "Person 1").
String defaultPersonName() =>
    AppLocalizations.instance.t('default_person_name');

/// Replaces the legacy default child name with the localized generic name.
String migrateLegacyChildName(String name) {
  return isLegacyChildName(name) ? defaultPersonName() : name;
}

extension ItemCategoryLabels on ItemCategory {
  String get label {
    switch (this) {
      case ItemCategory.kisi:
        return 'Kişiler';
      case ItemCategory.evIci:
        return 'Ev İçi';
      case ItemCategory.evKapisi:
        return 'Ev Kapısı';
      case ItemCategory.araba:
        return 'Araba';
      case ItemCategory.laptopPc:
        return 'Laptop / PC';
      case ItemCategory.cepTelefonu:
        return 'Cep Telefonu';
    }
  }

  bool get isRemoteDevice =>
      this == ItemCategory.laptopPc || this == ItemCategory.cepTelefonu;
}

/// Parses the "Key: Value" lines (newline or pipe separated) stored in
/// [RegisteredItem.extraInfo].
Map<String, String> parseExtraInfo(String raw) {
  final map = <String, String>{};
  for (final part in raw.split(RegExp(r'\r?\n|\|'))) {
    final idx = part.indexOf(':');
    if (idx <= 0) continue;
    final key = part.substring(0, idx).trim();
    final value = part.substring(idx + 1).trim();
    if (key.isNotEmpty && value.isNotEmpty) map[key] = value;
  }
  return map;
}

String pickExtraValue(Map<String, String> info, List<String> keys) {
  for (final k in keys) {
    final v = info[k];
    if (v != null && v.trim().isNotEmpty) return v.trim();
  }
  return '';
}

String encodeExtraInfo(Map<String, String> info) {
  return info.entries
      .where((e) => e.key.trim().isNotEmpty && e.value.trim().isNotEmpty)
      .map((e) => '${e.key.trim()}: ${e.value.trim()}')
      .join('\n');
}

String getExtraInfoValue(RegisteredItem item, String key) {
  return parseExtraInfo(item.extraInfo)[key]?.trim() ?? '';
}

void setExtraInfoValue(RegisteredItem item, String key, String value) {
  final info = parseExtraInfo(item.extraInfo);
  if (value.trim().isEmpty) {
    info.remove(key);
  } else {
    info[key] = value.trim();
  }
  item.extraInfo = encodeExtraInfo(info);
}

class RegisteredItem {
  String id;
  String name;
  ItemCategory category;
  String subtitle;
  String status;
  double lat;
  double lng;
  int battery;
  String rtspOrPhone;
  String extraInfo;
  bool guardMode;
  double speedLimit;

  RegisteredItem({
    required this.id,
    required this.name,
    required this.category,
    required this.subtitle,
    required this.status,
    required this.lat,
    required this.lng,
    this.battery = 100,
    this.rtspOrPhone = '',
    this.extraInfo = '',
    this.guardMode = false,
    this.speedLimit = 130,
  });

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'category': category.index, 'subtitle': subtitle,
        'status': status, 'lat': lat, 'lng': lng, 'battery': battery,
        'rtspOrPhone': rtspOrPhone, 'extraInfo': extraInfo, 'guardMode': guardMode, 'speedLimit': speedLimit,
      };

  factory RegisteredItem.fromJson(Map<String, dynamic> j) {
    final rawCategory = (j['category'] as num?)?.toInt() ?? 0;
    final category = ItemCategory.values[rawCategory.clamp(0, ItemCategory.values.length - 1)];
    final rawName = (j['name'] ?? '').toString();
    return RegisteredItem(
      id: j['id'].toString(),
      name: migrateLegacyChildName(rawName),
      category: category,
      subtitle: j['subtitle'] ?? '',
      status: j['status'] ?? 'Çevrimiçi',
      lat: (j['lat'] as num?)?.toDouble() ?? 50.1109,
      lng: (j['lng'] as num?)?.toDouble() ?? 8.6821,
      battery: (j['battery'] as num?)?.toInt() ?? 100,
      rtspOrPhone: j['rtspOrPhone'] ?? '',
      extraInfo: j['extraInfo'] ?? '',
      guardMode: j['guardMode'] ?? false,
      speedLimit: (j['speedLimit'] as num?)?.toDouble() ?? 130,
    );
  }
}
