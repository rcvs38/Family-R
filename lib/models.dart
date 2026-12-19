import 'package:material_ui/material_ui.dart';

class BgScaffold extends StatelessWidget {
  final Widget child;
  final PreferredSizeWidget? appBar;
  const BgScaffold({super.key, required this.child, this.appBar});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: appBar,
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

enum ItemCategory { kisi, evIci, evKapisi, araba }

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

  factory RegisteredItem.fromJson(Map<String, dynamic> j) => RegisteredItem(
        id: j['id'], name: j['name'], category: ItemCategory.values[j['category']],
        subtitle: j['subtitle'], status: j['status'],
        lat: (j['lat'] as num).toDouble(), lng: (j['lng'] as num).toDouble(),
        battery: j['battery'] ?? 100, rtspOrPhone: j['rtspOrPhone'] ?? '',
        extraInfo: j['extraInfo'] ?? '', guardMode: j['guardMode'] ?? false,
        speedLimit: (j['speedLimit'] as num?)?.toDouble() ?? 130,
      );
}