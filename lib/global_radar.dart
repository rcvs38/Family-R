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
  final String id;
  final String title;
  final String type;
  final double lat;
  final double lng;
  final double distanceMeters;
  final String? streamUrl;

  DetectedCamera({
    required this.id,
    required this.title,
    required this.type,
    required this.lat,
    required this.lng,
    required this.distanceMeters,
    this.streamUrl,
  });
}

class GlobalCameraRadarService {
  static double _calcDistance(double lat1, double lon1, double lat2, double lon2) {
    const p = 0.017453292519943295;
    final a = 0.5 - cos((lat2 - lat1) * p) / 2 +
        cos(lat1 * p) * cos(lat2 * p) * (1 - cos((lon2 - lon1) * p)) / 2;
    return 12742000 * asin(sqrt(a));
  }

  static Future<(List<DetectedCamera>, String)> scanNearbyCameras(double lat, double lng, {int radiusMeters = 20000}) async {
    final List<DetectedCamera> results = [];
    String debugNote = '';
    final q = '[out:json][timeout:12];(node["man_made"="surveillance"](around:$radiusMeters,$lat,$lng);node["highway"="speed_camera"](around:$radiusMeters,$lat,$lng););out body 120;';
    final ep1 = 'https://overpass-api.' + 'de/api/interpreter';
    final ep2 = 'https://overpass.kumi.' + 'systems/api/interpreter';

    for (final ep in [ep1, ep2]) {
      if (results.isNotEmpty) break;
      try {
        final res = await http.post(
          Uri.parse(ep),
          headers: {
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
            'User-Agent': 'FamilyR-SafetyApp/3.6 (https://github.com)',
          },
          body: 'data=${Uri.encodeQueryComponent(q)}',
        ).timeout(const Duration(seconds: 12));

        if (res.statusCode == 200) {
          final data = jsonDecode(utf8.decode(res.bodyBytes));
          final elements = (data['elements'] as List?) ?? [];
          for (var el in elements) {
            final cLat = (el['lat'] as num?)?.toDouble();
            final cLng = (el['lon'] as num?)?.toDouble();
            if (cLat == null || cLng == null) continue;
            final tags = (el['tags'] as Map<String, dynamic>?) ?? {};
            final dist = _calcDistance(lat, lng, cLat, cLng);
            final name = tags['name'] ?? tags['operator'] ?? (tags['highway'] == 'speed_camera' ? 'Trafik & Hız Kamerası' : 'Belediye / Çevre Güvenlik Kamerası');
            final camType = tags['surveillance:type'] ?? tags['surveillance'] ?? 'Dış Mekan Kamerası';
            final url = tags['contact:webcam'] ?? tags['url'] ?? tags['website'];

            results.add(DetectedCamera(
              id: '${el['id']}',
              title: '$name',
              type: '$camType',
              lat: cLat,
              lng: cLng,
              distanceMeters: dist,
              streamUrl: url?.toString(),
            ));
          }
        } else {
          debugNote = 'Sunucu Yanıtı: HTTP ${res.statusCode}';
        }
      } catch (e) {
        debugNote = 'Bağlantı Uyarısı: $e';
      }
    }

    results.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return (results, debugNote);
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
  List<DetectedCamera> _cameras = [];
  String _statusMsg = '';
  late double _lat;
  late double _lng;

  @override
  void initState() {
    super.initState();
    _lat = widget.item.lat;
    _lng = widget.item.lng;
    _runScan();
  }

  Future<void> _runScan() async {
    setState(() => _loading = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      final pos = await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(timeLimit: Duration(seconds: 4)));
      _lat = pos.latitude;
      _lng = pos.longitude;
      widget.item.lat = _lat;
      widget.item.lng = _lng;
      await widget.onSave();
    } catch (_) {}

    final (list, note) = await GlobalCameraRadarService.scanNearbyCameras(_lat, _lng, radiusMeters: 20000);
    if (!mounted) return;
    setState(() {
      _cameras = list;
      _statusMsg = note;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tileUrl = 'https://tile.openstreetmap.' + 'org/{z}/{x}/{y}.png';
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        title: Text('${widget.item.name} - Kamera Radarı'),
        actions: [IconButton(icon: const Icon(Icons.refresh), onPressed: _runScan)],
      ),
      child: _loading
          ? const Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              CircularProgressIndicator(color: Color(0xFF2AA8A8)),
              SizedBox(height: 12),
              Text('Dünya genelindeki açık harita ve trafik kameraları taranıyor...'),
            ]))
          : Column(children: [
              SizedBox(
                height: 230,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: FlutterMap(
                      options: MapOptions(initialCenter: LatLng(_lat, _lng), initialZoom: 11.5),
                      children: [
                        TileLayer(urlTemplate: tileUrl, userAgentPackageName: 'com.familyr.family_r'),
                        MarkerLayer(markers: [
                          Marker(point: LatLng(_lat, _lng), width: 50, height: 50, child: const Icon(Icons.person_pin_circle, color: Colors.redAccent, size: 44)),
                          ..._cameras.take(80).map((c) => Marker(
                            point: LatLng(c.lat, c.lng),
                            width: 36,
                            height: 36,
                            child: const Icon(Icons.videocam, color: Color(0xFF4ADE80), size: 28),
                          )),
                        ]),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: glassCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Expanded(child: Text('20 km Çevrede: ${_cameras.length} Kamera', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)))),
                    Text('${_lat.toStringAsFixed(4)}, ${_lng.toStringAsFixed(4)}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
                  ]),
                ),
              ),
              Expanded(
                child: _cameras.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(16),
                        child: Center(child: Text(_statusMsg.isEmpty ? 'Bu koordinatın 20 km çevresinde kayıtlı açık kamera bulunamadı.' : _statusMsg, textAlign: TextAlign.center)),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        itemCount: _cameras.length,
                        itemBuilder: (_, i) {
                          final c = _cameras[i];
                          final hasLive = c.streamUrl != null && c.streamUrl!.startsWith('http');
                          final distText = c.distanceMeters >= 1000
                              ? '${(c.distanceMeters / 1000).toStringAsFixed(1)} km'
                              : '${c.distanceMeters.toInt()} m';
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: glassCard(
                              padding: const EdgeInsets.all(12),
                              child: Row(children: [
                                Icon(hasLive ? Icons.live_tv : Icons.videocam_outlined, color: hasLive ? const Color(0xFF4ADE80) : const Color(0xFF2AA8A8), size: 28),
                                const SizedBox(width: 10),
                                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(c.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                                  Text('Mesafe: $distText • Tür: ${c.type}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
                                  Text('GPS: ${c.lat.toStringAsFixed(5)}, ${c.lng.toStringAsFixed(5)}', style: const TextStyle(fontSize: 11, color: Colors.white54)),
                                ])),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
                                  onPressed: () {
                                    Navigator.push(context, MaterialPageRoute(
                                      builder: (_) => LiveCameraPlayerScreen(

title: '${c.title} ($distText)',
streamUrl: hasLive ? c.streamUrl! : '',
),
));
},
child: Text(hasLive ? 'Canlı İzle' : 'Konum/Yayın'),
),
]),
),
);
},
),
),
]),
);
}
}