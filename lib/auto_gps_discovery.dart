import 'dart:async';
import 'dart:io';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:url_launcher/url_launcher.dart';

import 'cloud_media.dart';
import 'localization.dart';
import 'models.dart';

/// A discovered Bluetooth LE device with its classification.
class _BleDeviceEntry {
  final String id;
  final String name;
  final int rssi;
  final String kind; // obd | car | gps | unknown
  final List<String> serviceUuids;

  const _BleDeviceEntry({
    required this.id,
    required this.name,
    required this.rssi,
    required this.kind,
    required this.serviceUuids,
  });

  bool get isTrackable => kind == 'obd' || kind == 'car' || kind == 'gps';

  ItemCategory get targetCategory =>
      (kind == 'obd' || kind == 'car') ? ItemCategory.araba : ItemCategory.kisi;
}

/// Auto GPS & Vehicle Tracking Center:
/// 1. BLE radar for nearby vehicle systems / OBD-II / GPS trackers
/// 2. Supabase cloud discovery of family devices not yet in the local list
/// 3. Automatic smart-parking & live GPS settings
class AutoGpsDiscoveryScreen extends StatefulWidget {
  final List<RegisteredItem> items;
  final Future<void> Function(RegisteredItem item) onAddItem;
  final Future<void> Function(RegisteredItem item)? onUpdateItem;

  const AutoGpsDiscoveryScreen({
    super.key,
    required this.items,
    required this.onAddItem,
    this.onUpdateItem,
  });

  @override
  State<AutoGpsDiscoveryScreen> createState() => _AutoGpsDiscoveryScreenState();
}

class _AutoGpsDiscoveryScreenState extends State<AutoGpsDiscoveryScreen> {
  static const _storage = FlutterSecureStorage();

  // --- BLE radar state ---
  final Map<String, _BleDeviceEntry> _bleMap = {};
  final Set<String> _savedIds = {};
  final Set<String> _autoSaving = {};
  StreamSubscription<List<ScanResult>>? _scanSub;
  Timer? _scanTimer;
  bool _scanning = false;
  String? _scanError;

  // --- Cloud discovery state ---
  List<RegisteredItem> _cloudNew = [];
  bool _cloudLoading = false;
  String? _cloudNoticeKey;

  // --- Settings state ---
  bool _autoParkEnabled = false;
  bool _speedLimitEnabled = false;
  bool _autoSaveEnabled = false;
  int _intervalSec = 15;
  int _speedLimit = 130;
  bool _settingsLoaded = false;

  // --- Live GPS state ---
  Position? _lastPosition;
  double _currentSpeedKmh = 0;
  bool _locationGranted = false;
  bool _locationDenied = false;
  bool _fetchingPosition = false;
  bool _wasMoving = false;
  Timer? _gpsTimer;
  DateTime _lastSpeedWarning = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSettings();
      _initTracking();
      _loadCloudDevices();
    });
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    _gpsTimer?.cancel();
    _scanSub?.cancel();
    unawaited(() async {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {}
    }());
    super.dispose();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // -------------------------------------------------------------------------
  // Settings persistence
  // -------------------------------------------------------------------------

  Future<void> _loadSettings() async {
    var autoPark = false;
    var speedEnabled = false;
    var autoSave = false;
    var interval = 15;
    var speedLimit = 130;
    try {
      autoPark = (await _storage.read(key: 'auto_gps_auto_park')) == 'true';
      speedEnabled = (await _storage.read(key: 'auto_gps_speed_limit_enabled')) == 'true';
      autoSave = (await _storage.read(key: 'auto_gps_auto_save')) == 'true';
      interval = int.tryParse(await _storage.read(key: 'auto_gps_interval') ?? '') ?? 15;
      speedLimit = int.tryParse(await _storage.read(key: 'auto_gps_speed_limit') ?? '') ?? 130;
    } catch (_) {}
    if (!const [5, 15, 60].contains(interval)) interval = 15;
    if (speedLimit < 30 || speedLimit > 250) speedLimit = 130;
    if (!mounted) return;
    setState(() {
      _autoParkEnabled = autoPark;
      _speedLimitEnabled = speedEnabled;
      _autoSaveEnabled = autoSave;
      _intervalSec = interval;
      _speedLimit = speedLimit;
      _settingsLoaded = true;
    });
    if (_locationGranted) _startGpsTimer();
  }

  Future<void> _writeSetting(String key, String value) async {
    try {
      await _storage.write(key: key, value: value);
    } catch (_) {}
  }

  Future<void> _setAutoPark(bool value) async {
    setState(() => _autoParkEnabled = value);
    await _writeSetting('auto_gps_auto_park', '$value');
  }

  Future<void> _setSpeedLimitEnabled(bool value) async {
    setState(() => _speedLimitEnabled = value);
    await _writeSetting('auto_gps_speed_limit_enabled', '$value');
  }

  Future<void> _setAutoSave(bool value) async {
    setState(() => _autoSaveEnabled = value);
    await _writeSetting('auto_gps_auto_save', '$value');
    if (value) _collectAutoSaveCandidates();
  }

  Future<void> _setInterval(int value) async {
    if (_intervalSec == value) return;
    setState(() => _intervalSec = value);
    await _writeSetting('auto_gps_interval', '$value');
    if (_locationGranted) _startGpsTimer();
  }

  Future<void> _setSpeedLimit(int value) async {
    setState(() => _speedLimit = value);
    await _writeSetting('auto_gps_speed_limit', '$value');
  }

  // -------------------------------------------------------------------------
  // Live GPS, speed warning & smart parking
  // -------------------------------------------------------------------------

  Future<void> _initTracking() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        setState(() {
          _locationDenied = true;
          _locationGranted = false;
        });
        return;
      }
      _locationGranted = true;
      _locationDenied = false;
      await _refreshPosition();
      if (mounted) _startGpsTimer();
    } catch (_) {
      if (mounted) setState(() => _locationDenied = true);
    }
  }

  void _startGpsTimer() {
    _gpsTimer?.cancel();
    _gpsTimer = Timer.periodic(Duration(seconds: _intervalSec), (_) {
      _refreshPosition();
    });
  }

  Future<void> _refreshPosition() async {
    if (_fetchingPosition || !_locationGranted) return;
    _fetchingPosition = true;
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 6),
        ),
      );
      if (!mounted) return;
      final rawSpeed = pos.speed;
      final speedKmh = (rawSpeed.isNaN || rawSpeed < 0) ? 0.0 : rawSpeed * 3.6;
      setState(() {
        _lastPosition = pos;
        _currentSpeedKmh = speedKmh;
      });
      if (_speedLimitEnabled && speedKmh > _speedLimit) {
        final now = DateTime.now();
        if (now.difference(_lastSpeedWarning) > const Duration(seconds: 30)) {
          _lastSpeedWarning = now;
          final l = AppLocalizations.of(context);
          _snack(l.t('auto_gps_speed_warning', {'speed': speedKmh.round().toString()}));
        }
      }
      await _handleParking(pos, speedKmh);
    } catch (_) {
      // Ignore transient GPS errors; the periodic timer will retry.
    } finally {
      _fetchingPosition = false;
    }
  }

  Future<void> _handleParking(Position pos, double speedKmh) async {
    if (speedKmh > 3.0) {
      _wasMoving = true;
      return;
    }
    if (!_wasMoving || speedKmh >= 0.8) return;
    _wasMoving = false;
    if (!_autoParkEnabled) return;
    final car = _findCar();
    if (car == null || !mounted) return;
    car.lat = pos.latitude;
    car.lng = pos.longitude;
    car.status = 'Park Halinde';
    try {
      await widget.onUpdateItem?.call(car);
    } catch (_) {}
    if (mounted) {
      final l = AppLocalizations.of(context);
      _snack(l.t('auto_gps_park_saved', {'name': car.name}));
    }
  }

  RegisteredItem? _findCar() {
    for (final item in widget.items) {
      if (item.category == ItemCategory.araba) return item;
    }
    return null;
  }

  Future<void> _openCarDirections() async {
    final l = AppLocalizations.of(context);
    final car = _findCar();
    if (car == null) {
      _snack(l.t('auto_gps_no_car'));
      return;
    }
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=${car.lat},${car.lng}&travelmode=driving',
    );
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) _snack(l.t('auto_gps_directions_failed'));
  }

  // -------------------------------------------------------------------------
  // BLE radar
  // -------------------------------------------------------------------------

  String _deviceName(ScanResult r) {
    final adv = r.advertisementData.advName.trim();
    if (adv.isNotEmpty) return adv;
    return r.device.platformName.trim();
  }

  String _classify(ScanResult r, String name) {
    final n = name.toLowerCase();
    final uuids = r.advertisementData.serviceUuids.map((g) => g.str.toLowerCase()).join(' ');
    final msd = r.advertisementData.manufacturerData.keys
        .map((k) => k.toRadixString(16))
        .join(' ');
    final sig = '$n $uuids $msd';
    if (RegExp(r'obd|elm\s?327|elm327|vlink|vgate|icar|carista|torque|obdii|autocom|vpecker')
            .hasMatch(sig) ||
        uuids.contains('fff0') ||
        uuids.contains('18f0')) {
      return 'obd';
    }
    if (RegExp(r'\bgps\b|gpstrack|gps-|gps_|tracker|\btrack\b|tile|airtag|smarttag|\bitag\b|finder|beacon|lojac|gotrack')
        .hasMatch(sig)) {
      return 'gps';
    }
    if (RegExp(r'\bcar\b|auto|tesla|bmw|mercedes|benz|audi|volkswagen|\bvw\b|ford|toyota|honda|hyundai|\bkia\b|dashcam|headunit|carkit')
        .hasMatch(sig)) {
      return 'car';
    }
    return 'unknown';
  }

  Future<void> _startScan() async {
    if (_scanning) return;
    final l = AppLocalizations.of(context);
    setState(() => _scanError = null);
    try {
      final supported = await FlutterBluePlus.isSupported;
      if (!supported) {
        if (mounted) setState(() => _scanError = l.t('auto_gps_bt_unsupported'));
        return;
      }
      if (Platform.isAndroid) {
        final statuses = await <ph.Permission>[
          ph.Permission.bluetoothScan,
          ph.Permission.bluetoothConnect,
          ph.Permission.locationWhenInUse,
        ].request();
        final bleOk = (statuses[ph.Permission.bluetoothScan]?.isGranted ?? false) &&
            (statuses[ph.Permission.bluetoothConnect]?.isGranted ?? false);
        if (!bleOk) {
          if (mounted) setState(() => _scanError = l.t('auto_gps_bt_off'));
          return;
        }
      }
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        if (Platform.isAndroid) {
          try {
            await FlutterBluePlus.turnOn(timeout: 8);
          } catch (_) {}
        }
      }
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        try {
          await FlutterBluePlus.adapterState
              .firstWhere((s) => s == BluetoothAdapterState.on)
              .timeout(const Duration(seconds: 4));
        } catch (_) {}
      }
      if (FlutterBluePlus.adapterStateNow != BluetoothAdapterState.on) {
        if (mounted) setState(() => _scanError = l.t('auto_gps_bt_off'));
        return;
      }
      await _scanSub?.cancel();
      _scanSub = FlutterBluePlus.scanResults.listen(
        _onScanResults,
        onError: (Object e) {
          if (mounted) {
            setState(() => _scanError = l.t('auto_gps_bt_error', {'error': '$e'}));
          }
        },
      );
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 20),
        androidUsesFineLocation: true,
        continuousUpdates: true,
      );
      if (!mounted) return;
      setState(() {
        _scanning = true;
        _scanError = null;
      });
      _scanTimer?.cancel();
      _scanTimer = Timer(const Duration(seconds: 20), () {
        unawaited(_stopScan());
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _scanning = false;
          _scanError = l.t('auto_gps_bt_error', {'error': '$e'});
        });
      }
    }
  }

  Future<void> _stopScan() async {
    _scanTimer?.cancel();
    _scanTimer = null;
    try {
      await _scanSub?.cancel();
    } catch (_) {}
    _scanSub = null;
    try {
      await FlutterBluePlus.stopScan();
    } catch (_) {}
    if (mounted) setState(() => _scanning = false);
  }

  void _onScanResults(List<ScanResult> results) {
    if (!mounted) return;
    final l = AppLocalizations.of(context);
    final autoQueue = <_BleDeviceEntry>[];
    setState(() {
      for (final r in results) {
        final id = r.device.remoteId.str;
        final rawName = _deviceName(r);
        final kind = _classify(r, rawName);
        final hasServices = r.advertisementData.serviceUuids.isNotEmpty ||
            r.advertisementData.manufacturerData.isNotEmpty;
        // Skip anonymous noise without any useful signature.
        if (rawName.isEmpty && kind == 'unknown' && !hasServices) continue;
        final shortId = id.length > 6 ? id.substring(id.length - 6) : id;
        final name = rawName.isNotEmpty
            ? rawName
            : '${l.t('auto_gps_ble_id')} $shortId';
        final entry = _BleDeviceEntry(
          id: id,
          name: name,
          rssi: r.rssi,
          kind: kind,
          serviceUuids: r.advertisementData.serviceUuids.map((g) => g.str).toList(),
        );
        _bleMap[id] = entry;
        if (_autoSaveEnabled &&
            entry.isTrackable &&
            !_savedIds.contains(id) &&
            !_autoSaving.contains(id)) {
          if (widget.items.any((i) => i.rtspOrPhone == 'BLE:$id')) {
            _savedIds.add(id);
          } else {
            _autoSaving.add(id);
            autoQueue.add(entry);
          }
        }
      }
    });
    for (final entry in autoQueue) {
      unawaited(_saveBleEntry(entry, auto: true));
    }
  }

  void _collectAutoSaveCandidates() {
    final queue = <_BleDeviceEntry>[];
    for (final entry in _bleMap.values) {
      if (!entry.isTrackable) continue;
      if (_savedIds.contains(entry.id) || _autoSaving.contains(entry.id)) continue;
      if (widget.items.any((i) => i.rtspOrPhone == 'BLE:${entry.id}')) {
        _savedIds.add(entry.id);
        continue;
      }
      _autoSaving.add(entry.id);
      queue.add(entry);
    }
    for (final entry in queue) {
      unawaited(_saveBleEntry(entry, auto: true));
    }
  }

  String _bleItemId(String bleId) {
    final hex = bleId.hashCode.toUnsigned(32).toRadixString(16).padLeft(12, '0');
    return '00000000-0000-4000-8000-${hex.substring(hex.length - 12)}';
  }

  Future<void> _saveBleEntry(_BleDeviceEntry entry, {bool auto = false}) async {
    final l = AppLocalizations.of(context);
    final alreadyInList = widget.items.any((i) => i.id == _bleItemId(entry.id) || i.rtspOrPhone == 'BLE:${entry.id}');
    if (alreadyInList) {
      _autoSaving.remove(entry.id);
      if (!auto && mounted) _snack(l.t('auto_gps_already_saved'));
      return;
    }
    final typeLabel = _kindLabel(l, entry.kind);
    final item = RegisteredItem(
      id: _bleItemId(entry.id),
      name: entry.name,
      category: entry.targetCategory,
      subtitle: '$typeLabel • ${l.t('auto_gps_signal', {'rssi': '${entry.rssi}'})}',
      status: 'Çevrimiçi',
      lat: _lastPosition?.latitude ?? 50.1109,
      lng: _lastPosition?.longitude ?? 8.6821,
      battery: 100,
      rtspOrPhone: 'BLE:${entry.id}',
      extraInfo: '${l.t('auto_gps_ble_id')}: ${entry.id} | ${l.t('auto_gps_signal', {'rssi': '${entry.rssi}'})}',
    );
    try {
      await widget.onAddItem(item);
      _savedIds.add(entry.id);
      if (mounted) {
        setState(() {});
        _snack(l.t(auto ? 'auto_gps_auto_added' : 'auto_gps_saved', {'name': entry.name}));
      }
    } catch (_) {
      // Retry on the next scan result when automatic saving is enabled.
    } finally {
      _autoSaving.remove(entry.id);
    }
  }

  String _kindLabel(AppLocalizations l, String kind) {
    switch (kind) {
      case 'obd':
        return l.t('auto_gps_kind_obd');
      case 'car':
        return l.t('auto_gps_kind_car');
      case 'gps':
        return l.t('auto_gps_kind_gps');
      default:
        return l.t('auto_gps_kind_unknown');
    }
  }

  IconData _kindIcon(String kind) {
    switch (kind) {
      case 'obd':
      case 'car':
        return Icons.directions_car;
      case 'gps':
        return Icons.gps_fixed;
      default:
        return Icons.bluetooth_searching;
    }
  }

  Color _kindColor(String kind) {
    switch (kind) {
      case 'obd':
      case 'car':
        return const Color(0xFFF59E0B);
      case 'gps':
        return const Color(0xFF4ADE80);
      default:
        return const Color(0xFF2AA8A8);
    }
  }

  // -------------------------------------------------------------------------
  // Cloud discovery
  // -------------------------------------------------------------------------

  Future<void> _loadCloudDevices() async {
    if (!mounted) return;
    setState(() {
      _cloudLoading = true;
      _cloudNoticeKey = null;
    });
    if (!CloudService.initialized) {
      if (mounted) {
        setState(() {
          _cloudLoading = false;
          _cloudNoticeKey = 'auto_gps_cloud_empty';
        });
      }
      return;
    }
    // Ensure an anonymous session so cloud queries can run without a phone OTP
    try {
      await CloudService.signInAnonymously();
    } catch (_) {}
    try {
      final cloudItems = await CloudService.fetchFamilyItems();
      if (!mounted) return;
      final l = AppLocalizations.of(context);
      final localIds = widget.items.map((e) => e.id).toSet();
      final localSigs = widget.items.map((e) => '${e.name}|${e.category.index}').toSet();
      final fresh = <RegisteredItem>[];
      for (final item in cloudItems) {
        if (isLegacyIndoorCameraTitle(item.name)) {
          item.name = l.t('default_ev_ici_camera_name');
        }
        if (localIds.contains(item.id)) continue;
        if (localSigs.contains('${item.name}|${item.category.index}')) continue;
        fresh.add(item);
      }
      setState(() {
        _cloudNew = fresh;
        _cloudLoading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _cloudLoading = false;
          _cloudNoticeKey = 'auto_gps_cloud_empty';
        });
      }
    }
  }

  Future<void> _addCloudItem(RegisteredItem item) async {
    final l = AppLocalizations.of(context);
    try {
      await widget.onAddItem(item);
      if (!mounted) return;
      setState(() => _cloudNew.removeWhere((e) => e.id == item.id));
      _snack(l.t('auto_gps_cloud_added', {'name': item.name}));
    } catch (_) {}
  }

  IconData _categoryIcon(ItemCategory c) {
    switch (c) {
      case ItemCategory.kisi:
        return Icons.person;
      case ItemCategory.evIci:
        return Icons.home;
      case ItemCategory.evKapisi:
        return Icons.door_front_door;
      case ItemCategory.araba:
        return Icons.directions_car;
      case ItemCategory.laptopPc:
        return Icons.laptop;
      case ItemCategory.cepTelefonu:
        return Icons.smartphone;
    }
  }

  String _categoryLabel(AppLocalizations l, ItemCategory c) {
    switch (c) {
      case ItemCategory.kisi:
        return l.t('cat_kisi');
      case ItemCategory.evIci:
        return l.t('cat_evIci');
      case ItemCategory.evKapisi:
        return l.t('cat_evKapisi');
      case ItemCategory.araba:
        return l.t('cat_araba');
      case ItemCategory.laptopPc:
        return l.t('cat_laptopPc');
      case ItemCategory.cepTelefonu:
        return l.t('cat_cepTelefonu');
    }
  }

  // -------------------------------------------------------------------------
  // UI
  // -------------------------------------------------------------------------

  Widget _sectionHeader(IconData icon, String title, Color color) {
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 14),
          ),
        ),
      ],
    );
  }

  Widget _bleRow(AppLocalizations l, _BleDeviceEntry e) {
    final saved = _savedIds.contains(e.id) ||
        widget.items.any((i) => i.rtspOrPhone == 'BLE:${e.id}');
    final typeLabel = _kindLabel(l, e.kind);
    final categoryLabel = e.targetCategory == ItemCategory.araba
        ? l.t('cat_araba')
        : l.t('cat_kisi');
    final color = _kindColor(e.kind);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(_kindIcon(e.kind), color: color, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      '$typeLabel • $categoryLabel',
                      style: const TextStyle(fontSize: 10, color: Colors.white70),
                    ),
                    Text(
                      l.t('auto_gps_signal', {'rssi': '${e.rssi}'}),
                      style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerRight,
            child: saved
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.check_circle, size: 16, color: Color(0xFF4ADE80)),
                      const SizedBox(width: 4),
                      Text(
                        l.t('auto_gps_saved_badge'),
                        style: const TextStyle(fontSize: 11, color: Color(0xFF4ADE80)),
                      ),
                    ],
                  )
                : ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      minimumSize: const Size(0, 34),
                    ),
                    onPressed: () => _saveBleEntry(e),
                    icon: const Icon(Icons.add_location_alt, size: 16),
                    label: Text(
                      l.t('auto_gps_save_track'),
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _radarCard(AppLocalizations l) {
    final entries = _bleMap.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    return glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(Icons.radar, l.t('auto_gps_radar_section'), const Color(0xFFF59E0B)),
          const SizedBox(height: 6),
          Text(
            l.t('auto_gps_radar_desc'),
            style: const TextStyle(fontSize: 11, color: Colors.white70),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _scanning ? Colors.redAccent : const Color(0xFFF59E0B),
                  foregroundColor: _scanning ? Colors.white : Colors.black,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                onPressed: _scanning ? _stopScan : _startScan,
                icon: Icon(_scanning ? Icons.stop : Icons.bluetooth_searching, size: 18),
                label: Text(
                  _scanning ? l.t('auto_gps_scan_stop') : l.t('auto_gps_scan_start'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
              ),
              if (_scanning)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFFF59E0B)),
                    ),
                    const SizedBox(width: 6),
                    Text(l.t('auto_gps_scanning'), style: const TextStyle(fontSize: 11)),
                  ],
                ),
            ],
          ),
          if (_scanError != null) ...[
            const SizedBox(height: 8),
            Text(
              _scanError!,
              style: const TextStyle(fontSize: 11, color: Colors.redAccent),
            ),
          ],
          const SizedBox(height: 10),
          if (entries.isEmpty)
            Text(
              l.t('auto_gps_no_devices'),
              style: const TextStyle(fontSize: 11, color: Colors.white60),
            )
          else
            for (final e in entries) _bleRow(l, e),
        ],
      ),
    );
  }

  Widget _cloudCard(AppLocalizations l) {
    return glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(Icons.cloud_sync, l.t('auto_gps_cloud_section'), const Color(0xFF2AA8A8)),
          const SizedBox(height: 6),
          Text(
            l.t('auto_gps_cloud_desc'),
            style: const TextStyle(fontSize: 11, color: Colors.white70),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _cloudLoading ? null : _loadCloudDevices,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(l.t('auto_gps_cloud_refresh')),
            ),
          ),
          if (_cloudLoading) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2AA8A8)),
                ),
                const SizedBox(width: 8),
                Text(l.t('auto_gps_cloud_loading'), style: const TextStyle(fontSize: 12)),
              ],
            ),
          ] else if (_cloudNoticeKey != null) ...[
            const SizedBox(height: 6),
            Text(
              l.t(_cloudNoticeKey!),
              style: const TextStyle(fontSize: 11, color: Colors.amberAccent),
            ),
          ] else if (_cloudNew.isEmpty) ...[
            const SizedBox(height: 6),
            Text(
              l.t('auto_gps_cloud_empty'),
              style: const TextStyle(fontSize: 11, color: Colors.white60),
            ),
          ] else
            for (final item in _cloudNew)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF2AA8A8).withValues(alpha: 0.4)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(_categoryIcon(item.category), color: const Color(0xFF4ADE80), size: 22),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${_categoryLabel(l, item.category)} • ${item.subtitle}',
                                style: const TextStyle(fontSize: 10, color: Colors.white70),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2AA8A8),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          minimumSize: const Size(0, 34),
                        ),
                        onPressed: () => _addCloudItem(item),
                        icon: const Icon(Icons.playlist_add, size: 18),
                        label: Text(
                          l.t('auto_gps_cloud_add'),
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  Widget _settingsCard(AppLocalizations l) {
    final pos = _lastPosition;
    final String liveText;
    if (pos != null) {
      liveText = '${l.t('auto_gps_live_pos', {
            'lat': pos.latitude.toStringAsFixed(5),
            'lng': pos.longitude.toStringAsFixed(5),
          })}\n${l.t('auto_gps_live_speed', {'speed': _currentSpeedKmh.round().toString()})}';
    } else if (_locationDenied) {
      liveText = l.t('auto_gps_permission_needed');
    } else {
      liveText = l.t('auto_gps_live_waiting');
    }
    return glassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionHeader(Icons.tune, l.t('auto_gps_settings_section'), const Color(0xFF4ADE80)),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black26,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF2AA8A8).withValues(alpha: 0.4)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.my_location, color: Color(0xFF2AA8A8), size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.t('auto_gps_live_title'),
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF2AA8A8)),
                      ),
                      const SizedBox(height: 3),
                      Text(liveText, style: const TextStyle(fontSize: 11, color: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF59E0B),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 11),
            ),
            onPressed: _openCarDirections,
            icon: const Icon(Icons.navigation, size: 18),
            label: Text(
              l.t('auto_gps_directions'),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
            ),
          ),
          const SizedBox(height: 6),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            secondary: const Icon(Icons.local_parking, color: Color(0xFF4ADE80), size: 20),
            title: Text(l.t('auto_gps_auto_park'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            subtitle: Text(l.t('auto_gps_auto_park_desc'), style: const TextStyle(fontSize: 10, color: Colors.white60)),
            value: _autoParkEnabled,
            onChanged: _settingsLoaded ? _setAutoPark : null,
          ),
          const Divider(height: 12),
          Text(
            l.t('auto_gps_interval_title'),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final seconds in const [5, 15, 60])
                ChoiceChip(
                  label: Text(
                    l.t('auto_gps_interval_$seconds'),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                  selected: _intervalSec == seconds,
                  selectedColor: const Color(0xFF2AA8A8),
                  labelStyle: TextStyle(
                    color: _intervalSec == seconds ? Colors.black : Colors.white70,
                  ),
                  onSelected: _settingsLoaded ? (_) => _setInterval(seconds) : null,
                ),
            ],
          ),
          const Divider(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            secondary: const Icon(Icons.speed, color: Color(0xFFF59E0B), size: 20),
            title: Text(l.t('auto_gps_speed_limit'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            value: _speedLimitEnabled,
            onChanged: _settingsLoaded ? _setSpeedLimitEnabled : null,
          ),
          if (_speedLimitEnabled) ...[
            Text(
              l.t('auto_gps_speed_limit_value', {'speed': '$_speedLimit'}),
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
            Slider(
              value: _speedLimit.toDouble().clamp(30, 220),
              min: 30,
              max: 220,
              divisions: 38,
              activeColor: const Color(0xFFF59E0B),
              label: '$_speedLimit km/h',
              onChanged: (v) => setState(() => _speedLimit = v.round()),
              onChangeEnd: (v) => _setSpeedLimit(v.round()),
            ),
          ],
          const Divider(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            secondary: const Icon(Icons.save_alt, color: Color(0xFF4ADE80), size: 20),
            title: Text(l.t('auto_gps_auto_save'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
            value: _autoSaveEnabled,
            onChanged: _settingsLoaded ? _setAutoSave : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          l.t('auto_gps_title'),
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          overflow: TextOverflow.ellipsis,
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, kToolbarHeight + 12, 14, 40),
        children: [
          _radarCard(l),
          const SizedBox(height: 12),
          _cloudCard(l),
          const SizedBox(height: 12),
          _settingsCard(l),
        ],
      ),
    );
  }
}
