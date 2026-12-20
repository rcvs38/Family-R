import 'dart:io';

import 'package:permission_handler/permission_handler.dart';
import 'package:material_ui/material_ui.dart';

/// Kurulum & İzin Sihirbazı (Setup Wizard)
///
/// Uygulama ilk kez kurulduğunda ve/veya Ayarlar →
/// "Kurulum & İzin Sihirbazı" tıklandığında kullanıcının tüm gereken
/// izni tek ekrandan vermesini sağlar.
class SetupWizard extends StatefulWidget {
  const SetupWizard({super.key});

  @override
  State<SetupWizard> createState() => _SetupWizardState();
}

class _SetupWizardState extends State<SetupWizard> {
  bool _locationGranted = false;
  bool _cameraGranted = false;
  bool _micGranted = false;
  bool _notificationGranted = false;
  bool _bluetoothGranted = false;
  bool _pilGranted = false;

  @override
  void initState() {
    super.initState();
    _loadPermissions();
  }

  Future<void> _loadPermissions() async {
    final statuses = await [
      Permission.locationAlways,
      Permission.location,
      Permission.camera,
      Permission.microphone,
      if (Platform.isAndroid) Permission.notification,
      if (Platform.isAndroid) Permission.bluetoothScan,
      if (Platform.isAndroid) Permission.bluetoothConnect,
    ].request();
    if (!mounted) return;
    setState(() {
      _locationGranted =
          statuses[Permission.location]?.isGranted == true ||
              statuses[Permission.locationAlways]?.isGranted == true;
      _cameraGranted = statuses[Permission.camera]?.isGranted == true;
      _micGranted = statuses[Permission.microphone]?.isGranted == true;
      _notificationGranted =
          Platform.isAndroid && statuses[Permission.notification]?.isGranted == true;
      _bluetoothGranted =
          Platform.isAndroid &&
          statuses[Permission.bluetoothScan]?.isGranted == true &&
          statuses[Permission.bluetoothConnect]?.isGranted == true;
    });
    _pilGranted = true; // pil optimizasyonu sadece uyulama ayarı
  }

  Future<void> _requestLocation() async {
    if (!mounted) return;
    await [Permission.locationAlways, Permission.location].request();
    await _loadPermissions();
  }

  Future<void> _requestCamera() async {
    if (!mounted) return;
    await Permission.camera.request();
    await _loadPermissions();
  }

  Future<void> _requestMic() async {
    if (!mounted) return;
    await Permission.microphone.request();
    await _loadPermissions();
  }

  Future<void> _requestNotification() async {
    if (!mounted) return;
    if (Platform.isAndroid) await Permission.notification.request();
    await _loadPermissions();
  }

  Future<void> _requestBluetooth() async {
    if (!mounted) return;
    if (Platform.isAndroid) {
      await Permission.bluetoothScan.request();
      await Permission.bluetoothConnect.request();
    }
    await _loadPermissions();
  }

  Future<void> _openPilOptimization() async {
    if (!mounted) return;
    try {
      await openAppSettings();
    } catch (_) {}
    await _loadPermissions();
  }

  bool get allGranted =>
      _locationGranted &&
      _cameraGranted &&
      _micGranted &&
      _notificationGranted &&
      _bluetoothGranted &&
      _pilGranted;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kurulum & İzin Sihirbazı')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const SizedBox(height: 10),
          _PermissionTile(
            title: 'Konum İzni (Her Zaman / Arka Plan)',
            subtitle: 'Canlı GPS, Geofence ve araç takibi',
            granted: _locationGranted,
            onGranted: _requestLocation,
          ),
          const SizedBox(height: 8),
          _PermissionTile(
            title: 'Kamera İzni',
            subtitle: 'Canlı kamera, belge tarama ve yapay zeka nesne algılama',
            granted: _cameraGranted,
            onGranted: _requestCamera,
          ),
          const SizedBox(height: 8),
          _PermissionTile(
            title: 'Mikrofon İzni',
            subtitle: 'Bas-Konuş sesli telsiz ve çift yönlü görüşme',
            granted: _micGranted,
            onGranted: _requestMic,
          ),
          const SizedBox(height: 8),
          _PermissionTile(
            title: 'Bildirim İzni',
            subtitle: 'Acil SOS alarmı ve güvenlik uyarıları',
            granted: _notificationGranted,
            onGranted: _requestNotification,
          ),
          const SizedBox(height: 8),
          _PermissionTile(
            title: 'Bluetooth & Yakındaki Cihazlar',
            subtitle: 'Araç Bluetooth/OBD-II otomatik tanıma',
            granted: _bluetoothGranted,
            onGranted: _requestBluetooth,
          ),
          const SizedBox(height: 8),
          _PermissionTile(
            title: 'Pil Optimizasyonu / Arka Plan Koruması',
            subtitle: 'Telefon uyku moduna geçse bile güvenlik servisi kapanmasın',
            granted: _pilGranted,
            onGranted: _openPilOptimization,
          ),
          const SizedBox(height: 16),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 16),
            ),
            onPressed: allGranted ? () => Navigator.pop(context, true) : null,
            icon: const Icon(Icons.check_circle),
            label: Text(allGranted
                ? 'Kurulumu Tamamla ve Başla'
                : 'Lütfen tüm izinleri verin'),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

class _PermissionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool granted;
  final VoidCallback onGranted;

  const _PermissionTile({
    required this.title,
    required this.subtitle,
    required this.granted,
    required this.onGranted,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      color: granted ? Colors.green.withValues(alpha: 0.10) : Colors.white10,
      child: ListTile(
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: granted ? Colors.green : Colors.redAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          onPressed: onGranted,
          icon: Icon(granted ? Icons.check : Icons.lock_outline, size: 18),
          label: Text(granted ? 'İzin Verildi' : 'İzin Ver'),
        ),
      ),
    );
  }
}

Future<bool?> showSetupWizard(BuildContext context) {
  return Navigator.push<bool>(
    context,
    MaterialPageRoute(builder: (_) => const SetupWizard()),
  );
}
