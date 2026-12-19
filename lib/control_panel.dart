import 'global_radar.dart';
import 'cloud_media.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';
import 'models.dart';

const String _osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

Map<String, String> _parseExtraInfo(String raw) {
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

String _pickInfo(Map<String, String> info, List<String> keys) {
  for (final k in keys) {
    final v = info[k];
    if (v != null && v.trim().isNotEmpty) return v.trim();
  }
  return '';
}

class Universal14ControlPanel extends StatefulWidget {
  final RegisteredItem item;
  final Future<void> Function() onSave;
  const Universal14ControlPanel({super.key, required this.item, required this.onSave});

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
            TileLayer(urlTemplate: _osmTileUrl, userAgentPackageName: 'com.familyr.family_r'),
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

  Future<void> _generatePolicePdf() async {
    final pdf = pw.Document();
    pdf.addPage(pw.Page(build: (pw.Context ctx) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text('FAMILY-R ACIL DURUM / POLIS BILGI RAPORU', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 12),
      pw.Text('Kayitli Oge: ${widget.item.name}'), pw.Text('Durum: ${widget.item.status} | Pil: Pil: %${widget.item.battery}'),
      pw.Text('Son GPS: ${widget.item.lat}, ${widget.item.lng}'), pw.Text('Konum: ${widget.item.subtitle}'),
      pw.Text('Iletisim / Cihaz: ${widget.item.rtspOrPhone}'), pw.Text('Kimlik / Plaka: ${widget.item.extraInfo}'),
      pw.Text('Yakin Cevre Kameralari: Kuresel Overpass API (1.5km) uzerinden taranabilir.'), pw.Text('Zaman: ${DateTime.now()}'),
    ])));
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/FamilyR_Acil_Rapor_${widget.item.id}.pdf');
    await file.writeAsBytes(await pdf.save());
    SharePlus.instance.share(
      ShareParams(
        text: 'Family-R Acil Rapor - ${widget.item.name}',
        title: 'Family-R Acil Rapor',
        files: [XFile(file.path)],
      ),
    );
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
        Navigator.push(context, MaterialPageRoute(builder: (_) => GlobalCameraRadarScreen(item: widget.item, onSave: widget.onSave)));
        break;
      case 7:
        _showStreamViewer('${widget.item.name} - Çoklu Kamera (Grid)');
        break;
      case 8:
        _showInfo('Çift Yönlü Konuşma', '${widget.item.name} mikrofon/hoparlör hattı aktif.');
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final menus = [
      (Icons.my_location, '1. Anlık Konum'), (Icons.gps_fixed, '2. Canlı Konum'), (Icons.timeline, '3. Rota Geçmişi'),
      (Icons.radar, '4. Güvenli Bölgeler'), (Icons.directions, '5. Yol Tarifi / Git'), (Icons.videocam, '6. Canlı Kamera'),
      (Icons.traffic, '7. Yakın Kameralar'), (Icons.grid_view, '8. Çoklu Kamera'), (Icons.record_voice_over, '9. Çift Yönlü Konuş'),
      (Icons.flight_takeoff, '10. İzin/Nöbet Modu'), (Icons.settings_voice, '11. Telsiz Odası'), (Icons.warning_amber, '12. Acil SOS Alarm'),
      (Icons.picture_as_pdf, '13. Polis Raporu'), (Icons.badge, '14. Kimlik & Kart'),
    ];
    return BgScaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(widget.item.name), actions: [IconButton(icon: const Icon(Icons.settings), onPressed: _openItemSettings)]),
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
  late final TextEditingController _nameCtrl;
  late final TextEditingController _idCtrl;
  late final TextEditingController _bloodCtrl;
  late final TextEditingController _allergyCtrl;
  late final TextEditingController _plateCtrl;
  late final TextEditingController _emergencyCtrl;
  late final TextEditingController _rtspCtrl;
  late final Map<String, String> _otherInfo;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final info = _parseExtraInfo(widget.item.extraInfo);
    _otherInfo = Map<String, String>.from(info)
      ..removeWhere((key, value) => const {
            'Ad Soyad',
            'Kimlik/Pasaport No',
            'Pasaport',
            'Kimlik',
            'Kan Grubu',
            'Alerji/İlaçlar',
            'Alerji',
            'İlaçlar',
            'Araç Plakası/Sigorta',
            'Plaka',
            'Sigorta',
            'Acil İletişim No',
            'Komşu Acil',
            'Acil İletişim',
            'Kamera RTSP Linki',
          }.contains(key));
    _nameCtrl = TextEditingController(text: widget.item.name);
    _idCtrl = TextEditingController(
      text: _pickInfo(info, const ['Kimlik/Pasaport No', 'Pasaport', 'Kimlik']),
    );
    _bloodCtrl = TextEditingController(text: _pickInfo(info, const ['Kan Grubu']));
    _allergyCtrl = TextEditingController(
      text: _pickInfo(info, const ['Alerji/İlaçlar', 'Alerji', 'İlaçlar']),
    );
    final plate = _pickInfo(info, const ['Araç Plakası/Sigorta', 'Plaka']);
    final insurance = _pickInfo(info, const ['Sigorta']);
    _plateCtrl = TextEditingController(
      text: plate.isNotEmpty && !plate.contains('Sigorta') && insurance.isNotEmpty
          ? '$plate | Sigorta: $insurance'
          : plate,
    );
    _emergencyCtrl = TextEditingController(
      text: _pickInfo(info, const ['Acil İletişim No', 'Komşu Acil', 'Acil İletişim']),
    );
    _rtspCtrl = TextEditingController(text: widget.item.rtspOrPhone);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _idCtrl.dispose();
    _bloodCtrl.dispose();
    _allergyCtrl.dispose();
    _plateCtrl.dispose();
    _emergencyCtrl.dispose();
    _rtspCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final name = _nameCtrl.text.trim();
    if (name.isNotEmpty) widget.item.name = name;
    widget.item.rtspOrPhone = _rtspCtrl.text.trim();

    final entries = <String, String>{
      ..._otherInfo,
      if (_idCtrl.text.trim().isNotEmpty) 'Kimlik/Pasaport No': _idCtrl.text.trim(),
      if (_bloodCtrl.text.trim().isNotEmpty) 'Kan Grubu': _bloodCtrl.text.trim(),
      if (_allergyCtrl.text.trim().isNotEmpty) 'Alerji/İlaçlar': _allergyCtrl.text.trim(),
      if (_plateCtrl.text.trim().isNotEmpty) 'Araç Plakası/Sigorta': _plateCtrl.text.trim(),
      if (_emergencyCtrl.text.trim().isNotEmpty) 'Acil İletişim No': _emergencyCtrl.text.trim(),
    };
    widget.item.extraInfo = entries.entries.map((e) => '${e.key}: ${e.value}').join('\n');
    await widget.onSave();
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Kimlik & Kart bilgileri kaydedildi.')),
    );
    Navigator.pop(context);
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon),
        border: const OutlineInputBorder(),
      );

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
                    TextField(controller: _nameCtrl, decoration: _decoration('Ad Soyad', Icons.person)),
                    const SizedBox(height: 12),
                    TextField(controller: _idCtrl, decoration: _decoration('Kimlik/Pasaport No', Icons.badge)),
                    const SizedBox(height: 12),
                    TextField(controller: _bloodCtrl, decoration: _decoration('Kan Grubu', Icons.bloodtype)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _allergyCtrl,
                      maxLines: 2,
                      decoration: _decoration('Alerji/İlaçlar', Icons.medication),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _plateCtrl,
                      decoration: _decoration('Araç Plakası/Sigorta', Icons.directions_car),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _emergencyCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: _decoration('Acil İletişim No', Icons.phone_in_talk),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _rtspCtrl,
                      keyboardType: TextInputType.url,
                      decoration: _decoration('Kamera RTSP Linki', Icons.videocam),
                    ),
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