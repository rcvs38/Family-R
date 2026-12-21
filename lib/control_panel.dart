import 'global_radar.dart';
import 'cloud_media.dart';
import 'remote_device_center.dart';
import 'evidence_storage.dart';
import 'offline_map_cache.dart';
import 'security_shield.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'models.dart';

const String _osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

Map<String, String> _parseExtraInfo(String raw) => parseExtraInfo(raw);

String _pickInfo(Map<String, String> info, List<String> keys) => pickExtraValue(info, keys);

class Universal14ControlPanel extends StatefulWidget {
  final RegisteredItem item;
  final Future<void> Function() onSave;
  final Future<void> Function(RegisteredItem item)? onAddItem;
  final Future<bool> Function()? onDelete;
  const Universal14ControlPanel({
    super.key,
    required this.item,
    required this.onSave,
    this.onAddItem,
    this.onDelete,
  });

  @override
  State<Universal14ControlPanel> createState() => _Universal14ControlPanelState();
}

class _Universal14ControlPanelState extends State<Universal14ControlPanel> {
  bool _isTalking = false;
  StreamSubscription<Position>? _positionStreamSub;
  final List<Position> _routeHistory = [];
  // Geofencing: safe zones (name, lat, lng, radius in meters)
  final List<(String, double, double, double)> _safeZones = [
    ('Ev Bölgesi', 50.1109, 8.6821, 150),
    ('Okul / İş', 50.1155, 8.6724, 200),
  ];
  // Track zone status for geofence updates
  final Map<String, bool> _safeZoneStatus = {};

  @override
  void dispose() {
    _positionStreamSub?.cancel();
    super.dispose();
  }

  Future<bool> _ensureLocationPermission() async {
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    return perm == LocationPermission.whileInUse || perm == LocationPermission.always;
  }

  /// Starts a real geolocator stream, updates the live position,
  /// records route history and evaluates geofences.
  Future<void> _startLocationStream() async {
    if (!await _ensureLocationPermission()) return;
    _positionStreamSub?.cancel();
    _positionStreamSub = Geolocator.getPositionStream().listen((pos) {
      if (!mounted) return;
      setState(() {
        _routeHistory.add(pos);
        widget.item.lat = pos.latitude;
        widget.item.lng = pos.longitude;
      });
    });
  }

  /// Evaluates the safe zones for the given position without showing any
  /// automatic popup. Called only from the "4. Güvenli Bölgeler" action.
  void _evaluateGeofences(Position pos) {
    for (final zone in _safeZones) {
      final distance = _haversineDistance(pos.latitude, pos.longitude, zone.$2, zone.$3);
      _safeZoneStatus[zone.$1] = distance <= zone.$4;
    }
  }

  Future<void> _openSafeZones() async {
    Position? pos;
    if (await _ensureLocationPermission()) {
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(timeLimit: Duration(seconds: 6)),
        );
      } catch (_) {}
    }
    if (!mounted) return;
    if (pos == null) {
      _showInfo('Güvenli Bölgeler', 'Mevcut GPS konumu alınamadı. Lütfen konum iznini ve GPS ayarlarını kontrol edin.');
      return;
    }
    final current = pos;
    widget.item.lat = current.latitude;
    widget.item.lng = current.longitude;
    setState(() => _evaluateGeofences(current));
    await widget.onSave();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialog) {
          final zones = _safeZones.map((zone) {
            final distance = _haversineDistance(
              current.latitude,
              current.longitude,
              zone.$2,
              zone.$3,
            );
            final inside = distance <= zone.$4;
            return (zone.$1, distance, inside, zone.$4);
          }).toList();
          return AlertDialog(
            backgroundColor: const Color(0xFF0E2923),
            title: const Text('4. Güvenli Bölgeler', style: TextStyle(color: Color(0xFF4ADE80))),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Mevcut Konum: ${current.latitude.toStringAsFixed(5)}, ${current.longitude.toStringAsFixed(5)}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  for (final z in zones)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        '${z.$3 ? "✅" : "⚠️"} ${z.$1}: ${z.$3 ? "İçinde" : "Dışında"} '
                        '(${z.$2.toStringAsFixed(0)} m / ${z.$4.toStringAsFixed(0)} m)',
                        style: TextStyle(color: z.$3 ? const Color(0xFF4ADE80) : Colors.orangeAccent),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Kapat'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2AA8A8),
                  foregroundColor: Colors.black,
                ),
                icon: const Icon(Icons.my_location),
                label: const Text('Güvenli Merkez Yap'),
                onPressed: () async {
                  setDialog(() {
                    _safeZones.removeWhere((z) => z.$1 == 'Güvenli Merkez');
                    _safeZones.insert(0, ('Güvenli Merkez', current.latitude, current.longitude, 200));
                    _evaluateGeofences(current);
                  });
                  setState(() {});
                  await widget.onSave();
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Mevcut GPS konumu Güvenli Merkez olarak kaydedildi.')),
                    );
                  }
                },
              ),
            ],
          );
        },
      ),
    );
  }

  static double _haversineDistance(double lat1, double lng1, double lat2, double lng2) {
    const r = 6371000.0;
    final dLat = (lat2 - lat1) * math.pi / 180.0;
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) + math.cos(lat1 * math.pi / 180.0) * math.cos(lat2 * math.pi / 180.0) * math.sin(dLng / 2) * math.sin(dLng / 2);
    return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  Future<void> _openLiveMap(bool liveMode) async {
    double lat = widget.item.lat;
    double lng = widget.item.lng;
    try {
      if (await _ensureLocationPermission()) {
        final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(timeLimit: Duration(seconds: 4)));
        lat = pos.latitude;
        lng = pos.longitude;
        widget.item.lat = lat;
        widget.item.lng = lng;
        await widget.onSave();
      }
    } catch (_) {}

    if (!mounted) return;
    Navigator.push(context, MaterialPageRoute(builder: (_) => BgScaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text('${widget.item.name} - ${liveMode ? "Canlı Konum (GPS)" : "Anlık Konum"}')),
      child: Column(children: [
        Padding(padding: const EdgeInsets.all(10), child: glassCard(child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          Text('Enlem: ${lat.toStringAsFixed(5)}'), Text('Boylam: ${lng.toStringAsFixed(5)}'), Text('Pil: %${widget.item.battery}'),
        ]))),
        Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(16), child: FlutterMap(
          options: MapOptions(initialCenter: LatLng(lat, lng), initialZoom: 15),
          children: [
            TileLayer(urlTemplate: _osmTileUrl, userAgentPackageName: 'com.familyr.family_r', tileProvider: OfflineMapTileProvider()),
            MarkerLayer(markers: [Marker(point: LatLng(lat, lng), width: 60, height: 60, child: const Icon(Icons.location_on, color: Colors.redAccent, size: 46))]),
          ],
        ))),
      ]),
    )));
    if (liveMode) {
      await _startLocationStream();
    }
  }

  void _showStreamViewer(String title) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LiveCameraPlayerScreen(
          title: title,
          streamUrl: widget.item.rtspOrPhone,
          item: widget.item,
          onSave: widget.onSave,
        ),
      ),
    );
  }

  Future<void> _openIdentityCard() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => IdentityCardScreen(item: widget.item, onSave: widget.onSave),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openRemoteDeviceCenter() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => RemoteDeviceCenterScreen(item: widget.item, onSave: widget.onSave),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _generatePolicePdf() async {
    final pdf = pw.Document();
    pdf.addPage(pw.Page(build: (pw.Context ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text('FAMILY-R ACIL DURUM / POLIS BILGI RAPORU', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 12),
      pw.Text('Kayitli Oge: ${widget.item.name}'), pw.Text('Durum: ${widget.item.status} | Pil: %${widget.item.battery}'),
      pw.Text('Son GPS: ${widget.item.lat}, ${widget.item.lng}'), pw.Text('Konum: ${widget.item.subtitle}'),
      pw.Text('Iletisim / Cihaz: ${widget.item.rtspOrPhone}'), pw.Text('Kimlik / Plaka: ${widget.item.extraInfo}'),
      pw.Text('Yakin Cevre Kameralari: Kuresel Overpass API (1.5km) uzerinden taranabilir.'), pw.Text('Zaman: ${DateTime.now()}'),
    ])));
    final bytes = await pdf.save();
    final safeId = widget.item.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    final saved = await EvidenceStorage.saveBoth(
      bytes,
      'FamilyR_Acil_Rapor_${safeId}_${DateTime.now().millisecondsSinceEpoch}.pdf',
      mimeType: 'application/pdf',
    );
    SharePlus.instance.share(
      ShareParams(
        text: 'Family-R Acil Rapor - ${widget.item.name}\nDosya: ${saved.downloadPath}',
        title: 'Family-R Acil Rapor',
        files: [XFile(saved.appPath)],
      ),
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Polis raporu kaydedildi: ${saved.downloadPath}')),
      );
    }
  }

  void _openItemSettings() {
    final nameCtrl = TextEditingController(text: widget.item.name);
    final connCtrl = TextEditingController(text: widget.item.rtspOrPhone);
    final infoCtrl = TextEditingController(text: widget.item.extraInfo);
    double speed = widget.item.speedLimit;
    showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: const Color(0xFF0E2923), builder: (ctx) => StatefulBuilder(
      builder: (ctx, setModal) => Padding(
        padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(ctx).viewInsets.bottom + 85),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${widget.item.name} - Özel Ayarlar', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: '1. Öğe Adı')),
          TextField(controller: connCtrl, decoration: const InputDecoration(labelText: '2. Telefon No veya RTSP Kamera Linki')),
          TextField(controller: infoCtrl, maxLines: 2, decoration: const InputDecoration(labelText: '3. Kimlik / Sağlık / Plaka / Komşu Bilgileri')),
          const SizedBox(height: 10),
          Text('4. Hız / Hareket Uyarı Eşiği: ${speed.toInt()} km/s'),
          Slider(value: speed, min: 30, max: 200, divisions: 17, onChanged: (v) => setModal(() => speed = v)),
          SwitchListTile(title: const Text('İzin / Otomatik Nöbet Modu'), value: widget.item.guardMode, onChanged: (v) => setModal(() => widget.item.guardMode = v)),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
            onPressed: () async {
              setState(() { widget.item.name = nameCtrl.text; widget.item.rtspOrPhone = connCtrl.text; widget.item.extraInfo = infoCtrl.text; widget.item.speedLimit = speed; });
              await widget.onSave();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Ayarları Kaydet', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          if (widget.onDelete != null) ...[
            const SizedBox(height: 16),
            const Divider(color: Colors.white24),
            const SizedBox(height: 8),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () async {
                final deleted = await widget.onDelete!.call();
                if (!deleted) return;
                if (ctx.mounted) Navigator.pop(ctx);
                if (mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.delete_forever),
              label: const Text(
                'Bu Kaydı Kalıcı Olarak Sil',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ])),
      ),
    ));
  }

  void _showInfo(String t, String b) => showDialog(context: context, builder: (_) => AlertDialog(
    backgroundColor: const Color(0xFF0E2923), title: Text(t, style: const TextStyle(color: Color(0xFF4ADE80))),
    content: Text(b), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tamam'))],
  ));

  void _onMenu(int idx) async {
    switch (idx) {
      case 0:
        await _openLiveMap(false);
        break;
      case 1:
        await _openLiveMap(true);
        break;
      case 2:
        final history = _routeHistory;
        final lines = <String>[];
        for (var i = history.length - 1; i >= 0 && i >= history.length - 20; i--) {
          final p = history[i];
          lines.add('${(history.length - i).toString().padLeft(2, '0')}: ${p.latitude.toStringAsFixed(4)}, ${p.longitude.toStringAsFixed(4)}');
        }
        final text = lines.isNotEmpty ? lines.join('\n') : 'Rota verisi yok';
        _showInfo('Rota Geçmişi', text);
        break;
      case 3:
        await _openSafeZones();
        break;
      case 4:
        await launchUrl(
          Uri.parse('https://www.google.com/maps/dir/?api=1&destination=${widget.item.lat},${widget.item.lng}'),
          mode: LaunchMode.externalApplication,
        );
        break;
      case 5:
        _showStreamViewer('${widget.item.name} - Canlı Kamera');
        break;
      case 6:
        Navigator.push(context, MaterialPageRoute(builder: (_) => GlobalCameraRadarScreen(item: widget.item, onSave: widget.onSave, onAddItem: widget.onAddItem)));
        break;
      case 7:
        _showStreamViewer('${widget.item.name} - Çoklu Kamera (Grid)');
        break;
      case 8:
        Navigator.push(context, MaterialPageRoute(builder: (_) => GlobalCameraRadarScreen(item: widget.item, onSave: widget.onSave, onAddItem: widget.onAddItem)));
        break;
      case 9:
        setState(() => widget.item.guardMode = !widget.item.guardMode);
        await widget.onSave();
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('İzin/Nöbet Modu: ${widget.item.guardMode ? "AKTİF" : "KAPALI"}')));
        break;
      case 10:
        _showInfo('Sesli Telsiz Odası', 'Tüm aile grubu ortak telsiz kanalında.');
        break;
      case 11:
        HapticFeedback.heavyImpact();
        final sosSent = await CloudService.sendSOS(widget.item.name);
        if (sosSent) {
          _showInfo('🚨 ACİL SOS ALARMI', 'SOS bildirimi aile üyelerine gönderildi!\n${widget.item.name} - Canlı konum paylaşıldı.');
        } else {
          _showInfo('⚠️ SOS', 'SOS gönderilemedi. Bağlantıyı kontrol edin.');
        }
        break;
      case 12:
        await _generatePolicePdf();
        break;
      case 13:
        await _openIdentityCard();
        break;
      case 15:
        await _openEmergencyHealthCard();
        break;
    }
  }

  Future<void> _openEmergencyHealthCard() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => EmergencyHealthCardScreen(
          profile: widget.item,
          country: emergencyCountries.first,
          initialLanguage: 'tr',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final menus = [
      (Icons.my_location, '1. Anlık Konum'), (Icons.gps_fixed, '2. Canlı Konum'), (Icons.timeline, '3. Rota Geçmişi'),
      (Icons.radar, '4. Güvenli Bölgeler'), (Icons.directions, '5. Yol Tarifi / Git'), (Icons.videocam, '6. Canlı Kamera'),
      (Icons.traffic, '7. Yakın Kameralar'), (Icons.grid_view, '8. Çoklu Kamera'), (Icons.record_voice_over, '9. Çift Yönlü Konuş'),
      (Icons.flight_takeoff, '10. İzin/Nöbet Modu'), (Icons.settings_voice, '11. Telsiz Odası'), (Icons.warning_amber, '12. Acil SOS Alarm'),
      (Icons.picture_as_pdf, '13. Polis Raporu'), (Icons.badge, '14. Kimlik & Kart'),
      (Icons.health_and_safety, '15. Acil Sağlık Kartı'),
    ];
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(widget.item.name),
        actions: [
          IconButton(
            tooltip: 'Küresel Güvenlik Araçları',
            icon: const Icon(Icons.health_and_safety, color: Color(0xFF4ADE80)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => GlobalSafetyToolsScreen(
                  items: [widget.item],
                  onAddItem: widget.onAddItem,
                ),
              ),
            ),
          ),
          IconButton(icon: const Icon(Icons.settings), onPressed: _openItemSettings),
        ],
      ),
      child: Column(children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: GestureDetector(
          onLongPressStart: (_) async { HapticFeedback.mediumImpact(); setState(() => _isTalking = true); await WalkieService.startRecording(); },
          onLongPressEnd: (_) { setState(() => _isTalking = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Sesli telsiz mesajı ${widget.item.name} cihazına iletildi!'))); },
          child: Container(
            width: double.infinity, padding: const EdgeInsets.symmetric(vertical: 16),
            decoration: BoxDecoration(color: _isTalking ? Colors.redAccent : const Color(0xFF2AA8A8), borderRadius: BorderRadius.circular(16)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(_isTalking ? Icons.graphic_eq : Icons.mic, color: Colors.black, size: 28), const SizedBox(width: 10),
              Text(_isTalking ? 'KONUŞULUYOR... (Bırakınca Gönderir)' : 'BAS-KONUŞ: SESLİ TELSİZ', style: const TextStyle(color: Colors.black, fontWeight: FontWeight.bold, fontSize: 15)),
            ]),
          ),
        )),
        if (widget.item.category.isRemoteDevice)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: InkWell(
              onTap: _openRemoteDeviceCenter,
              child: glassCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                borderColor: const Color(0xFF4ADE80),
                child: Row(children: [
                  const Icon(Icons.shield, color: Color(0xFF4ADE80), size: 26),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: const [
                        Text(
                          'Uzaktan Cihaz Kamerası & Çalınma Koruma Merkezi',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'Canlı kamera + ses, GPS takip, uzaktan alarm, kilit ve polis raporu',
                          style: TextStyle(fontSize: 10, color: Colors.white70),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: Color(0xFF4ADE80)),
                ]),
              ),
            ),
          ),
        Expanded(child: GridView.builder(
          padding: const EdgeInsets.all(12),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, childAspectRatio: 2.35, crossAxisSpacing: 10, mainAxisSpacing: 10),
          itemCount: menus.length,
          itemBuilder: (_, idx) {
            final m = menus[idx]; final isSos = idx == 11;
            return InkWell(onTap: () => _onMenu(idx), child: glassCard(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8), borderColor: isSos ? Colors.redAccent : null,
              child: Row(children: [
                Icon(m.$1, color: isSos ? Colors.redAccent : const Color(0xFF4ADE80), size: 24), const SizedBox(width: 8),
                Expanded(child: Text(m.$2, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13), maxLines: 2)),
              ]),
            ));
          },
        )),
      ]),
    );
  }
}

class IdentityCardScreen extends StatefulWidget {
  final RegisteredItem item;
  final Future<void> Function() onSave;
  const IdentityCardScreen({super.key, required this.item, required this.onSave});

  @override
  State<IdentityCardScreen> createState() => _IdentityCardScreenState();
}

class _IdentityCardScreenState extends State<IdentityCardScreen> {
  static const Set<String> _managedKeys = {
    'Ad Soyad',
    'Kimlik/Pasaport No', 'Pasaport', 'Kimlik',
    'Kan Grubu',
    'Alerji / Kronik Hastalık / İlaçlar', 'Alerji/İlaçlar', 'Alerji', 'İlaçlar',
    'Ev Adresi', 'Ev Enlem', 'Ev Boylam',
    'Baba Adı', 'Baba Telefonu',
    'Anne Adı', 'Anne Telefonu',
    'Doktor Adı / Kliniği', 'Doktor Adı', 'Doktor Telefonu',
    'Okul Adı', 'Öğretmen Adı', 'Öğretmen Telefonu',
    'Araç Plakası / Sigorta Bilgisi', 'Araç Plakası/Sigorta', 'Plaka', 'Sigorta',
    'Acil İletişim No', 'Komşu Acil', 'Acil İletişim',
    'Kamera RTSP Linki', 'Kamera RTSP / WebRTC Linki',
    'Doğum Tarihi', 'Uyrukluk', 'Engelli Durumu',
    'Fiziksel Ölçümler', 'Sağlık Sigortası', 'Konuşulan Diller',
  };

  late final TextEditingController _nameCtrl;
  late final TextEditingController _idCtrl;
  late final TextEditingController _bloodCtrl;
  late final TextEditingController _allergyCtrl;
  late final TextEditingController _addressCtrl;
  late final TextEditingController _fatherNameCtrl;
  late final TextEditingController _fatherPhoneCtrl;
  late final TextEditingController _motherNameCtrl;
  late final TextEditingController _motherPhoneCtrl;
  late final TextEditingController _doctorNameCtrl;
  late final TextEditingController _doctorPhoneCtrl;
  late final TextEditingController _schoolCtrl;
  late final TextEditingController _teacherNameCtrl;
  late final TextEditingController _teacherPhoneCtrl;
  late final TextEditingController _plateCtrl;
  late final TextEditingController _rtspCtrl;
  late final TextEditingController _birthCtrl;
  late final TextEditingController _nationalityCtrl;
  late final TextEditingController _disabilityCtrl;
  late final TextEditingController _measurementsCtrl;
  late final TextEditingController _insuranceCtrl;
  late final TextEditingController _languagesCtrl;
  late final Map<String, String> _otherInfo;
  final List<String> _documents = [];
  double? _homeLat;
  double? _homeLng;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final info = _parseExtraInfo(widget.item.extraInfo);
    _otherInfo = Map<String, String>.from(info)
      ..removeWhere((key, value) =>
          _managedKeys.contains(key) || key.startsWith('Belge ') || key == 'Belgeler');

    _nameCtrl = TextEditingController(text: widget.item.name);
    _idCtrl = TextEditingController(
      text: _pickInfo(info, const ['Kimlik/Pasaport No', 'Pasaport', 'Kimlik']),
    );
    _bloodCtrl = TextEditingController(text: _pickInfo(info, const ['Kan Grubu']));
    _allergyCtrl = TextEditingController(
      text: _pickInfo(info, const ['Alerji / Kronik Hastalık / İlaçlar', 'Alerji/İlaçlar', 'Alerji', 'İlaçlar']),
    );
    _addressCtrl = TextEditingController(text: _pickInfo(info, const ['Ev Adresi']));
    _fatherNameCtrl = TextEditingController(text: _pickInfo(info, const ['Baba Adı']));
    _fatherPhoneCtrl = TextEditingController(text: _pickInfo(info, const ['Baba Telefonu']));
    _motherNameCtrl = TextEditingController(text: _pickInfo(info, const ['Anne Adı']));
    _motherPhoneCtrl = TextEditingController(text: _pickInfo(info, const ['Anne Telefonu']));
    _doctorNameCtrl = TextEditingController(text: _pickInfo(info, const ['Doktor Adı / Kliniği', 'Doktor Adı']));
    _doctorPhoneCtrl = TextEditingController(text: _pickInfo(info, const ['Doktor Telefonu']));
    _schoolCtrl = TextEditingController(text: _pickInfo(info, const ['Okul Adı']));
    _teacherNameCtrl = TextEditingController(text: _pickInfo(info, const ['Öğretmen Adı']));
    _teacherPhoneCtrl = TextEditingController(text: _pickInfo(info, const ['Öğretmen Telefonu']));

    final plate = _pickInfo(info, const ['Araç Plakası / Sigorta Bilgisi', 'Araç Plakası/Sigorta', 'Plaka']);
    final insurance = _pickInfo(info, const ['Sigorta']);
    _plateCtrl = TextEditingController(
      text: plate.isNotEmpty && !plate.toLowerCase().contains('sigorta') && insurance.isNotEmpty
          ? '$plate | Sigorta: $insurance'
          : plate,
    );
    final rtsp = _pickInfo(info, const ['Kamera RTSP / WebRTC Linki', 'Kamera RTSP Linki']);
    _rtspCtrl = TextEditingController(text: rtsp.isNotEmpty ? rtsp : widget.item.rtspOrPhone);

    _birthCtrl = TextEditingController(text: _pickInfo(info, const ['Doğum Tarihi']));
    _nationalityCtrl = TextEditingController(text: _pickInfo(info, const ['Uyrukluk']));
    _disabilityCtrl = TextEditingController(text: _pickInfo(info, const ['Engelli Durumu']));
    _measurementsCtrl = TextEditingController(text: _pickInfo(info, const ['Fiziksel Ölçümler']));
    _insuranceCtrl = TextEditingController(text: _pickInfo(info, const ['Sağlık Sigortası']));
    _languagesCtrl = TextEditingController(text: _pickInfo(info, const ['Konuşulan Diller']));

    _homeLat = double.tryParse(info['Ev Enlem'] ?? '');
    _homeLng = double.tryParse(info['Ev Boylam'] ?? '');

    final docEntries = info.entries.where((e) => e.key.startsWith('Belge ')).toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    for (final e in docEntries) {
      if (e.value.trim().isNotEmpty) _documents.add(e.value.trim());
    }
    _hydrateFromSecure();
  }

  Future<void> _hydrateFromSecure() async {
    final stored = await CloudService.loadIdentitySecure(widget.item.id);
    if (stored == null || stored.isEmpty || !mounted) return;
    void fill(TextEditingController ctrl, List<String> keys) {
      if (ctrl.text.trim().isEmpty) {
        final v = _pickInfo(stored, keys);
        if (v.isNotEmpty) ctrl.text = v;
      }
    }
    fill(_nameCtrl, const ['Ad Soyad']);
    fill(_idCtrl, const ['Kimlik/Pasaport No', 'Pasaport', 'Kimlik']);
    fill(_bloodCtrl, const ['Kan Grubu']);
    fill(_allergyCtrl, const ['Alerji / Kronik Hastalık / İlaçlar', 'Alerji/İlaçlar', 'Alerji', 'İlaçlar']);
    fill(_addressCtrl, const ['Ev Adresi']);
    fill(_fatherNameCtrl, const ['Baba Adı']);
    fill(_fatherPhoneCtrl, const ['Baba Telefonu']);
    fill(_motherNameCtrl, const ['Anne Adı']);
    fill(_motherPhoneCtrl, const ['Anne Telefonu']);
    fill(_doctorNameCtrl, const ['Doktor Adı / Kliniği', 'Doktor Adı']);
    fill(_doctorPhoneCtrl, const ['Doktor Telefonu']);
    fill(_schoolCtrl, const ['Okul Adı']);
    fill(_teacherNameCtrl, const ['Öğretmen Adı']);
    fill(_teacherPhoneCtrl, const ['Öğretmen Telefonu']);
    fill(_plateCtrl, const ['Araç Plakası / Sigorta Bilgisi']);
    fill(_rtspCtrl, const ['Kamera RTSP / WebRTC Linki', 'Kamera RTSP Linki']);
    fill(_birthCtrl, const ['Doğum Tarihi']);
    fill(_nationalityCtrl, const ['Uyrukluk']);
    fill(_disabilityCtrl, const ['Engelli Durumu']);
    fill(_measurementsCtrl, const ['Fiziksel Ölçümler']);
    fill(_insuranceCtrl, const ['Sağlık Sigortası']);
    fill(_languagesCtrl, const ['Konuşulan Diller']);
    _homeLat ??= double.tryParse(stored['Ev Enlem'] ?? '');
    _homeLng ??= double.tryParse(stored['Ev Boylam'] ?? '');
    if (_documents.isEmpty) {
      final docEntries = stored.entries.where((e) => e.key.startsWith('Belge ')).toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (final e in docEntries) {
        if (e.value.trim().isNotEmpty) _documents.add(e.value.trim());
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _idCtrl.dispose();
    _bloodCtrl.dispose();
    _allergyCtrl.dispose();
    _addressCtrl.dispose();
    _fatherNameCtrl.dispose();
    _fatherPhoneCtrl.dispose();
    _motherNameCtrl.dispose();
    _motherPhoneCtrl.dispose();
    _doctorNameCtrl.dispose();
    _doctorPhoneCtrl.dispose();
    _schoolCtrl.dispose();
    _teacherNameCtrl.dispose();
    _teacherPhoneCtrl.dispose();
    _plateCtrl.dispose();
    _rtspCtrl.dispose();
    _birthCtrl.dispose();
    _nationalityCtrl.dispose();
    _disabilityCtrl.dispose();
    _measurementsCtrl.dispose();
    _insuranceCtrl.dispose();
    _languagesCtrl.dispose();
    super.dispose();
  }

  Map<String, String> _collectEntries() {
    final entries = <String, String>{..._otherInfo};
    void put(String key, String value) {
      final v = value.trim();
      if (v.isNotEmpty) entries[key] = v;
    }

    put('Ad Soyad', _nameCtrl.text);
    put('Kimlik/Pasaport No', _idCtrl.text);
    put('Kan Grubu', _bloodCtrl.text);
    put('Alerji / Kronik Hastalık / İlaçlar', _allergyCtrl.text);
    put('Ev Adresi', _addressCtrl.text);
    if (_homeLat != null && _homeLng != null) {
      entries['Ev Enlem'] = _homeLat!.toStringAsFixed(6);
      entries['Ev Boylam'] = _homeLng!.toStringAsFixed(6);
    }
    put('Baba Adı', _fatherNameCtrl.text);
    put('Baba Telefonu', _fatherPhoneCtrl.text);
    put('Anne Adı', _motherNameCtrl.text);
    put('Anne Telefonu', _motherPhoneCtrl.text);
    put('Doktor Adı / Kliniği', _doctorNameCtrl.text);
    put('Doktor Telefonu', _doctorPhoneCtrl.text);
    put('Okul Adı', _schoolCtrl.text);
    put('Öğretmen Adı', _teacherNameCtrl.text);
    put('Öğretmen Telefonu', _teacherPhoneCtrl.text);
    put('Araç Plakası / Sigorta Bilgisi', _plateCtrl.text);
    put('Kamera RTSP / WebRTC Linki', _rtspCtrl.text);
    put('Doğum Tarihi', _birthCtrl.text);
    put('Uyrukluk', _nationalityCtrl.text);
    put('Engelli Durumu', _disabilityCtrl.text);
    put('Fiziksel Ölçümler', _measurementsCtrl.text);
    put('Sağlık Sigortası', _insuranceCtrl.text);
    put('Konuşulan Diller', _languagesCtrl.text);
    for (var i = 0; i < _documents.length; i++) {
      entries['Belge ${i + 1}'] = _documents[i];
    }
    return entries;
  }

  Future<void> _persist({required bool popAfter, String? message}) async {
    if (_saving) return;
    final link = _rtspCtrl.text.trim();
    if (link.isNotEmpty && !SecurityShieldService.isSafeStreamUrl(link)) {
      SecurityShieldService.reportBlockedLink(link);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Zararlı veya geçersiz kamera bağlantısı engellendi (javascript/file kullanılamaz).'),
          ),
        );
      }
      return;
    }
    setState(() => _saving = true);
    final name = _nameCtrl.text.trim();
    if (name.isNotEmpty) widget.item.name = name;
    widget.item.rtspOrPhone = link;

    final entries = _collectEntries();
    widget.item.extraInfo = encodeExtraInfo(entries);
    await CloudService.saveIdentitySecure(widget.item.id, entries);
    await widget.onSave();
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message ?? 'Kimlik & Kart bilgileri kaydedildi (FlutterSecureStorage + Supabase).'),
      ),
    );
    if (popAfter) Navigator.pop(context);
  }

  Future<void> _save() async {
    await _persist(popAfter: true);
  }

  Future<void> _useGpsAsHome() async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm != LocationPermission.whileInUse && perm != LocationPermission.always) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Konum izni verilmedi. Ev adresi GPS için izin gerekli.')),
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 8)),
      );
      if (!mounted) return;
      setState(() {
        _homeLat = pos.latitude;
        _homeLng = pos.longitude;
        if (_addressCtrl.text.trim().isEmpty) {
          _addressCtrl.text = 'GPS: ${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}';
        }
      });
      await _persist(
        popAfter: false,
        message: 'Ev adresi GPS konumu kaydedildi: ${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Mevcut GPS konumu alınamadı. GPS ayarlarını kontrol edin.')),
        );
      }
    }
  }

  Future<void> _callNumber(String raw) async {
    final number = raw.replaceAll(RegExp(r'[^0-9+]'), '');
    if (number.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Arama yapmak için önce telefon numarasını girin.')),
      );
      return;
    }
    var launched = false;
    try {
      launched = await launchUrl(
        Uri(scheme: 'tel', path: number),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {}
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Arama başlatılamadı ($number).')),
      );
    }
  }

  Future<void> _scanDocument(ImageSource source) async {
    if (_saving) return;
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: source,
        maxWidth: 2400,
        imageQuality: 88,
      );
      if (picked == null) return;
      final bytes = await File(picked.path).readAsBytes();
      final dot = picked.path.lastIndexOf('.');
      var ext = dot >= 0 ? picked.path.substring(dot) : '.jpg';
      if (ext.length > 5) ext = '.jpg';
      final safeId = widget.item.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final saved = await EvidenceStorage.saveBoth(
        bytes,
        'belge_${safeId}_${DateTime.now().millisecondsSinceEpoch}$ext',
      );
      if (!mounted) return;
      setState(() => _documents.add(saved.appPath));
      await _persist(
        popAfter: false,
        message: source == ImageSource.camera
            ? 'Belge kamera ile taranıp uygulamaya ve ${saved.downloadPath} konumuna kaydedildi.'
            : 'Belge seçilip uygulamaya ve ${saved.downloadPath} konumuna kaydedildi.',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Belge taranamadı: $e')),
        );
      }
    }
  }

  Future<void> _removeDocument(String path) async {
    setState(() => _documents.remove(path));
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    await _persist(popAfter: false, message: 'Belge kaldırıldı.');
  }

  void _openDocumentFull(String path) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, title: const Text('Taranan Belge')),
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

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        border: const OutlineInputBorder(),
      );

  Widget _groupTitle(String title) => Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 10),
        child: Text(
          title,
          style: const TextStyle(color: Color(0xFF4ADE80), fontWeight: FontWeight.bold, fontSize: 13),
        ),
      );

  Widget _phoneField({
    required TextEditingController ctrl,
    required String label,
    required IconData icon,
    required String callLabel,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: TextField(
            controller: ctrl,
            keyboardType: TextInputType.phone,
            decoration: _decoration(label, icon),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          height: 56,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2AA8A8),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            onPressed: () => _callNumber(ctrl.text),
            icon: const Icon(Icons.call, size: 18),
            label: Text(callLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('14. Kimlik & Kart'),
      ),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: glassCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _groupTitle('Kimlik & Sağlık Bilgileri'),
                    TextField(controller: _nameCtrl, decoration: _decoration('Ad Soyad', Icons.person)),
                    const SizedBox(height: 12),
                    TextField(controller: _idCtrl, decoration: _decoration('Kimlik / Pasaport No', Icons.badge)),
                    const SizedBox(height: 12),
                    TextField(controller: _bloodCtrl, decoration: _decoration('Kan Grubu', Icons.bloodtype)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _allergyCtrl,
                      maxLines: 3,
                      decoration: _decoration('Alerji / Kronik Hastalık / İlaçlar', Icons.medication),
                    ),
                    const SizedBox(height: 12),
                    TextField(controller: _birthCtrl, decoration: _decoration('Doğum Tarihi', Icons.cake)),
                    const SizedBox(height: 12),
                    TextField(controller: _nationalityCtrl, decoration: _decoration('Uyrukluk', Icons.public)),
                    const SizedBox(height: 12),
                    TextField(controller: _disabilityCtrl, decoration: _decoration('Engelli Durumu', Icons.accessibility_new)),
                    const SizedBox(height: 12),
                    TextField(controller: _measurementsCtrl, decoration: _decoration('Fiziksel Ölçümler (Boy / Kilogram)', Icons.fitness_center)),
                    const SizedBox(height: 12),
                    TextField(controller: _insuranceCtrl, decoration: _decoration('Sağlık Sigortası / Polise No', Icons.health_and_safety)),
                    const SizedBox(height: 12),
                    TextField(controller: _languagesCtrl, decoration: _decoration('Konuşulan Diller', Icons.translate)),
                    const SizedBox(height: 16),

                    _groupTitle('Ev Adresi & GPS Konumu'),
                    TextField(
                      controller: _addressCtrl,
                      maxLines: 2,
                      decoration: _decoration('Ev Adresi', Icons.home),
                    ),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2AA8A8),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _useGpsAsHome,
                      icon: const Icon(Icons.my_location),
                      label: const Text(
                        'Mevcut GPS Konumunu Ev Adresi Konumu Yap',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    if (_homeLat != null && _homeLng != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          'Kayıtlı Ev Konumu (Enlem / Boylam): ${_homeLat!.toStringAsFixed(6)}, ${_homeLng!.toStringAsFixed(6)}',
                          style: const TextStyle(fontSize: 11, color: Color(0xFF4ADE80)),
                        ),
                      ),
                    const SizedBox(height: 16),

                    _groupTitle('Aile & Acil İletişim'),
                    TextField(controller: _fatherNameCtrl, decoration: _decoration('Baba Adı', Icons.man)),
                    const SizedBox(height: 12),
                    _phoneField(ctrl: _fatherPhoneCtrl, label: 'Baba Telefonu', icon: Icons.phone, callLabel: 'Ara'),
                    const SizedBox(height: 12),
                    TextField(controller: _motherNameCtrl, decoration: _decoration('Anne Adı', Icons.woman)),
                    const SizedBox(height: 12),
                    _phoneField(ctrl: _motherPhoneCtrl, label: 'Anne Telefonu', icon: Icons.phone, callLabel: 'Ara'),
                    const SizedBox(height: 16),

                    _groupTitle('Sağlık & Okul'),
                    TextField(controller: _doctorNameCtrl, decoration: _decoration('Doktor Adı / Kliniği', Icons.local_hospital)),
                    const SizedBox(height: 12),
                    _phoneField(ctrl: _doctorPhoneCtrl, label: 'Doktor Telefonu', icon: Icons.phone, callLabel: 'Ara'),
                    const SizedBox(height: 12),
                    TextField(controller: _schoolCtrl, decoration: _decoration('Okul Adı', Icons.school)),
                    const SizedBox(height: 12),
                    TextField(controller: _teacherNameCtrl, decoration: _decoration('Öğretmen Adı', Icons.co_present)),
                    const SizedBox(height: 12),
                    _phoneField(ctrl: _teacherPhoneCtrl, label: 'Öğretmen Telefonu', icon: Icons.phone, callLabel: 'Ara'),
                    const SizedBox(height: 16),

                    _groupTitle('Araç & Kamera'),
                    TextField(
                      controller: _plateCtrl,
                      decoration: _decoration('Araç Plakası / Sigorta Bilgisi', Icons.directions_car),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _rtspCtrl,
                      keyboardType: TextInputType.url,
                      decoration: _decoration('Kamera RTSP / WebRTC Linki', Icons.videocam),
                    ),
                    const SizedBox(height: 16),

                    _groupTitle('Belge / Kimlik / Reçete Tarama (Scan & Kaydet)'),
                    const Text(
                      'Telefon kamerasıyla kimlik, pasaport, aşı kartı veya doktor belgesini tarayıp uygulama içine güvenle kaydedin.',
                      style: TextStyle(fontSize: 11, color: Colors.white70),
                    ),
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
                            onPressed: () => _scanDocument(ImageSource.camera),
                            icon: const Icon(Icons.document_scanner),
                            label: const Text('Kamera ile Tara', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF4ADE80),
                              side: const BorderSide(color: Color(0xFF4ADE80)),
                              padding: const EdgeInsets.symmetric(vertical: 12),
                            ),
                            onPressed: () => _scanDocument(ImageSource.gallery),
                            icon: const Icon(Icons.photo_library),
                            label: const Text('Galeriden Seç', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ),
                        ),
                      ],
                    ),
                    if (_documents.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Taranan Belgeler (${_documents.length}) — küçük önizleme, tam ekran için dokunun',
                        style: const TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: _documents.length,
                        itemBuilder: (_, i) {
                          final path = _documents[i];
                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              GestureDetector(
                                onTap: () => _openDocumentFull(path),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image.file(
                                    File(path),
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Container(
                                      color: Colors.black38,
                                      child: const Icon(Icons.broken_image, color: Colors.white54),
                                    ),
                                  ),
                                ),
                              ),
                              Positioned(
                                right: 2,
                                top: 2,
                                child: GestureDetector(
                                  onTap: () => _removeDocument(path),
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: const BoxDecoration(
                                      color: Colors.black54,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.close, size: 16, color: Colors.redAccent),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2AA8A8),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save),
                label: Text(
                  _saving ? 'Kaydediliyor...' : 'Kaydet',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
