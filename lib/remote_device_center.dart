import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'cloud_media.dart';
import 'evidence_storage.dart';
import 'models.dart';
import 'offline_map_cache.dart';

const String _osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

List<int> _le16(int v) => [v & 0xFF, (v >> 8) & 0xFF];
List<int> _le32(int v) => [v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF];

String _asciiTr(String input) {
  const map = {
    'ı': 'i', 'İ': 'I', 'ş': 's', 'Ş': 'S', 'ğ': 'g', 'Ğ': 'G',
    'ü': 'u', 'Ü': 'U', 'ö': 'o', 'Ö': 'O', 'ç': 'c', 'Ç': 'C',
  };
  var out = input;
  map.forEach((k, v) => out = out.replaceAll(k, v));
  return out;
}

/// Loud siren alarm generated fully offline as a WAV file (no asset needed).
class AntiTheftService {
  static final AudioPlayer _alarmPlayer = AudioPlayer();
  static bool _alarmPlaying = false;

  static bool get isAlarmPlaying => _alarmPlaying;

  static List<int> _buildAlarmWav() {
    const sampleRate = 44100;
    final samples = <int>[];
    for (var i = 0; i < sampleRate * 2; i++) {
      final t = i / sampleRate;
      final freq = (t * 4).floor().isEven ? 880.0 : 1320.0;
      final value = (math.sin(2 * math.pi * freq * t) * 0.92 * 32767).round();
      samples.add(value & 0xFF);
      samples.add((value >> 8) & 0xFF);
    }
    final dataSize = samples.length;
    final header = BytesBuilder();
    header.add(ascii.encode('RIFF'));
    header.add(_le32(36 + dataSize));
    header.add(ascii.encode('WAVE'));
    header.add(ascii.encode('fmt '));
    header.add(_le32(16));
    header.add(_le16(1)); // PCM
    header.add(_le16(1)); // mono
    header.add(_le32(sampleRate));
    header.add(_le32(sampleRate * 2)); // byte rate
    header.add(_le16(2)); // block align
    header.add(_le16(16)); // bits per sample
    header.add(ascii.encode('data'));
    header.add(_le32(dataSize));
    header.add(samples);
    return header.toBytes();
  }

  static Future<String> _alarmWavPath() async {
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/familyr_loud_alarm.wav');
    if (!await file.exists() || await file.length() == 0) {
      await file.writeAsBytes(_buildAlarmWav(), flush: true);
    }
    return file.path;
  }

  static Future<void> startAlarm() async {
    if (_alarmPlaying) return;
    _alarmPlaying = true;
    try {
      final path = await _alarmWavPath();
      await _alarmPlayer.stop();
      await _alarmPlayer.setReleaseMode(ReleaseMode.loop);
      await _alarmPlayer.setVolume(1.0);
      await _alarmPlayer.play(DeviceFileSource(path));
      HapticFeedback.vibrate();
    } catch (_) {
      for (var i = 0; i < 6; i++) {
        await SystemSound.play(SystemSoundType.alert);
      }
    }
  }

  static Future<void> stopAlarm() async {
    _alarmPlaying = false;
    try {
      await _alarmPlayer.stop();
    } catch (_) {}
  }
}

class _TrackPoint {
  final DateTime time;
  final double lat;
  final double lng;

  const _TrackPoint(this.time, this.lat, this.lng);

  Map<String, dynamic> toJson() => {
        't': time.toIso8601String(),
        'lat': lat,
        'lng': lng,
      };

  static _TrackPoint? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final lat = (raw['lat'] as num?)?.toDouble();
    final lng = (raw['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    final t = DateTime.tryParse(raw['t']?.toString() ?? '') ?? DateTime.now();
    return _TrackPoint(t, lat, lng);
  }
}

/// Remote camera + anti-theft center for "Laptop / PC" and "Cep Telefonu".
class RemoteDeviceCenterScreen extends StatefulWidget {
  final RegisteredItem item;
  final Future<void> Function() onSave;

  const RemoteDeviceCenterScreen({
    super.key,
    required this.item,
    required this.onSave,
  });

  @override
  State<RemoteDeviceCenterScreen> createState() => _RemoteDeviceCenterScreenState();
}

class _RemoteDeviceCenterScreenState extends State<RemoteDeviceCenterScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _serialCtrl = TextEditingController();
  late Map<String, String> _info;
  late int _selectedCamera;
  final List<_TrackPoint> _history = [];
  StreamSubscription<Position>? _positionSub;
  DateTime _lastPersist = DateTime.fromMillisecondsSinceEpoch(0);
  bool _tracking = false;
  bool _sending = false;
  bool _generatingPdf = false;
  String? _lastPdfPath;

  bool get _isPhone => widget.item.category == ItemCategory.cepTelefonu;

  List<String> get _cameras =>
      _isPhone ? const ['Ön Kamera', 'Arka Kamera'] : const ['Webcam'];

  String get _selectedCameraName => _cameras[_selectedCamera.clamp(0, _cameras.length - 1)];

  String _linkKeyFor(String camera) {
    if (camera == 'Ön Kamera') return 'Ön Kamera Linki';
    if (camera == 'Arka Kamera') return 'Arka Kamera Linki';
    return 'Webcam Kamera Linki';
  }

  String get _currentCameraLink {
    final configured = _info[_linkKeyFor(_selectedCameraName)]?.trim() ?? '';
    if (configured.isNotEmpty) return configured;
    return widget.item.rtspOrPhone.trim();
  }

  @override
  void initState() {
    super.initState();
    _info = parseExtraInfo(widget.item.extraInfo);
    _serialCtrl.text = pickExtraValue(_info, const ['Seri No / IMEI', 'Seri No', 'IMEI']);
    _selectedCamera = 0;
    _loadHistory();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _serialCtrl.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final raw = await CloudService.loadTrackHistorySecure(widget.item.id);
    if (raw == null || raw.isEmpty || !mounted) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final loaded = <_TrackPoint>[];
      for (final e in decoded) {
        final p = _TrackPoint.fromJson(e);
        if (p != null) loaded.add(p);
      }
      if (mounted && loaded.isNotEmpty) {
        setState(() {
          _history
            ..clear()
            ..addAll(loaded);
        });
      }
    } catch (_) {}
  }

  Future<void> _persistExtra() async {
    widget.item.extraInfo = encodeExtraInfo(_info);
    await widget.onSave();
  }

  Future<void> _refreshInfo() async {
    _info = parseExtraInfo(widget.item.extraInfo);
    if (mounted) setState(() {});
  }

  void _showMessage(String title, String body) {
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: Text(title, style: const TextStyle(color: Color(0xFF4ADE80))),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tamam')),
        ],
      ),
    );
  }

  Future<void> _editCameraLink() async {
    final key = _linkKeyFor(_selectedCameraName);
    final ctrl = TextEditingController(text: _currentCameraLink);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: Text('$_selectedCameraName Linki', style: const TextStyle(color: Color(0xFF4ADE80))),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'RTSP / WebRTC / HLS / MJPEG Linki',
            hintText: 'rtsp://admin:1234@192.168.1.50:554/stream1',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2AA8A8),
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result == null || !mounted) return;
    setState(() {
      if (result.isEmpty) {
        _info.remove(key);
      } else {
        _info[key] = result;
      }
      widget.item.rtspOrPhone = result;
    });
    await _persistExtra();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$_selectedCameraName linki kaydedildi.')),
      );
    }
  }

  Future<void> _openLiveCamera({String? titleSuffix}) async {
    final link = _currentCameraLink;
    final title = '${widget.item.name} - ${titleSuffix ?? _selectedCameraName}';
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => LiveCameraPlayerScreen(
          title: title,
          streamUrl: link,
          item: widget.item,
          onSave: widget.onSave,
        ),
      ),
    );
    await _refreshInfo();
  }

  Future<void> _scanSnapshot() async {
    await _openLiveCamera(titleSuffix: '$_selectedCameraName (Kanıt Fotoğrafı)');
  }

  Future<bool> _ensureLocationPermission() async {
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    return perm == LocationPermission.whileInUse || perm == LocationPermission.always;
  }

  void _recordPosition(Position pos) {
    if (!mounted) return;
    final point = _TrackPoint(DateTime.now(), pos.latitude, pos.longitude);
    _history.add(point);
    if (_history.length > 250) _history.removeAt(0);
    widget.item.lat = pos.latitude;
    widget.item.lng = pos.longitude;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _mapController.move(LatLng(pos.latitude, pos.longitude), 16);
      } catch (_) {}
    });
    _persistTrack(force: _history.length <= 1);
  }

  void _persistTrack({bool force = false}) {
    final now = DateTime.now();
    if (!force && now.difference(_lastPersist).inSeconds < 5) return;
    _lastPersist = now;
    final raw = jsonEncode(_history.map((p) => p.toJson()).toList());
    unawaited(CloudService.saveTrackHistorySecure(widget.item.id, raw));
    unawaited(widget.onSave());
  }

  Future<void> _refreshCurrentPosition() async {
    if (!await _ensureLocationPermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Konum izni verilmedi.')),
        );
      }
      return;
    }
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 8)),
      );
      _recordPosition(pos);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Anlık GPS konumu alınamadı.')),
        );
      }
    }
  }

  Future<void> _toggleTracking() async {
    if (_tracking) {
      await _positionSub?.cancel();
      _positionSub = null;
      if (mounted) setState(() => _tracking = false);
      return;
    }
    if (!await _ensureLocationPermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Canlı GPS takibi için konum izni gerekli.')),
        );
      }
      return;
    }
    await _refreshCurrentPosition();
    if (!mounted) return;
    _positionSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 5,
      ),
    ).listen(_recordPosition, onError: (_) {});
    setState(() => _tracking = true);
    _showMessage(
      'Canlı GPS Takibi',
      'Hareket geçmişi kaydediliyor. OpenStreetMap üzerinde anlık konum güncelleniyor.',
    );
  }

  Future<void> _openInMaps() async {
    final uri = Uri.parse(
      'https://www.openstreetmap.org/?mlat=${widget.item.lat}&mlon=${widget.item.lng}#map=17/${widget.item.lat}/${widget.item.lng}',
    );
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  Future<void> _sendDeviceCommand(String command, {String message = ''}) async {
    if (_sending) return;
    setState(() => _sending = true);
    final ok = await CloudService.sendDeviceCommand(
      targetItemId: widget.item.id,
      command: command,
      message: message,
    );
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      _showMessage(
        command == 'ALARM' ? '🚨 Uzaktan Alarm Gönderildi' : '🔒 Uzaktan Kilit Komutu Gönderildi',
        command == 'ALARM'
            ? 'Supabase sos_alerts kanalı üzerinden hedef cihaza yüksek sesli alarm komutu iletildi.'
            : 'Supabase sos_alerts kanalı üzerinden hedef cihaza ekran kilidi / kayıp mesajı komutu iletildi.',
      );
    } else {
      _showMessage(
        '⚠️ Komut Gönderilemedi',
        'Supabase bağlantısı veya aile oturumu aktif değil. İnternet bağlantısını kontrol edin.',
      );
    }
  }

  Future<void> _sendAlarmCommand() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('🚨 Uzaktan Yüksek Sesli Alarm', style: TextStyle(color: Colors.redAccent)),
        content: Text('${widget.item.name} cihazında yüksek sesli alarm çaldırılsın mı?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('İptal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Alarmı Çaldır'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _sendDeviceCommand('ALARM', message: 'Uzaktan acil alarm!');
    }
  }

  Future<void> _sendLockCommand() async {
    final msgCtrl = TextEditingController(
      text: 'Bu cihaz kayıp olarak bildirildi. Lütfen bulan kişi ailemizle iletişime geçsin.',
    );
    final message = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('🔒 Uzaktan Ekran Kilitle', style: TextStyle(color: Color(0xFF4ADE80))),
        content: TextField(
          controller: msgCtrl,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Kayıp Mesajı'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, msgCtrl.text.trim()),
            child: const Text('Kilitle & Gönder'),
          ),
        ],
      ),
    );
    msgCtrl.dispose();
    if (message != null) {
      await _sendDeviceCommand('LOCK', message: message);
    }
  }

  Future<void> _saveSerial() async {
    final serial = _serialCtrl.text.trim();
    setState(() {
      if (serial.isEmpty) {
        _info.remove('Seri No / IMEI');
      } else {
        _info['Seri No / IMEI'] = serial;
      }
    });
    await _persistExtra();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Seri No / IMEI kaydedildi.')),
      );
    }
  }

  Future<void> _generateTheftPdf() async {
    if (_generatingPdf) return;
    setState(() => _generatingPdf = true);
    try {
      final pdf = pw.Document();
      final snapshotPath = _info['Kanıt Fotoğrafı'] ?? '';
      pw.ImageProvider? evidenceImage;
      if (snapshotPath.isNotEmpty) {
        final f = File(snapshotPath);
        if (await f.exists()) {
          try {
            evidenceImage = pw.MemoryImage(await f.readAsBytes());
          } catch (_) {}
        }
      }
      final serial = _serialCtrl.text.trim().isNotEmpty
          ? _serialCtrl.text.trim()
          : pickExtraValue(_info, const ['Seri No / IMEI', 'Seri No', 'IMEI']);
      final owner = pickExtraValue(_info, const ['Ad Soyad']);
      final idNo = pickExtraValue(_info, const ['Kimlik/Pasaport No', 'Kimlik', 'Pasaport']);
      final deviceLabel = widget.item.category == ItemCategory.cepTelefonu
          ? 'Cep Telefonu'
          : 'Laptop / PC';
      final now = DateTime.now();
      final dateStr =
          '${now.day.toString().padLeft(2, '0')}.${now.month.toString().padLeft(2, '0')}.${now.year} '
          '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

      pw.Widget row(String label, String value) => pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 5),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.SizedBox(width: 130, child: pw.Text(_asciiTr('$label:'), style: pw.TextStyle(fontWeight: pw.FontWeight.bold))),
                pw.Expanded(child: pw.Text(_asciiTr(value))),
              ],
            ),
          );

      pdf.addPage(
        pw.MultiPage(
          build: (pw.Context ctx) => [
            pw.Header(
              level: 0,
              child: pw.Text(
                'FAMILY-R CALINMA / KAYIP POLIS RAPORU',
                style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold),
              ),
            ),
            pw.SizedBox(height: 6),
            row('Rapor Tarihi', dateStr),
            row('Cihaz', '${widget.item.name} ($deviceLabel)'),
            row('Cihaz Durumu', widget.item.status),
            row('Seri No / IMEI', serial.isNotEmpty ? serial : widget.item.id),
            row('Pil Durumu', '%${widget.item.battery}'),
            row('Son GPS Konumu', '${widget.item.lat.toStringAsFixed(6)}, ${widget.item.lng.toStringAsFixed(6)}'),
            row('Konum Aciklamasi', widget.item.subtitle),
            row('Cihaz Linki', widget.item.rtspOrPhone),
            if (owner.isNotEmpty) row('Sahip / Kullanici', owner),
            if (idNo.isNotEmpty) row('Kimlik No', idNo),
            row('Kayitli Oge No', widget.item.id),
            pw.SizedBox(height: 10),
            pw.Text('Hareket Gecmisi (Son 10 Nokta)', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
            pw.SizedBox(height: 4),
            if (_history.isEmpty)
              pw.Text('Kayitli hareket gecmisi yok.')
            else
              for (final p in _history.reversed.take(10))
                pw.Text(
                  '${p.time.hour.toString().padLeft(2, '0')}:${p.time.minute.toString().padLeft(2, '0')} - '
                  '${p.lat.toStringAsFixed(5)}, ${p.lng.toStringAsFixed(5)}',
                  style: const pw.TextStyle(fontSize: 10),
                ),
            pw.SizedBox(height: 12),
            pw.Text('Kanit Fotografi', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12)),
            pw.SizedBox(height: 6),
            if (evidenceImage != null)
              pw.Container(
                width: 300,
                height: 190,
                child: pw.Image(evidenceImage, fit: pw.BoxFit.contain),
              )
            else
              pw.Text('Kanit fotografi henuz cekilmedi.'),
            pw.SizedBox(height: 12),
            pw.Text(
              'Bu rapor Family-R uygulamasi tarafindan cihazin son GPS konumu, pil durumu, seri numarasi/IMEI bilgisi ve kanit fotografi ile otomatik olusturulmustur. Yetkili polis merkezine teslim edilebilir.',
              style: const pw.TextStyle(fontSize: 10),
            ),
          ],
        ),
      );
      final safeId = widget.item.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final saved = await EvidenceStorage.saveBoth(
        await pdf.save(),
        'FamilyR_Calinma_Raporu_${safeId}_${now.millisecondsSinceEpoch}.pdf',
        mimeType: 'application/pdf',
      );
      if (mounted) setState(() => _lastPdfPath = saved.downloadPath);
      await SharePlus.instance.share(
        ShareParams(
          text: 'Family-R Calinma / Kayip Polis Raporu - ${widget.item.name}\nDosya: ${saved.downloadPath}',
          title: 'Family-R Calinma Raporu',
          files: [XFile(saved.appPath)],
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Polis raporu kaydedildi: ${saved.downloadPath}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('PDF oluşturulamadı: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _generatingPdf = false);
    }
  }

  void _showFullImage(String path) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, title: const Text('Kanıt Fotoğrafı')),
          body: Center(
            child: InteractiveViewer(
              maxScale: 5,
              child: Image.file(File(path), fit: BoxFit.contain),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _testLocalAlarm() async {
    if (AntiTheftService.isAlarmPlaying) {
      await AntiTheftService.stopAlarm();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Yerel alarm durduruldu.')),
      );
    } else {
      await AntiTheftService.startAlarm();
      if (!mounted) return;
      _showMessage('🔊 Yerel Alarm Testi', 'Yüksek sesli alarm çalıyor. Durdurmak için tekrar basın.');
    }
    if (mounted) setState(() {});
  }

  Widget _sectionTitle(IconData icon, String title, {Color color = const Color(0xFF4ADE80)}) {
    return Row(
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 14),
          ),
        ),
      ],
    );
  }

  Marker _mapMarker() {
    return Marker(
      point: LatLng(widget.item.lat, widget.item.lng),
      width: 54,
      height: 54,
      child: const Icon(Icons.location_on, color: Colors.redAccent, size: 44),
    );
  }

  @override
  Widget build(BuildContext context) {
    final link = _currentCameraLink;
    final snapshotPath = _info['Kanıt Fotoğrafı'] ?? '';
    final hasSnapshot = snapshotPath.isNotEmpty && File(snapshotPath).existsSync();
    final historyPoints = _history.map((p) => LatLng(p.lat, p.lng)).toList();

    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('${widget.item.name} - Güvenlik Merkezi'),
      ),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          glassCard(
            borderColor: const Color(0xFF4ADE80),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle(Icons.shield, 'Uzaktan Cihaz Kamerası & Çalınma Koruma Merkezi'),
                const SizedBox(height: 6),
                Text(
                  '${_isPhone ? 'Cep Telefonu' : 'Laptop / PC'} • ${widget.item.name}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Uzaktan canlı kamera + ses dinleme, anlık GPS takip, uzaktan yüksek sesli alarm, ekran kilidi/kayıp mesajı ve polis raporu tek merkezde.',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionTitle(Icons.videocam, 'Uzaktan Kamera İzleme & Ses Dinleme'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (var i = 0; i < _cameras.length; i++)
                      ChoiceChip(
                        label: Text(_cameras[i]),
                        selected: _selectedCamera == i,
                        selectedColor: const Color(0xFF2AA8A8),
                        labelStyle: TextStyle(
                          color: _selectedCamera == i ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                        onSelected: (_) => setState(() => _selectedCamera = i),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  link.isEmpty
                      ? 'Kamera linki tanımlı değil (canlı izlemede otomatik test HLS akışı açılır).'
                      : 'Seçili kamera linki: $link',
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
                if (_isPhone) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() {
                        _selectedCamera = (_selectedCamera + 1) % _cameras.length;
                      }),
                      icon: const Icon(Icons.flip_camera_android, color: Color(0xFF2AA8A8)),
                      label: Text(
                        'Ön / Arka Kamerayı Değiştir (Aktif: $_selectedCameraName)',
                        style: const TextStyle(color: Color(0xFF2AA8A8)),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2AA8A8),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => _openLiveCamera(),
                        icon: const Icon(Icons.play_circle),
                        label: const Text('Canlı İzle & Ses Dinle', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
                      tooltip: 'Kamera Linkini Düzenle',
                      onPressed: _editCameraLink,
                      icon: const Icon(Icons.edit),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF4ADE80),
                    side: const BorderSide(color: Color(0xFF4ADE80)),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                  ),
                  onPressed: _scanSnapshot,
                  icon: const Icon(Icons.photo_camera),
                  label: const Text('Anlık Kanıt Fotoğrafı Çek (Snapshot)'),
                ),
                if (hasSnapshot) ...[
                  const SizedBox(height: 10),
                  GestureDetector(
                    onTap: () => _showFullImage(snapshotPath),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Stack(
                        children: [
                          Image.file(
                            File(snapshotPath),
                            height: 150,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox(height: 60),
                          ),
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text('Tam ekran için dokun', style: TextStyle(fontSize: 10)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: () => _showFullImage(snapshotPath),
                        icon: const Icon(Icons.fullscreen, size: 18),
                        label: const Text('Tam Ekran Görüntüle'),
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          setState(() => _info.remove('Kanıt Fotoğrafı'));
                          await _persistExtra();
                        },
                        icon: const Icon(Icons.delete_outline, size: 18, color: Colors.orangeAccent),
                        label: const Text('Sil', style: TextStyle(color: Colors.orangeAccent)),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionTitle(Icons.gps_fixed, 'Canlı GPS Takip & Hareket Geçmişi'),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: 220,
                    child: FlutterMap(
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter: LatLng(widget.item.lat, widget.item.lng),
                        initialZoom: 15,
                      ),
                      children: [
                        TileLayer(urlTemplate: _osmTileUrl, userAgentPackageName: 'com.familyr.family_r', tileProvider: OfflineMapTileProvider()),
                        if (historyPoints.length > 1)
                          PolylineLayer(
                            polylines: [
                              Polyline(
                                points: historyPoints,
                                strokeWidth: 3,
                                color: const Color(0xFF2AA8A8),
                              ),
                            ],
                          ),
                        MarkerLayer(markers: [_mapMarker()]),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Enlem: ${widget.item.lat.toStringAsFixed(5)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Boylam: ${widget.item.lng.toStringAsFixed(5)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    Text('Pil: %${widget.item.battery}', style: const TextStyle(fontSize: 12, color: Color(0xFF4ADE80))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _tracking ? Colors.redAccent : const Color(0xFF2AA8A8),
                          foregroundColor: _tracking ? Colors.white : Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        onPressed: _toggleTracking,
                        icon: Icon(_tracking ? Icons.stop_circle : Icons.my_location),
                        label: Text(_tracking ? 'Takibi Durdur' : 'Canlı GPS Takibi Başlat'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
                      tooltip: 'Konumu Güncelle',
                      onPressed: _refreshCurrentPosition,
                      icon: const Icon(Icons.refresh),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
                      tooltip: 'Haritada Aç',
                      onPressed: _openInMaps,
                      icon: const Icon(Icons.map),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  'Hareket Geçmişi (${_history.length} nokta)',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF4ADE80)),
                ),
                if (_history.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Henüz hareket kaydı yok. Canlı takibi başlatın.', style: TextStyle(fontSize: 12, color: Colors.white70)),
                  )
                else
                  for (final p in _history.reversed.take(5))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${p.time.hour.toString().padLeft(2, '0')}:${p.time.minute.toString().padLeft(2, '0')}:${p.time.second.toString().padLeft(2, '0')}  '
                        '${p.lat.toStringAsFixed(5)}, ${p.lng.toStringAsFixed(5)}',
                        style: const TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          glassCard(
            borderColor: Colors.redAccent.withValues(alpha: 0.7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionTitle(Icons.security, 'Çalınma / Kayıp Takip Modu (Anti-Theft)', color: Colors.redAccent),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _serialCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Cihaz Seri No / IMEI',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2AA8A8),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                      ),
                      onPressed: _saveSerial,
                      child: const Text('Kaydet'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _sending ? null : _sendAlarmCommand,
                  icon: const Icon(Icons.notifications_active),
                  label: const Text('Uzaktan Yüksek Sesli Alarm Çaldır', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2AA8A8),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _sending ? null : _sendLockCommand,
                  icon: const Icon(Icons.lock),
                  label: const Text('Uzaktan Ekran Kilitle / Kayıp Mesajı Göster', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _generatingPdf ? null : _generateTheftPdf,
                  icon: const Icon(Icons.picture_as_pdf),
                  label: Text(
                    _generatingPdf ? 'PDF Hazırlanıyor...' : 'Çalınma Polis Raporu (PDF) Oluştur & Paylaş',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 6),
                if (_lastPdfPath != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'Kaydedilen rapor: $_lastPdfPath',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF4ADE80)),
                    ),
                  ),
                const Text(
                  'Polis raporu; seri no/IMEI, son GPS koordinatı, pil durumu, hareket geçmişi ve çekilen kanıt fotoğrafını içerir. Alarm ve kilit komutları Supabase sos_alerts üzerinden aile cihazlarına anında iletilir. Kanıt fotoğrafı ve PDF raporu /storage/emulated/0/Download/Family-R/ klasörüne kaydedilir.',
                  style: TextStyle(fontSize: 11, color: Colors.white70),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.orangeAccent,
                    side: const BorderSide(color: Colors.orangeAccent),
                  ),
                  onPressed: _testLocalAlarm,
                  icon: const Icon(Icons.volume_up),
                  label: Text(
                    AntiTheftService.isAlarmPlaying
                        ? 'Yerel Alarmı Durdur'
                        : 'Bu Cihazda Alarm Sesini Test Et',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 70),
        ],
      ),
    );
  }
}
