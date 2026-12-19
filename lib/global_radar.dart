import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'models.dart';
import 'cloud_media.dart';

class DetectedCamera {
  final String id, title, type;
  final double lat, lng, distanceMeters;
  final String? streamUrl;
  DetectedCamera({required this.id, required this.title, required this.type, required this.lat, required this.lng, required this.distanceMeters, this.streamUrl});
}

class GlobalCameraRadarService {
  static double _dist(double la1, double lo1, double la2, double lo2) {
    const p = 0.017453292519943295;
    final a = 0.5 - cos((la2 - la1) * p) / 2 + cos(la1 * p) * cos(la2 * p) * (1 - cos((lo2 - lo1) * p)) / 2;
    return 12742000 * asin(sqrt(a));
  }
  static Future<(List<DetectedCamera>, String)> scanNearbyCameras(double lat, double lng, {int radiusMeters = 15000}) async {
    final List<DetectedCamera> results = [];
    String err = '';
    final q = '[out:json][timeout:10];(node["man_made"="surveillance"](around:$radiusMeters,$lat,$lng);node["highway"="speed_camera"](around:$radiusMeters,$lat,$lng););out body 100;';
    for (final ep in ['https://overpass-api.' + 'de/api/interpreter', 'https://overpass.kumi.' + 'systems/api/interpreter']) {
      if (results.isNotEmpty) break;
      try {
        final res = await http.post(Uri.parse(ep), headers: {'Content-Type': 'application/x-www-form-urlencoded', 'User-Agent': 'FamilyR/4.0'}, body: 'data=${Uri.encodeQueryComponent(q)}').timeout(const Duration(seconds: 10));
        final b = utf8.decode(res.bodyBytes).trim();
        if (res.statusCode == 200 && b.startsWith('{')) {
          for (var el in ((jsonDecode(b)['elements'] as List?) ?? [])) {
            final cLat = (el['lat'] as num?)?.toDouble(); final cLng = (el['lon'] as num?)?.toDouble();
            if (cLat == null || cLng == null) continue;
            final tags = (el['tags'] as Map<String, dynamic>?) ?? {};
            results.add(DetectedCamera(id: '${el['id']}', title: '${tags['name'] ?? tags['operator'] ?? (tags['highway'] == 'speed_camera' ? 'Trafik Kamerası' : 'Güvenlik Kamerası')}', type: '${tags['surveillance:type'] ?? 'Dış Mekan'}', lat: cLat, lng: cLng, distanceMeters: _dist(lat, lng, cLat, cLng), streamUrl: (tags['contact:webcam'] ?? tags['url'])?.toString()));
          }
        } else { err = 'Sunucu yoğun, Yenile butonuna basın.'; }
      } catch (_) { err = 'Bağlantı zaman aşımı, Yenile butonuna basın.'; }
    }
    results.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return (results, err);
  }
}

class GlobalCameraRadarScreen extends StatefulWidget {
  final RegisteredItem item;
  final Future<void> Function() onSave;
  const GlobalCameraRadarScreen({super.key, required this.item, required this.onSave});
  @override
  State<GlobalCameraRadarScreen> createState() => _GlobalCameraRadarScreenState();
}

class _GlobalCameraRadarScreenState extends State<GlobalCameraRadarScreen> {
  bool _loading = true;
  List<DetectedCamera> _cams = [];
  String _msg = '';
  late double _lat, _lng;
  @override
  void initState() { super.initState(); _lat = widget.item.lat; _lng = widget.item.lng; _scan(); }

  Future<void> _scan() async {
    setState(() => _loading = true);
    try {
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(timeLimit: Duration(seconds: 4)));
      _lat = pos.latitude; _lng = pos.longitude; widget.item.lat = _lat; widget.item.lng = _lng; await widget.onSave();
    } catch (_) {}
    final (list, note) = await GlobalCameraRadarService.scanNearbyCameras(_lat, _lng);
    if (mounted) setState(() { _cams = list; _msg = note; _loading = false; });
  }

  @override
  Widget build(BuildContext context) {
    final tile = 'https://tile.openstreetmap.' + 'org/{z}/{x}/{y}.png';
    return BgScaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, foregroundColor: Colors.white, title: Text('${widget.item.name} - Kameralar'), actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _scan), IconButton(icon: const Icon(Icons.home), onPressed: () => Navigator.popUntil(context, (r) => r.isFirst))]),
      child: _loading ? const Center(child: CircularProgressIndicator(color: Color(0xFF2AA8A8))) : Column(children: [
        SizedBox(height: 210, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ClipRRect(borderRadius: BorderRadius.circular(16), child: FlutterMap(options: MapOptions(initialCenter: LatLng(_lat, _lng), initialZoom: 12), children: [
          TileLayer(urlTemplate: tile, userAgentPackageName: 'com.familyr.family_r'),
          MarkerLayer(markers: [Marker(point: LatLng(_lat, _lng), width: 46, height: 46, child: const Icon(Icons.person_pin_circle, color: Colors.redAccent, size: 42)), ..._cams.take(60).map((c) => Marker(point: LatLng(c.lat, c.lng), width: 32, height: 32, child: const Icon(Icons.videocam, color: Color(0xFF4ADE80), size: 26)))]),
        ])))),
        Padding(padding: const EdgeInsets.all(10), child: glassCard(child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text('15 km Çevrede: ${_cams.length} Kamera', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)))), Text('${_lat.toStringAsFixed(4)}, ${_lng.toStringAsFixed(4)}', style: const TextStyle(fontSize: 12))]))),
        Expanded(child: _cams.isEmpty ? Center(child: Text(_msg.isEmpty ? 'Kayıtlı açık kamera bulunamadı.' : _msg)) : ListView.builder(padding: const EdgeInsets.symmetric(horizontal: 12), itemCount: _cams.length, itemBuilder: (_, i) {
          final c = _cams[i]; final live = c.streamUrl != null && c.streamUrl!.startsWith('http');
          return Padding(padding: const EdgeInsets.only(bottom: 8), child: glassCard(padding: const EdgeInsets.all(10), child: Row(children: [
            const Icon(Icons.videocam, color: Color(0xFF4ADE80)), const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(c.title, style: const TextStyle(fontWeight: FontWeight.bold)), Text('Mesafe: ${c.distanceMeters.toInt()} m • ${c.lat.toStringAsFixed(4)}, ${c.lng.toStringAsFixed(4)}', style: const TextStyle(fontSize: 12, color: Colors.white70))])),
            ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveCameraPlayerScreen(title: c.title, streamUrl: live ? c.streamUrl! : ''))), child: Text(live ? 'İzle' : 'Yayın')),
          ])));
        })),
      ]),
    );
  }
}