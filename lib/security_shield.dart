import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:local_auth/local_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'cloud_media.dart';
import 'evidence_storage.dart';
import 'localization.dart';
import 'models.dart';

// ---------------------------------------------------------------------------
// Real-time security shield (root / su, debug traces, malicious links)
// ---------------------------------------------------------------------------

class ShieldStatus {
  final bool rootDetected;
  final List<String> rootBinaries;
  final bool debuggerAttached;
  final bool insecureDebugBuild;
  final List<String> blockedLinks;
  final DateTime? lastScan;

  const ShieldStatus({
    this.rootDetected = false,
    this.rootBinaries = const [],
    this.debuggerAttached = false,
    this.insecureDebugBuild = false,
    this.blockedLinks = const [],
    this.lastScan,
  });

  bool get isSecure => !rootDetected && !debuggerAttached && !insecureDebugBuild;
}

class SecurityShieldService {
  static const MethodChannel _securityChannel =
      MethodChannel('com.familyr.family_r/security');
  static const List<String> _rootPaths = [
    '/system/bin/su',
    '/system/xbin/su',
    '/sbin/su',
    '/su/bin/su',
    '/system/sbin/su',
    '/vendor/bin/su',
    '/data/local/bin/su',
    '/data/local/xbin/su',
    '/system/bin/failsafe/su',
    '/system/app/Superuser.apk',
    '/system/app/SuperSU.apk',
    '/system/app/Kinguser.apk',
  ];

  static final ValueNotifier<ShieldStatus> status =
      ValueNotifier<ShieldStatus>(const ShieldStatus());
  static final List<String> _blockedLinks = [];
  static Timer? _timer;
  static bool _scanning = false;

  static bool isSafeStreamUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty || value.length > 4096) return false;
    final lower = value.toLowerCase();
    if (lower.startsWith('javascript:') ||
        lower.startsWith('file:') ||
        lower.startsWith('data:') ||
        lower.startsWith('vbscript:') ||
        lower.startsWith('content:') ||
        lower.startsWith('intent:')) {
      return false;
    }
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'http' ||
        scheme == 'https' ||
        scheme == 'rtsp' ||
        scheme == 'rtsps' ||
        scheme == 'rtmp' ||
        scheme == 'rtmps';
  }

  static bool isSafeWebUrl(String raw) {
    final value = raw.trim();
    if (value.isEmpty || value.length > 4096) return false;
    final lower = value.toLowerCase();
    if (lower.startsWith('javascript:') ||
        lower.startsWith('file:') ||
        lower.startsWith('data:') ||
        lower.startsWith('vbscript:') ||
        lower.startsWith('intent:')) {
      return false;
    }
    final uri = Uri.tryParse(value);
    if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return false;
    final scheme = uri.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https';
  }

  static void reportBlockedLink(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return;
    final short = value.length > 120 ? '${value.substring(0, 120)}...' : value;
    _blockedLinks.insert(0, short);
    if (_blockedLinks.length > 20) _blockedLinks.removeLast();
    final current = status.value;
    status.value = ShieldStatus(
      rootDetected: current.rootDetected,
      rootBinaries: current.rootBinaries,
      debuggerAttached: current.debuggerAttached,
      insecureDebugBuild: current.insecureDebugBuild,
      blockedLinks: List<String>.unmodifiable(_blockedLinks),
      lastScan: current.lastScan,
    );
  }

  static int _readTracerPid() {
    try {
      final content = File('/proc/self/status').readAsStringSync();
      for (final line in content.split('\n')) {
        if (line.startsWith('TracerPid:')) {
          final value = line.substring('TracerPid:'.length).trim();
          return int.tryParse(value) ?? 0;
        }
      }
    } catch (_) {}
    return 0;
  }

  static Future<void> scan() async {
    if (_scanning) return;
    _scanning = true;
    try {
      final foundRoot = <String>[];
      for (final path in _rootPaths) {
        try {
          if (await File(path).exists()) foundRoot.add(path);
        } catch (_) {}
      }

      bool debuggerConnected = false;
      bool debuggable = false;
      try {
        final result = await _securityChannel.invokeMethod<Map>('getDebugStatus');
        debuggerConnected = result?['debuggerConnected'] == true;
        debuggable = result?['debuggable'] == true;
      } catch (_) {}

      final tracerPid = _readTracerPid();
      var debugBuild = false;
      assert(() {
        debugBuild = true;
        return true;
      }());

      status.value = ShieldStatus(
        rootDetected: foundRoot.isNotEmpty,
        rootBinaries: List<String>.unmodifiable(foundRoot),
        debuggerAttached: debuggerConnected || tracerPid != 0,
        insecureDebugBuild: debuggable || debugBuild,
        blockedLinks: List<String>.unmodifiable(_blockedLinks),
        lastScan: DateTime.now(),
      );
    } finally {
      _scanning = false;
    }
  }

  static void startMonitoring({Duration interval = const Duration(seconds: 6)}) {
    scan();
    _timer ??= Timer.periodic(interval, (_) => scan());
  }

  static void stopMonitoring() {
    _timer?.cancel();
    _timer = null;
  }
}

class SecurityShieldStatusCard extends StatelessWidget {
  const SecurityShieldStatusCard({super.key});

  Widget _row(IconData icon, String title, String subtitle, bool ok) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(ok ? Icons.verified_user : Icons.gpp_bad, color: ok ? const Color(0xFF4ADE80) : Colors.redAccent, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                Text(subtitle, style: const TextStyle(fontSize: 11, color: Colors.white70)),
              ],
            ),
          ),
          Icon(icon, size: 16, color: Colors.white38),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return ValueListenableBuilder<ShieldStatus>(
      valueListenable: SecurityShieldService.status,
      builder: (context, s, _) {
        final secure = s.isSecure && s.blockedLinks.isEmpty;
        final last = s.lastScan;
        final time = last == null
            ? l.t('shield_scanning')
            : '${last.hour.toString().padLeft(2, '0')}:${last.minute.toString().padLeft(2, '0')}:${last.second.toString().padLeft(2, '0')}';
        return glassCard(
          borderColor: secure ? const Color(0xFF4ADE80) : Colors.orangeAccent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.security, color: secure ? const Color(0xFF4ADE80) : Colors.orangeAccent, size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.t('shield_card_title'), style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80), fontSize: 14)),
                        Text(
                          l.t('shield_last_scan', {
                            'time': time,
                            'status': secure ? l.t('shield_secure') : l.t('shield_needs_review'),
                          }),
                          style: TextStyle(fontSize: 11, color: secure ? const Color(0xFF4ADE80) : Colors.orangeAccent),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: l.t('shield_rescan'),
                    onPressed: SecurityShieldService.scan,
                    icon: const Icon(Icons.refresh, color: Color(0xFF2AA8A8)),
                  ),
                ],
              ),
              const Divider(height: 16),
              _row(
                Icons.memory,
                l.t('shield_root_title'),
                s.rootDetected
                    ? l.t('shield_root_found', {'items': s.rootBinaries.join(', ')})
                    : l.t('shield_root_ok'),
                !s.rootDetected,
              ),
              _row(
                Icons.bug_report,
                l.t('shield_debug_title'),
                s.debuggerAttached ? l.t('shield_debug_found') : l.t('shield_debug_ok'),
                !s.debuggerAttached,
              ),
              _row(
                Icons.code,
                l.t('shield_build_title'),
                s.insecureDebugBuild ? l.t('shield_build_debug') : l.t('shield_build_ok'),
                !s.insecureDebugBuild,
              ),
              _row(
                Icons.link_off,
                l.t('shield_link_title'),
                s.blockedLinks.isEmpty
                    ? l.t('shield_link_ok')
                    : l.t('shield_link_blocked', {
                        'count': '${s.blockedLinks.length}',
                        'last': s.blockedLinks.first,
                      }),
                s.blockedLinks.isEmpty,
              ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// App lock modes (None / PIN / Biometric / PIN + Biometric)
// ---------------------------------------------------------------------------

enum AppLockMode { none, pin, biometric, pinBiometric }

extension AppLockModeLabels on AppLockMode {
  String get label {
    switch (this) {
      case AppLockMode.none:
        return 'Hiçbiri (Doğrudan Giriş - Varsayılan)';
      case AppLockMode.pin:
        return 'PİN Kodu ile Giriş';
      case AppLockMode.biometric:
        return 'Parmak İzi / Yüz Tanıma (Biyometrik)';
      case AppLockMode.pinBiometric:
        return 'PİN + Biyometrik Birlikte';
    }
  }

  String get shortLabel {
    switch (this) {
      case AppLockMode.none:
        return 'Kilitsiz';
      case AppLockMode.pin:
        return 'PİN Kodu';
      case AppLockMode.biometric:
        return 'Biyometrik';
      case AppLockMode.pinBiometric:
        return 'PİN + Biyometrik';
    }
  }

  bool get usesPin => this == AppLockMode.pin || this == AppLockMode.pinBiometric;
  bool get usesBiometric => this == AppLockMode.biometric || this == AppLockMode.pinBiometric;
}

class AppLockService {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _modeKey = 'family_r_lock_mode';
  static const String _pinKey = 'family_r_lock_pin';
  static const String _duressKey = 'family_r_duress_pin';

  static Future<AppLockMode> getMode() async {
    try {
      final raw = await _storage.read(key: _modeKey);
      if (raw == null || raw.isEmpty) return AppLockMode.none;
      for (final mode in AppLockMode.values) {
        if (mode.name == raw) return mode;
      }
    } catch (_) {}
    return AppLockMode.none;
  }

  static Future<void> setMode(AppLockMode mode) async {
    await _storage.write(key: _modeKey, value: mode.name);
  }

  static Future<String> getPin() async {
    try {
      return (await _storage.read(key: _pinKey)) ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> setPin(String pin) async {
    await _storage.write(key: _pinKey, value: pin);
  }

  static Future<String> getDuressPin() async {
    try {
      return (await _storage.read(key: _duressKey)) ?? '';
    } catch (_) {
      return '';
    }
  }

  static Future<void> setDuressPin(String pin) async {
    if (pin.isEmpty) {
      await _storage.delete(key: _duressKey);
    } else {
      await _storage.write(key: _duressKey, value: pin);
    }
  }

  static Future<bool> verifyPin(String input) async {
    final pin = await getPin();
    return pin.isNotEmpty && pin == input;
  }

  static Future<bool> verifyDuressPin(String input) async {
    final duress = await getDuressPin();
    return duress.isNotEmpty && duress == input;
  }

  static Future<bool> canUseBiometrics() async {
    try {
      final auth = LocalAuthentication();
      final supported = await auth.isDeviceSupported();
      if (!supported) return false;
      final canCheck = await auth.canCheckBiometrics;
      if (!canCheck) return false;
      final available = await auth.getAvailableBiometrics();
      return available.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> authenticateBiometric(String reason) async {
    try {
      final auth = LocalAuthentication();
      return await auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        sensitiveTransaction: false,
      );
    } catch (_) {
      return false;
    }
  }
}

class IntruderCaptureService {
  static bool _busy = false;

  /// Silently captures a front-camera photo and saves it to
  /// `/storage/emulated/0/Download/Family-R/`.
  static Future<String?> capture() async {
    if (_busy) return null;
    _busy = true;
    CameraController? controller;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return null;
      final front = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );
      controller = CameraController(
        front,
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      final picture = await controller.takePicture();
      final bytes = await File(picture.path).readAsBytes();
      await controller.dispose();
      controller = null;
      final saved = await EvidenceStorage.saveBoth(
        bytes,
        'intruder_${DateTime.now().millisecondsSinceEpoch}.jpg',
        mimeType: 'image/jpeg',
      );
      try {
        await const FlutterSecureStorage().write(
          key: 'family_r_last_intruder_photo',
          value: saved.downloadPath,
        );
      } catch (_) {}
      return saved.downloadPath;
    } catch (_) {
      return null;
    } finally {
      try {
        await controller?.dispose();
      } catch (_) {}
      _busy = false;
    }
  }
}

class DuressService {
  static bool _active = false;
  static StreamSubscription<Position>? _sub;
  static Timer? _stopTimer;
  static DateTime _lastUpdate = DateTime.fromMillisecondsSinceEpoch(0);

  static bool get isActive => _active;

  static Future<void> _sendSos(String prefix, double? lat, double? lng) async {
    if (!CloudService.initialized) return;
    final note = lat != null && lng != null
        ? '$prefix:${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}'
        : '$prefix:konum_yok';
    try {
      await CloudService.sendSOS('Aile Üyesi', note: note);
    } catch (_) {}
  }

  /// Triggers the silent duress workflow: opens the app normally while
  /// sending a hidden high-priority SOS + live GPS updates to the family.
  static Future<void> activate() async {
    if (_active) return;
    _active = true;
    try {
      await const FlutterSecureStorage().write(
        key: 'family_r_duress_active',
        value: '1',
      );
    } catch (_) {}
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      final allowed = perm == LocationPermission.whileInUse || perm == LocationPermission.always;
      if (!allowed) {
        await _sendSos('DURESS_SOS', null, null);
        return;
      }
      try {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(timeLimit: Duration(seconds: 8)),
        );
        await _sendSos('DURESS_SOS', pos.latitude, pos.longitude);
      } catch (_) {
        await _sendSos('DURESS_SOS', null, null);
      }
      _lastUpdate = DateTime.now();
      await _sub?.cancel();
      _sub = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 10),
      ).listen((pos) {
        final now = DateTime.now();
        if (now.difference(_lastUpdate).inSeconds >= 30) {
          _lastUpdate = now;
          unawaited(_sendSos('DURESS_GPS', pos.latitude, pos.longitude));
        }
      }, onError: (_) {});
      _stopTimer?.cancel();
      _stopTimer = Timer(const Duration(minutes: 15), () async {
        _sub?.cancel();
        _sub = null;
        _active = false;
        try {
          await const FlutterSecureStorage().write(
            key: 'family_r_duress_active',
            value: '0',
          );
        } catch (_) {}
      });
    } catch (_) {
      await _sendSos('DURESS_SOS', null, null);
    }
  }
}

// ---------------------------------------------------------------------------
// Lock screen & gate
// ---------------------------------------------------------------------------

class AppLockGate extends StatefulWidget {
  final WidgetBuilder unlockedBuilder;
  final bool forceLock;

  const AppLockGate({
    super.key,
    required this.unlockedBuilder,
    this.forceLock = false,
  });

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> {
  AppLockMode? _mode;
  bool _unlocked = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final mode = await AppLockService.getMode();
    if (!mounted) return;
    setState(() {
      _mode = mode;
      _unlocked = mode == AppLockMode.none;
    });
  }

  @override
  Widget build(BuildContext context) {
    final mode = _mode;
    if (mode == null) {
      return const BgScaffold(
        child: Center(child: CircularProgressIndicator(color: Color(0xFF2AA8A8))),
      );
    }
    if (_unlocked) return widget.unlockedBuilder(context);
    return LockScreen(
      mode: mode,
      onUnlocked: () {
        if (!mounted) return;
        setState(() => _unlocked = true);
      },
    );
  }
}

class LockScreen extends StatefulWidget {
  final AppLockMode mode;
  final VoidCallback onUnlocked;
  const LockScreen({super.key, required this.mode, required this.onUnlocked});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final TextEditingController _pinCtrl = TextEditingController();
  int _failedAttempts = 0;
  bool _busy = false;
  bool _unlocking = false;
  String? _message;
  bool _biometricPrompted = false;

  @override
  void initState() {
    super.initState();
    if (widget.mode.usesBiometric) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_biometricPrompted) _tryBiometric();
      });
    }
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  void _completeUnlock() {
    if (_unlocking) return;
    _unlocking = true;
    widget.onUnlocked();
  }

  Future<void> _tryBiometric() async {
    if (_busy || _unlocking || !widget.mode.usesBiometric) return;
    _biometricPrompted = true;
    setState(() {
      _busy = true;
      _message = null;
    });
    final l = AppLocalizations.of(context);
    final ok = await AppLockService.authenticateBiometric(l.t('lock_bio_test_reason'));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _completeUnlock();
    } else {
      setState(() => _message = widget.mode == AppLockMode.biometric
          ? l.t('lock_screen_err_bio_bio')
          : l.t('lock_screen_err_bio_pin'));
    }
  }

  Future<void> _submitPin() async {
    if (_busy || _unlocking) return;
    final l = AppLocalizations.of(context);
    final input = _pinCtrl.text.trim();
    if (input.isEmpty) return;
    setState(() {
      _busy = true;
      _message = null;
    });

    // Hidden duress PIN: open normally, trigger silent SOS in background.
    final isDuress = await AppLockService.verifyDuressPin(input);
    if (isDuress) {
      unawaited(DuressService.activate());
      if (!mounted) return;
      setState(() => _busy = false);
      _completeUnlock();
      return;
    }

    final isCorrect = await AppLockService.verifyPin(input);
    if (!mounted) return;
    if (isCorrect) {
      setState(() => _busy = false);
      _completeUnlock();
      return;
    }

    _failedAttempts++;
    if (_failedAttempts >= 3) {
      _failedAttempts = 0;
      unawaited(IntruderCaptureService.capture());
    }
    HapticFeedback.mediumImpact();
    setState(() {
      _busy = false;
      _message = l.t('lock_screen_err_pin');
      _pinCtrl.clear();
    });
  }

  String _localizedShortLabel(AppLocalizations l, AppLockMode mode) {
    switch (mode) {
      case AppLockMode.none:
        return l.t('lock_short_none');
      case AppLockMode.pin:
        return l.t('lock_short_pin');
      case AppLockMode.biometric:
        return l.t('lock_short_bio');
      case AppLockMode.pinBiometric:
        return l.t('lock_short_pin_bio');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final mode = widget.mode;
    return BgScaffold(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: glassCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: Image.asset('assets/images/app_logo.png', width: 96, height: 96)),
                const SizedBox(height: 10),
                Text(
                  l.t('lock_screen_title'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  _localizedShortLabel(l, mode),
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Color(0xFF4ADE80)),
                ),
                const SizedBox(height: 14),
                if (mode.usesPin) ...[
                  TextField(
                    controller: _pinCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    maxLength: 8,
                    textAlign: TextAlign.center,
                    autofocus: mode == AppLockMode.pin,
                    onSubmitted: (_) => _submitPin(),
                    decoration: InputDecoration(
                      labelText: l.t('lock_screen_pin_label'),
                      prefixIcon: const Icon(Icons.password),
                      border: const OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2AA8A8),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _busy ? null : _submitPin,
                    icon: const Icon(Icons.lock_open),
                    label: Text(l.t('lock_screen_pin_open'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
                if (mode.usesBiometric) ...[
                  if (mode.usesPin) const SizedBox(height: 10),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4ADE80),
                      side: const BorderSide(color: Color(0xFF4ADE80)),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _busy ? null : _tryBiometric,
                    icon: const Icon(Icons.fingerprint),
                    label: Text(l.t('lock_screen_bio_open'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: 12),
                  const Center(child: CircularProgressIndicator(color: Color(0xFF2AA8A8))),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _message!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
