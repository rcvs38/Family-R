import 'dart:async';
import 'dart:ui';

import 'package:flutter_background_service/flutter_background_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';

import 'cloud_media.dart';

/// Foreground security shield service.
///
/// Keeps a persistent notification ("Family-R Güvenlik Kalkanı Aktif") and
/// continues live GPS tracking plus family SOS/emergency listening even while
/// the screen is off or the app is in the background.
class BackgroundSecurityService {
  static const String notificationChannelId = 'family_r_shield_service';
  static const int notificationId = 8808;
  static const String notificationTitle = 'Family-R Güvenlik Kalkanı Aktif';
  static const String notificationContent =
      'Canlı GPS ve acil durum dinlemesi aktif';
  static bool _started = false;

  /// Called before [runApp] to initialize the service and request required
  /// Android permissions (FOREGROUND_SERVICE_LOCATION, etc.).
  static Future<void> initialize() async {
    try {
      final service = FlutterBackgroundService();
      await service.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: familyRBackgroundServiceOnStart,
          autoStart: false,
          autoStartOnBoot: true,
          isForegroundMode: true,
          notificationChannelId: notificationChannelId,
          initialNotificationTitle: notificationTitle,
          initialNotificationContent: notificationContent,
          foregroundServiceNotificationId: notificationId,
          foregroundServiceTypes: const [
            AndroidForegroundType.location,
            AndroidForegroundType.dataSync,
          ],
        ),
        iosConfiguration: IosConfiguration(
          autoStart: true,
          onForeground: familyRBackgroundServiceOnStart,
          onBackground: familyRBackgroundServiceOnIosBackground,
        ),
      );
    } catch (_) {}
  }

  static Future<void> init() async {
    try {
      final service = FlutterBackgroundService();
      await service.configure(
        androidConfiguration: AndroidConfiguration(
          onStart: familyRBackgroundServiceOnStart,
          autoStart: true,
          autoStartOnBoot: true,
          isForegroundMode: true,
          notificationChannelId: notificationChannelId,
          initialNotificationTitle: notificationTitle,
          initialNotificationContent: notificationContent,
          foregroundServiceNotificationId: notificationId,
          foregroundServiceTypes: const [
            AndroidForegroundType.location,
            AndroidForegroundType.dataSync,
          ],
        ),
        iosConfiguration: IosConfiguration(
          autoStart: true,
          onForeground: familyRBackgroundServiceOnStart,
          onBackground: familyRBackgroundServiceOnIosBackground,
        ),
      );
    } catch (_) {}
  }

  static Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      await init();
      final service = FlutterBackgroundService();
      final running = await service.isRunning();
      if (!running) {
        await service.startService();
      }
    } catch (_) {}
  }

  static Future<void> stop() async {
    _started = false;
    try {
      FlutterBackgroundService().invoke('stopService');
    } catch (_) {}
  }
}

@pragma('vm:entry-point')
Future<bool> familyRBackgroundServiceOnIosBackground(
  ServiceInstance service,
) async {
  DartPluginRegistrant.ensureInitialized();
  return true;
}

@pragma('vm:entry-point')
void familyRBackgroundServiceOnStart(ServiceInstance service) async {
  DartPluginRegistrant.ensureInitialized();
  const storage = FlutterSecureStorage();
  var lastDuressSent = DateTime.fromMillisecondsSinceEpoch(0);
  StreamSubscription<Position>? positionSub;
  Timer? keepAliveTimer;

  if (service is AndroidServiceInstance) {
    try {
      await service.setAsForegroundService();
      await service.setForegroundNotificationInfo(
        title: BackgroundSecurityService.notificationTitle,
        content: BackgroundSecurityService.notificationContent,
      );
    } catch (_) {}
  }

  // Cloud + emergency listening in the background isolate.
  try {
    await CloudService.init();
    final familyCode = await CloudService.ensureFamilyCode();
    if (familyCode.isNotEmpty) {
      await CloudService.startSosRealtime((sender, note) async {
        try {
          await storage.write(
            key: 'family_r_bg_last_sos',
            value: '$sender|$note|${DateTime.now().toIso8601String()}',
          );
        } catch (_) {}
      });
    }
  } catch (_) {}

  Future<void> startLiveGps() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission != LocationPermission.whileInUse &&
          permission != LocationPermission.always) {
        return;
      }
      await positionSub?.cancel();
      positionSub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      ).listen((position) async {
        final now = DateTime.now();
        final coords =
            '${position.latitude.toStringAsFixed(6)},${position.longitude.toStringAsFixed(6)}';
        try {
          await storage.write(
            key: 'family_r_bg_last_gps',
            value: '$coords|${now.toIso8601String()}',
          );
        } catch (_) {}
        if (service is AndroidServiceInstance) {
          try {
            await service.setForegroundNotificationInfo(
              title: BackgroundSecurityService.notificationTitle,
              content:
                  'Canlı GPS: ${position.latitude.toStringAsFixed(4)}, ${position.longitude.toStringAsFixed(4)}',
            );
          } catch (_) {}
        }
        try {
          final duress = await storage.read(key: 'family_r_duress_active');
          if (duress == '1' &&
              now.difference(lastDuressSent).inSeconds >= 25) {
            lastDuressSent = now;
            await CloudService.sendSOS(
              'Aile Üyesi',
              note: 'DURESS_GPS:$coords',
            );
          }
        } catch (_) {}
      }, onError: (_) {});
    } catch (_) {}
  }

  await startLiveGps();

  // Keep the isolate alive and periodically re-check the GPS listener.
  keepAliveTimer = Timer.periodic(const Duration(seconds: 30), (_) async {
    try {
      if (positionSub == null) {
        await startLiveGps();
      }
    } catch (_) {}
    if (service is AndroidServiceInstance) {
      try {
        final gps = await storage.read(key: 'family_r_bg_last_gps');
        if (gps != null && gps.isNotEmpty) {
          final parts = gps.split('|');
          if (parts.isNotEmpty) {
            await service.setForegroundNotificationInfo(
              title: BackgroundSecurityService.notificationTitle,
              content: 'Canlı GPS: ${parts.first} • Acil durum dinlemesi aktif',
            );
          }
        }
      } catch (_) {}
    }
  });

  service.on('stopService').listen((_) async {
    keepAliveTimer?.cancel();
    await positionSub?.cancel();
    positionSub = null;
    try {
      await CloudService.stopRealtime();
    } catch (_) {}
    await service.stopSelf();
  });
}
