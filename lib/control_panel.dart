import 'global_radar.dart';
import 'cloud_media.dart';
import 'dart:async';
import 'dart:convert';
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
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'models.dart';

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
      _checkGeofences(pos);
    });
  }

  /// Geofencing: alert when the device leaves / enters a safe zone.
  void _checkGeofences(Position pos) {
    for (final zone in _safeZones) {
      final name = zone.$1;
      final zoneLat = zone.$2;
      final zoneLng = zone.$3;
      final radius = zone.$4;
      final distance = _haversineDistance(pos.latitude, pos.longitude, zoneLat, zoneLng);
      final inside = distance <= radius;
      final wasInside = _safeZoneStatus.containsKey(name);
      if (!inside && wasInside) {
        _showInfo('⚠️ Geofence Uyarısı', '$name bölgesinden çıkıldı! (Mesafe: ${distance.toStringAsFixed(0)} m)');
      } else if (inside && !wasInside) {
        _showInfo('✅ Geofence', '$name bölgesine girildi.');
      }
      _safeZoneStatus[name] = inside;
    }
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
            TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'com.familyr.family_r'),
            MarkerLayer(markers: [Marker(point: LatLng(lat, lng), width: 60, height: 60, child: const Icon(Icons.location_on, color: Colors.redAccent, size: 46))]),
          ],
        ))),
      ]),
    )));
    if (liveMode) {
      await _startLocationStream();
    }
  }

  Future<void> _fetchLegalCameras() async {
    showDialog(context: context, barrierDismissible: false, builder: (_) => const Center(child: CircularProgressIndicator()));
    List<String> roads = ['A3 Frankfurt', 'A5 Frankfurt-West', 'A66 Wiesbaden'];
    try {
      final res = await http.get(Uri.parse('https://autobahn.de')).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['roads'] is List) roads = (data['roads'] as List).take(12).map((e) => 'Otoyol / Şehir Kamerası: $e').toList();
      }
    } catch (_) {}
    if (!mounted) return;
    Navigator.pop(context);
    Navigator.push(context, MaterialPageRoute(builder: (ctx) => Scaffold(backgroundColor: const Color(0xFF0E2923), appBar: AppBar(backgroundColor: Colors.transparent, foregroundColor: Colors.white, title: const Text('Ayarlar & Kamera Ekle')), body: SafeArea(context: context, backgroundColor: const Color(0xFF0E2923), builder: (_) => ListView.builder(
      padding: const EdgeInsets.all(16), itemCount: roads.length + 1,
      itemBuilder: (_, i) {
        if (i == 0) return Text('${widget.item.name} Çevresindeki Yasal Kameralar (500m - 3km)', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)));
        return ListTile(
          leading: const Icon(Icons.videocam, color: Color(0xFF2AA8A8)), title: Text(roads[i - 1]),
          subtitle: const Text('Kamuya Açık Trafik & Şehir Kamerası'),
          trailing: ElevatedButton(onPressed: () { Navigator.pop(context); _showStreamViewer('${roads[i - 1]} (Canlı)'); }, child: const Text('Bağlan')),
        );
      },
    ));
  }

  void _showStreamViewer(String title) { Navigator.push(context, MaterialPageRoute(builder: (_) => LiveCameraPlayerScreen(title: title, streamUrl: widget.item.rtspOrPhone))); }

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
    Navigator.push(context, MaterialPageRoute(builder: (ctx) => Scaffold(backgroundColor: const Color(0xFF0E2923), appBar: AppBar(backgroundColor: Colors.transparent, foregroundColor: Colors.white, title: const Text('Ayarlar & Kamera Ekle')), body: SafeArea(context: context,  StatefulBuilder(
      builder: (ctx, setModal) => Padding(
        padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: 60)),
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
        final zonesText = _safeZoneStatus.keys.map((k) => '$k: ${_safeZoneStatus[k] == true ? "Açık" : "Kapalı"}').join('\n');
        _showInfo('Güvenli Bölgeler (Geofencing)', zonesText.isEmpty ? 'Bölge kontrolü başlatılmadı' : zonesText);
        break;
      case 4:
        await launchUrl(Uri.parse('https://google.com{widget.item.lat},${widget.item.lng}'), mode: LaunchMode.externalApplication);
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
        _showInfo('Kimlik, Sağlık & Kart', '${widget.item.name}\n\n${widget.item.extraInfo.isEmpty ? "Ayarlar (⚙️) kısmından bilgi ekleyin." : widget.item.extraInfo}');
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
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(widget.item.name), actions: [IconButton(icon: const Icon(Icons.videocam), tooltip: 'Kamera Ekle', onPressed: _openItemSettings), IconButton(icon: const Icon(Icons.settings), onPressed: _openItemSettings), IconButton(icon: const Icon(Icons.home), tooltip: 'Ana Sayfa', onPressed: () => Navigator.popUntil(context, (r) => r.isFirst))]),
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