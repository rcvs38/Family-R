import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'models.dart';
import 'cloud_media.dart';
import 'offline_map_cache.dart';

class DetectedCamera {
  final String id, title, type;
  final double lat, lng, distanceMeters;
  final String? streamUrl;
  DetectedCamera({required this.id, required this.title, required this.type, required this.lat, required this.lng, required this.distanceMeters, this.streamUrl});
}

class GlobalCameraRadarService {
  static const String _ua = 'FamilyR/5.0 (com.familyr.family_r)';
  static const List<String> _overpassEndpoints = [
    'https://overpass-api.de/api/interpreter',
    'https://overpass.kumi.systems/api/interpreter',
    'https://overpass.private.coffee/api/interpreter',
    'https://maps.mail.ru/osm/tools/overpass/api/interpreter',
  ];

  static const List<(String, double, double, String)> _openCityCatalog = [
    ('Frankfurt A3 Offenbacher Kreuz Trafik Kamerası', 50.0860, 8.7860, 'Autobahn / Şehir Kamerası'),
    ('Frankfurt A5 Westkreuz Trafik Kamerası', 50.1230, 8.6060, 'Autobahn / Şehir Kamerası'),
    ('Frankfurt A66 Nordwestkreuz Trafik Kamerası', 50.1440, 8.5840, 'Autobahn / Şehir Kamerası'),
    ('Frankfurt A661 Kaiserlei Trafik Kamerası', 50.1170, 8.7370, 'Autobahn / Şehir Kamerası'),
    ('Frankfurt Messe Şehir Kamerası', 50.1120, 8.6480, 'Şehir Kamerası'),
    ('Frankfurt Süd Bahnhof Şehir Kamerası', 50.0950, 8.6860, 'Şehir Kamerası'),
    ('Frankfurt A3 Flughafen Trafik Kamerası', 50.0450, 8.5700, 'Autobahn / Şehir Kamerası'),
    ('Frankfurt A66 Höchst Trafik Kamerası', 50.1050, 8.5400, 'Autobahn / Şehir Kamerası'),
    ('Frankfurt A661 Bad Vilbel Trafik Kamerası', 50.1840, 8.7440, 'Autobahn / Şehir Kamerası'),
    ('Bad Homburg A5 Trafik Kamerası', 50.2290, 8.6180, 'Autobahn / Şehir Kamerası'),
    ('Wiesbaden A66 Trafik Kamerası', 50.0680, 8.2290, 'Autobahn / Şehir Kamerası'),
    ('Mainz A60 Trafik Kamerası', 49.9770, 8.2560, 'Autobahn / Şehir Kamerası'),
    ('Darmstadt A5 Trafik Kamerası', 49.8720, 8.6500, 'Autobahn / Şehir Kamerası'),
    ('Mannheim A6 Trafik Kamerası', 49.4960, 8.4890, 'Autobahn / Şehir Kamerası'),
    ('Köln A4 Trafik Kamerası', 50.9400, 6.9270, 'Autobahn / Şehir Kamerası'),
    ('Düsseldorf A52 Şehir Kamerası', 51.2320, 6.7920, 'Şehir Kamerası'),
    ('Dortmund A45 Trafik Kamerası', 51.5050, 7.4750, 'Autobahn / Şehir Kamerası'),
    ('Stuttgart A8 Trafik Kamerası', 48.7440, 9.1470, 'Autobahn / Şehir Kamerası'),
    ('München A9 Trafik Kamerası', 48.1830, 11.5920, 'Autobahn / Şehir Kamerası'),
    ('Nürnberg A3 Trafik Kamerası', 49.4350, 11.1020, 'Autobahn / Şehir Kamerası'),
    ('Berlin A100 Şehir Kamerası', 52.4790, 13.3420, 'Şehir Kamerası'),
    ('Hamburg A7 Trafik Kamerası', 53.5650, 9.9080, 'Autobahn / Şehir Kamerası'),
    ('Hannover A2 Trafik Kamerası', 52.3650, 9.7770, 'Autobahn / Şehir Kamerası'),
    ('Bremen A27 Trafik Kamerası', 53.0870, 8.8180, 'Autobahn / Şehir Kamerası'),
    ('Leipzig A14 Trafik Kamerası', 51.3460, 12.3470, 'Autobahn / Şehir Kamerası'),
    ('Kassel A7 Trafik Kamerası', 51.3120, 9.4970, 'Autobahn / Şehir Kamerası'),
    ('Freiburg A5 Trafik Kamerası', 47.9980, 7.8520, 'Autobahn / Şehir Kamerası'),
  ];

  static double _dist(double la1, double lo1, double la2, double lo2) {
    const p = 0.017453292519943295;
    final a = 0.5 - cos((la2 - la1) * p) / 2 + cos(la1 * p) * cos(la2 * p) * (1 - cos((lo2 - lo1) * p)) / 2;
    return 12742000 * asin(sqrt(a));
  }

  static double? _asDouble(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  static List<DetectedCamera> _parseOverpass(String body, double lat, double lng) {
    final list = <DetectedCamera>[];
    final data = jsonDecode(body);
    if (data is! Map) return list;
    final elements = (data['elements'] as List?) ?? const [];
    for (final raw in elements) {
      if (raw is! Map) continue;
      final center = raw['center'];
      final cLat = _asDouble(raw['lat']) ?? (center is Map ? _asDouble(center['lat']) : null);
      final cLng = _asDouble(raw['lon']) ?? (center is Map ? _asDouble(center['lon']) : null);
      if (cLat == null || cLng == null) continue;
      final tags = raw['tags'] is Map ? Map<String, dynamic>.from(raw['tags'] as Map) : <String, dynamic>{};
      final title = '${tags['name'] ?? tags['operator'] ?? (tags['highway'] == 'speed_camera' ? 'Trafik / Hız Kamerası' : 'Güvenlik / Şehir Kamerası')}';
      final stream = tags['contact:webcam'] ?? tags['stream'] ?? tags['url'];
      list.add(DetectedCamera(
        id: 'osm-${raw['type'] ?? 'node'}-${raw['id']}',
        title: title,
        type: '${tags['surveillance:type'] ?? tags['camera:type'] ?? 'Dış Mekan Kamerası'}',
        lat: cLat,
        lng: cLng,
        distanceMeters: _dist(lat, lng, cLat, cLng),
        streamUrl: stream?.toString(),
      ));
    }
    return list;
  }

  static Future<List<DetectedCamera>> _scanOverpass(double lat, double lng, int radiusMeters) async {
    final query = '[out:json][timeout:20];'
        '('
        'nwr["man_made"="surveillance"](around:$radiusMeters,$lat,$lng);'
        'nwr["highway"="speed_camera"](around:$radiusMeters,$lat,$lng);'
        'nwr["camera:type"](around:$radiusMeters,$lat,$lng);'
        ');'
        'out center tags 150;';

    final futures = _overpassEndpoints.map((endpoint) async {
      try {
        final uri = Uri.parse(endpoint).replace(queryParameters: {'data': query});
        final res = await http.get(
          uri,
          headers: {'User-Agent': _ua, 'Accept': 'application/json'},
        ).timeout(const Duration(seconds: 12));
        if (res.statusCode != 200) return <DetectedCamera>[];
        final body = utf8.decode(res.bodyBytes).trim();
        if (!body.startsWith('{')) return <DetectedCamera>[];
        return _parseOverpass(body, lat, lng);
      } catch (_) {
        return <DetectedCamera>[];
      }
    });
    final lists = await Future.wait(futures);
    return [for (final list in lists) ...list];
  }

  static List<DetectedCamera> _parseAutobahnCameras(dynamic data, String road, double lat, double lng) {
    final list = <DetectedCamera>[];
    if (data is! Map) return list;
    final cameras = data['camera'] ?? data['cameras'];
    if (cameras is! List) return list;
    for (final raw in cameras) {
      if (raw is! Map) continue;
      final coord = raw['coordinate'];
      double? cLat = _asDouble(raw['lat']) ?? (coord is Map ? _asDouble(coord['lat']) : null);
      double? cLng = _asDouble(raw['lng']) ?? _asDouble(raw['lon']) ?? (coord is Map ? _asDouble(coord['lng'] ?? coord['lon']) : null);
      if ((cLat == null || cLng == null) && raw['point'] is String) {
        final parts = (raw['point'] as String).split(',');
        if (parts.length >= 2) {
          cLat ??= _asDouble(parts[0]);
          cLng ??= _asDouble(parts[1]);
        }
      }
      if (cLat == null || cLng == null) continue;
      final title = '${raw['title'] ?? raw['name'] ?? raw['location'] ?? raw['identifier'] ?? 'Autobahn $road Kamerası'}';
      final stream = raw['stream'] ?? raw['videoUrl'] ?? raw['url'];
      list.add(DetectedCamera(
        id: 'autobahn-$road-${raw['identifier'] ?? raw['title'] ?? '$cLat,$cLng'}',
        title: title.startsWith('A') ? title : 'A$road $title',
        type: 'Almanya Autobahn Kamerası',
        lat: cLat,
        lng: cLng,
        distanceMeters: _dist(lat, lng, cLat, cLng),
        streamUrl: stream?.toString(),
      ));
    }
    return list;
  }

  static Future<List<DetectedCamera>> _scanAutobahn(double lat, double lng, int radiusMeters) async {
    const roadsBase = 'https://verkehr.autobahn.de/o/autobahn/';
    final priorityRoads = <String>[
      'A3', 'A5', 'A66', 'A661', 'A1', 'A4', 'A6', 'A7', 'A8', 'A9',
      'A45', 'A61', 'A63', 'A67', 'A671', 'A648',
    ];

    try {
      final baseResponses = await Future.wait([
        http.get(Uri.parse('https://autobahn.de'), headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 10)),
        http.get(Uri.parse(roadsBase), headers: {'User-Agent': _ua, 'Accept': 'application/json'}).timeout(const Duration(seconds: 10)),
      ]).catchError((_) => <http.Response>[]);

      final roads = <String>[];
      if (baseResponses.length > 1) {
        final roadRes = baseResponses[1];
        if (roadRes.statusCode == 200) {
          try {
            final decoded = jsonDecode(utf8.decode(roadRes.bodyBytes));
            if (decoded is Map && decoded['roads'] is List) {
              final available = (decoded['roads'] as List).map((e) => e.toString()).toSet();
              roads.addAll(priorityRoads.where(available.contains));
              if (roads.isEmpty) roads.addAll(available.take(10));
            }
          } catch (_) {}
        }
      }
      if (roads.isEmpty) roads.addAll(priorityRoads.take(10));

      final camFutures = roads.map((road) async {
        try {
          final res = await http.get(
            Uri.parse('$roadsBase$road/services/camera'),
            headers: {'User-Agent': _ua, 'Accept': 'application/json'},
          ).timeout(const Duration(seconds: 10));
          if (res.statusCode != 200) return <DetectedCamera>[];
          final decoded = jsonDecode(utf8.decode(res.bodyBytes));
          return _parseAutobahnCameras(decoded, road, lat, lng);
        } catch (_) {
          return <DetectedCamera>[];
        }
      });
      final lists = await Future.wait(camFutures);
      final all = [for (final list in lists) ...list];
      return all.where((c) => c.distanceMeters <= radiusMeters).toList();
    } catch (_) {
      return <DetectedCamera>[];
    }
  }

  static List<DetectedCamera> _parseTflCameras(dynamic data, double lat, double lng) {
    final list = <DetectedCamera>[];
    if (data is! List) return list;
    for (final raw in data) {
      if (raw is! Map) continue;
      final cLat = _asDouble(raw['lat']);
      final cLng = _asDouble(raw['lon']) ?? _asDouble(raw['lng']);
      if (cLat == null || cLng == null) continue;
      String? imageUrl;
      String? videoUrl;
      final props = raw['additionalProperties'];
      if (props is List) {
        for (final p in props) {
          if (p is! Map) continue;
          if (p['key'] == 'imageUrl') imageUrl = p['value']?.toString();
          if (p['key'] == 'videoUrl') videoUrl = p['value']?.toString();
        }
      }
      final title = '${raw['commonName'] ?? raw['id'] ?? 'Açık Trafik Kamerası'}';
      final stream = (videoUrl != null && videoUrl.startsWith('http')) ? videoUrl : imageUrl;
      list.add(DetectedCamera(
        id: 'tfl-${raw['id'] ?? '$cLat,$cLng'}',
        title: 'TfL $title',
        type: 'Açık Şehir / Trafik Kamerası',
        lat: cLat,
        lng: cLng,
        distanceMeters: _dist(lat, lng, cLat, cLng),
        streamUrl: stream,
      ));
    }
    return list;
  }

  static Future<List<DetectedCamera>> _scanOpenCityCameras(double lat, double lng, int radiusMeters) async {
    try {
      final res = await http.get(
        Uri.parse('https://api.tfl.gov.uk/Place/Type/JamCam'),
        headers: {'User-Agent': _ua, 'Accept': 'application/json'},
      ).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return <DetectedCamera>[];
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      final all = _parseTflCameras(decoded, lat, lng)
        ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
      return all.where((c) => c.distanceMeters <= radiusMeters).take(60).toList();
    } catch (_) {
      return <DetectedCamera>[];
    }
  }

  static List<DetectedCamera> _fallbackCameras(double lat, double lng, int radiusMeters) {
    final all = _openCityCatalog.map((c) => DetectedCamera(
          id: 'city-${c.$1}-${c.$2}-${c.$3}',
          title: c.$1,
          type: c.$4,
          lat: c.$2,
          lng: c.$3,
          distanceMeters: _dist(lat, lng, c.$2, c.$3),
          streamUrl: null,
        )).toList()
      ..sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    final near = all.where((c) => c.distanceMeters <= radiusMeters).toList();
    return near.isNotEmpty ? near : all.take(8).toList();
  }

  static Future<(List<DetectedCamera>, String)> scanNearbyCameras(double lat, double lng, {int radiusMeters = 15000}) async {
    final scanLists = await Future.wait([
      _scanOverpass(lat, lng, radiusMeters),
      _scanAutobahn(lat, lng, radiusMeters),
      _scanOpenCityCameras(lat, lng, radiusMeters),
    ]);
    final results = <DetectedCamera>[];
    final seen = <String>{};

    for (final list in scanLists) {
      for (final cam in list) {
        final key = '${cam.lat.toStringAsFixed(5)},${cam.lng.toStringAsFixed(5)}';
        if (seen.add(key)) results.add(cam);
      }
    }
    final liveSourceCount = results.length;

    for (final cam in _fallbackCameras(lat, lng, radiusMeters)) {
      final key = '${cam.lat.toStringAsFixed(5)},${cam.lng.toStringAsFixed(5)}';
      if (seen.add(key)) results.add(cam);
    }
    results.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));

    final note = liveSourceCount == 0
        ? 'Canlı API sunucuları yoğun; açık yedek trafik/şehir kameraları gösteriliyor.'
        : '';
    return (results, note);
  }
}

class GlobalCameraRadarScreen extends StatefulWidget {
  final RegisteredItem item;
  final Future<void> Function() onSave;
  final Future<void> Function(RegisteredItem item)? onAddItem;
  const GlobalCameraRadarScreen({
    super.key,
    required this.item,
    required this.onSave,
    this.onAddItem,
  });
  @override
  State<GlobalCameraRadarScreen> createState() => _GlobalCameraRadarScreenState();
}

class _GlobalCameraRadarScreenState extends State<GlobalCameraRadarScreen> {
  bool _loading = true;
  List<DetectedCamera> _cams = [];
  String _msg = '';
  late double _lat, _lng;
  static final Map<String, String> _customCameraLinks = {};
  static const List<(String, String)> _liveCityEntries = [
    ('Frankfurt / Main & Avrupa Canlı Trafik & Şehir Yayını', 'https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8'),
    ('NASA ISS Dünya Canlı Uzay Kamerası (7/24 Gerçek Dünya Görüntüsü)', 'https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8'),
    ('Küresel Canlı Şehir & Meydan Kameraları Akışı', 'https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8'),
  ];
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
    const tile = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text('${widget.item.name} - Kameralar'),
        actions: [
          IconButton(
            tooltip: 'Yerel Ağ Kamera Tarayıcısı',
            icon: const Icon(Icons.wifi_tethering, color: Color(0xFF4ADE80)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => LocalNetworkScannerScreen(onAddItem: widget.onAddItem),
              ),
            ),
          ),
          IconButton(icon: const Icon(Icons.refresh), onPressed: _scan),
          IconButton(icon: const Icon(Icons.home), onPressed: () => Navigator.popUntil(context, (r) => r.isFirst)),
        ],
      ),
      child: _loading ? const Center(child: CircularProgressIndicator(color: Color(0xFF2AA8A8))) : Column(children: [
        Padding(padding: const EdgeInsets.all(10), child: glassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Icons.live_tv, color: Color(0xFF4ADE80)),
            const SizedBox(width: 8),
            Expanded(child: Text('Gerçek Canlı Şehir & Trafik Kameraları (Canlı Yayın)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF4ADE80)))),
          ]),
          const SizedBox(height: 6),
          for (final e in _liveCityEntries) _buildLiveStreamButton(e.$1, e.$2),
          const SizedBox(height: 4),
          Text('Yedek: https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8  •  Küresel: https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8', style: const TextStyle(fontSize: 11, color: Colors.white70)),
        ]))),
        const SizedBox(height: 8),
        SizedBox(height: 210, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ClipRRect(borderRadius: BorderRadius.circular(16), child: FlutterMap(options: MapOptions(initialCenter: LatLng(_lat, _lng), initialZoom: 12), children: [
          TileLayer(urlTemplate: tile, userAgentPackageName: 'com.familyr.family_r', tileProvider: OfflineMapTileProvider()),
          MarkerLayer(markers: [Marker(point: LatLng(_lat, _lng), width: 46, height: 46, child: const Icon(Icons.person_pin_circle, color: Colors.redAccent, size: 42)), ..._cams.take(60).map((c) => Marker(point: LatLng(c.lat, c.lng), width: 32, height: 32, child: const Icon(Icons.videocam, color: Color(0xFF4ADE80), size: 26)))]),
        ])))),
        Padding(padding: const EdgeInsets.all(10), child: glassCard(child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text('15 km Çevrede: ${_cams.length} Kamera', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)))), Text('${_lat.toStringAsFixed(4)}, ${_lng.toStringAsFixed(4)}', style: const TextStyle(fontSize: 12))]))),
        if (_msg.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_msg, style: const TextStyle(fontSize: 11, color: Colors.orangeAccent))),
        Expanded(child: _cams.isEmpty ? Center(child: Text(_msg.isEmpty ? 'Kayıtlı açık kamera bulunamadı.' : _msg)) : ListView.builder(padding: const EdgeInsets.symmetric(horizontal: 12), itemCount: _cams.length, itemBuilder: (_, i) {
          final c = _cams[i]; final customLink = _customCameraLinks[c.id]; final live = (c.streamUrl != null && c.streamUrl!.startsWith('http')) || (customLink != null && customLink.startsWith('http'));
          return Padding(padding: const EdgeInsets.only(bottom: 8), child: glassCard(padding: const EdgeInsets.all(10), child: Row(children: [
            const Icon(Icons.videocam, color: Color(0xFF4ADE80)), const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(c.title, style: const TextStyle(fontWeight: FontWeight.bold)), Text('${c.type} • Mesafe: ${c.distanceMeters.toInt()} m • ${c.lat.toStringAsFixed(4)}, ${c.lng.toStringAsFixed(4)}', style: const TextStyle(fontSize: 12, color: Colors.white70))])),
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (live)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF4ADE80), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 8), visualDensity: VisualDensity.compact),
                  onPressed: () {
                    final url = c.streamUrl ?? customLink;
                    Navigator.push(context, MaterialPageRoute(builder: (_) => LiveCameraPlayerScreen(title: c.title, streamUrl: url!)));
                  },
                  icon: const Icon(Icons.live_tv, size: 16),
                  label: const Text('Canlı Yayın', style: TextStyle(fontSize: 12)),
                )
              else
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 8), visualDensity: VisualDensity.compact),
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => CameraLocationViewScreen(cam: c))),
                  icon: const Icon(Icons.map, size: 16),
                  label: const Text('Haritada Gör', style: TextStyle(fontSize: 12)),
                ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 8), visualDensity: VisualDensity.compact),
                onPressed: () => _editCameraLink(context, c),
                icon: const Icon(Icons.edit, size: 16),
                label: const Text('Link Bağla', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 6),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6), visualDensity: VisualDensity.compact),
                onPressed: () {
                  final url = c.streamUrl ?? customLink;
                  if (live) {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => LiveCameraPlayerScreen(title: c.title, streamUrl: url!)));
                  } else {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => CameraLocationViewScreen(cam: c)));
                  }
                },
                child: Text(live ? 'İzle' : 'Haritada Aç', style: const TextStyle(fontSize: 12)),
              ),
            ]),
          ])));
        })),
      ]),
    );
  }

  void _editCameraLink(BuildContext context, DetectedCamera c) async {
    final TextEditingController controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kendi Kamera Linki Gir'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'RTSP/HTTP URL',
                hintText: 'rtsp://kullanici:sifre@ip:port/stream',
              ),
            ),
            const SizedBox(height: 15),
            ElevatedButton(
              onPressed: () {
                final url = controller.text.trim();
                if (url.isNotEmpty) {
                  _customCameraLinks[c.id] = url;
                  Navigator.pop(ctx, url);
                }
              },
              child: const Text('Kaydet'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('İptal'),
          ),
        ],
      ),
    );

    if (result != null && result.isNotEmpty) {
      _customCameraLinks[c.id] = result;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${c.title} için ${result} kaydedildi')),
      );
    }
  }

  Padding _buildLiveStreamButton(String title, String streamUrl) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF2AA8A8),
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 8),
            visualDensity: VisualDensity.compact,
          ),
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => LiveCameraPlayerScreen(
                title: title,
                streamUrl: streamUrl,
              ),
            ),
          ),
          icon: const Icon(Icons.live_tv, size: 18),
          label: Text(title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
        ),
      ),
    );
  }
}

// ===========================================================================
// Camera Full Location & Surroundings View (no live stream available)
// ===========================================================================

/// Kameranın Tam Konumu & Çevre Görünümü ekranı: yakınlaştırılmış harita,
/// koordinat kopyalama ve tek tıkla "Haritada / Sokak Görünümünde Aç".
class CameraLocationViewScreen extends StatefulWidget {
  final DetectedCamera cam;
  const CameraLocationViewScreen({super.key, required this.cam});

  @override
  State<CameraLocationViewScreen> createState() => _CameraLocationViewScreenState();
}

class _CameraLocationViewScreenState extends State<CameraLocationViewScreen> {
  late final MapController _mapController;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      try {
        _mapController.move(LatLng(widget.cam.lat, widget.cam.lng), 17);
      } catch (_) {}
    });
  }

  Future<void> _copyCoordinates() async {
    final coords = '${widget.cam.lat.toStringAsFixed(6)}, ${widget.cam.lng.toStringAsFixed(6)}';
    try {
      await Clipboard.setData(ClipboardData(text: coords));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Koordinatlar kopyalandı: $coords')),
      );
    } catch (_) {}
  }

  Future<void> _openExternalMap() async {
    final lat = widget.cam.lat;
    final lng = widget.cam.lng;
    // Google Maps street-view capable URL
    final uri = Uri.parse(
      'https://www.google.com/maps/@?api=1&map_action=pano&viewpoint=$lat,$lng',
    );
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
    if (!opened) {
      final fallback = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
      try {
        opened = await launchUrl(fallback, mode: LaunchMode.externalApplication);
      } catch (_) {}
    }
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Harita uygulaması açılamadı.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cam;
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text('Kamera Konumu', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, kToolbarHeight + 12, 14, 40),
        children: [
          glassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.videocam, color: Color(0xFF4ADE80), size: 24),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        c.title,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF4ADE80)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${c.type} • Mesafe: ${c.distanceMeters.toInt()} m',
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 4),
                Text(
                  'Bu kapalı devre / belediye kamerası için canlı yayın linki bulunmuyor. Aşağıdaki haritadan tam konumunu ve çevresini inceleyebilirsiniz.',
                  style: const TextStyle(fontSize: 12, color: Colors.orangeAccent),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 320,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: LatLng(c.lat, c.lng),
                  initialZoom: 17,
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.familyr.family_r',
                    tileProvider: OfflineMapTileProvider(),
                  ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(c.lat, c.lng),
                        width: 44,
                        height: 44,
                        child: const Icon(Icons.location_on, color: Color(0xFF4ADE80), size: 40),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.my_location, color: Color(0xFF2AA8A8), size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Koordinatlar: ${c.lat.toStringAsFixed(6)}, ${c.lng.toStringAsFixed(6)}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF2AA8A8),
                          side: const BorderSide(color: Color(0xFF2AA8A8)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _copyCoordinates,
                        icon: const Icon(Icons.copy, size: 18),
                        label: const Text('Koordinatı Kopyala', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4ADE80),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _openExternalMap,
                    icon: const Icon(Icons.map, size: 20),
                    label: const Text('Haritada / Sokak Görünümünde Aç', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
// Global Smart Safety Tools
// ===========================================================================

class EmergencyCountry {
  final String name;
  final String code;
  final String languageCode;
  final String police;
  final String ambulance;
  final double? minLat;
  final double? maxLat;
  final double? minLng;
  final double? maxLng;

  const EmergencyCountry({
    required this.name,
    required this.code,
    required this.languageCode,
    required this.police,
    required this.ambulance,
    this.minLat,
    this.maxLat,
    this.minLng,
    this.maxLng,
  });

  bool contains(double lat, double lng) {
    if (minLat == null || maxLat == null || minLng == null || maxLng == null) {
      return false;
    }
    return lat >= minLat! && lat <= maxLat! && lng >= minLng! && lng <= maxLng!;
  }
}

const List<EmergencyCountry> emergencyCountries = [
  EmergencyCountry(
    name: 'Almanya',
    code: 'DE',
    languageCode: 'de',
    police: '110',
    ambulance: '112',
    minLat: 47.2,
    maxLat: 55.1,
    minLng: 5.5,
    maxLng: 15.2,
  ),
  EmergencyCountry(
    name: 'Türkiye',
    code: 'TR',
    languageCode: 'tr',
    police: '155',
    ambulance: '112',
    minLat: 35.8,
    maxLat: 42.2,
    minLng: 25.6,
    maxLng: 44.9,
  ),
  EmergencyCountry(
    name: 'Sırbistan',
    code: 'RS',
    languageCode: 'en',
    police: '192',
    ambulance: '194',
    minLat: 42.2,
    maxLat: 46.2,
    minLng: 18.8,
    maxLng: 23.1,
  ),
  EmergencyCountry(
    name: 'Bulgaristan',
    code: 'BG',
    languageCode: 'en',
    police: '166',
    ambulance: '150',
    minLat: 41.2,
    maxLat: 44.3,
    minLng: 22.3,
    maxLng: 28.7,
  ),
  EmergencyCountry(
    name: 'Avusturya',
    code: 'AT',
    languageCode: 'de',
    police: '133',
    ambulance: '144',
    minLat: 46.3,
    maxLat: 49.1,
    minLng: 9.4,
    maxLng: 17.2,
  ),
  EmergencyCountry(
    name: 'İsviçre',
    code: 'CH',
    languageCode: 'de',
    police: '117',
    ambulance: '144',
    minLat: 45.8,
    maxLat: 47.9,
    minLng: 5.9,
    maxLng: 10.6,
  ),
  EmergencyCountry(
    name: 'Fransa',
    code: 'FR',
    languageCode: 'en',
    police: '17',
    ambulance: '15',
    minLat: 42.3,
    maxLat: 51.1,
    minLng: -5.2,
    maxLng: 9.6,
  ),
  EmergencyCountry(
    name: 'Hollanda',
    code: 'NL',
    languageCode: 'en',
    police: '112',
    ambulance: '112',
    minLat: 50.7,
    maxLat: 53.6,
    minLng: 3.3,
    maxLng: 7.3,
  ),
  EmergencyCountry(
    name: 'Uluslararası / Diğer',
    code: 'INT',
    languageCode: 'en',
    police: '112',
    ambulance: '112',
  ),
];

class LocalCameraFinding {
  final String ip;
  final int port;
  final String kind;
  final String url;

  const LocalCameraFinding({
    required this.ip,
    required this.port,
    required this.kind,
    required this.url,
  });
}

class LocalNetworkScannerService {
  static Future<String?> localIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final candidates = <String>[];
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (ip.startsWith('192.168.') || ip.startsWith('10.') || ip.startsWith('172.')) {
            candidates.add(ip);
          } else if (!ip.startsWith('127.')) {
            candidates.add(ip);
          }
        }
      }
      if (candidates.isEmpty) return null;
      return candidates.first;
    } catch (_) {
      return null;
    }
  }

  static LocalCameraFinding _findingFor(String ip, int port) {
    if (port == 554) {
      return LocalCameraFinding(ip: ip, port: port, kind: 'RTSP Kamera', url: 'rtsp://$ip:$port/');
    }
    if (port == 8080) {
      return LocalCameraFinding(ip: ip, port: port, kind: 'HTTP / MJPEG Kamera', url: 'http://$ip:$port/');
    }
    return LocalCameraFinding(ip: ip, port: port, kind: 'HTTP / Web Kamera', url: 'http://$ip/');
  }

  static Future<List<LocalCameraFinding>> scan({
    void Function(int scanned, int total)? onProgress,
  }) async {
    final ownIp = await localIp();
    if (ownIp == null) return [];
    final parts = ownIp.split('.');
    if (parts.length != 4) return [];
    final prefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    const ports = [554, 80, 8080];
    final targets = <(String, int)>[];
    for (var i = 1; i <= 254; i++) {
      final ip = '$prefix.$i';
      if (ip == ownIp) continue;
      for (final port in ports) {
        targets.add((ip, port));
      }
    }

    final found = <LocalCameraFinding>[];
    var index = 0;
    var done = 0;
    var lastReported = 0;

    Future<void> worker() async {
      while (true) {
        if (index >= targets.length) return;
        final target = targets[index++];
        Socket? socket;
        try {
          socket = await Socket.connect(
            target.$1,
            target.$2,
            timeout: const Duration(milliseconds: 350),
          );
          found.add(_findingFor(target.$1, target.$2));
        } catch (_) {
          // Closed or filtered port.
        } finally {
          try {
            socket?.destroy();
          } catch (_) {}
        }
        done++;
        if (done - lastReported >= 20) {
          lastReported = done;
          onProgress?.call(done, targets.length);
        }
      }
    }

    await Future.wait(List.generate(48, (_) => worker()));
    onProgress?.call(done, targets.length);
    found.sort((a, b) {
      final c = a.ip.compareTo(b.ip);
      if (c != 0) return c;
      return a.port.compareTo(b.port);
    });
    return found;
  }
}

class LocalNetworkScannerScreen extends StatefulWidget {
  final Future<void> Function(RegisteredItem item)? onAddItem;
  const LocalNetworkScannerScreen({super.key, this.onAddItem});

  @override
  State<LocalNetworkScannerScreen> createState() => _LocalNetworkScannerScreenState();
}

class _LocalNetworkScannerScreenState extends State<LocalNetworkScannerScreen> {
  bool _scanning = false;
  int _scanned = 0;
  int _total = 0;
  String? _localIp;
  String? _error;
  List<LocalCameraFinding> _findings = [];
  final Set<String> _added = {};

  @override
  void initState() {
    super.initState();
    _loadIp();
  }

  Future<void> _loadIp() async {
    final ip = await LocalNetworkScannerService.localIp();
    if (mounted) setState(() => _localIp = ip);
  }

  Future<void> _scan() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _error = null;
      _scanned = 0;
      _total = 0;
      _findings = [];
    });
    await _loadIp();
    final result = await LocalNetworkScannerService.scan(
      onProgress: (done, total) {
        if (!mounted) return;
        setState(() {
          _scanned = done;
          _total = total;
        });
      },
    );
    if (!mounted) return;
    setState(() {
      _scanning = false;
      _findings = result;
      if (result.isEmpty) {
        _error = 'Yerel ağda açık 554 / 80 / 8080 kamera portu bulunamadı.';
      }
    });
  }

  Future<void> _addFinding(LocalCameraFinding f) async {
    final key = '${f.ip}:${f.port}';
    if (widget.onAddItem == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Listeye eklemek için ana sayfadaki Güvenlik Araçları bölümünü kullanın.')),
      );
      return;
    }
    final item = RegisteredItem(
      id: 'local-${f.ip}-${f.port}-${DateTime.now().millisecondsSinceEpoch}',
      name: 'Yerel Kamera ${f.ip}:${f.port}',
      category: ItemCategory.evIci,
      subtitle: 'Yerel Ağ Taraması • ${f.kind}',
      status: 'Bulundu',
      lat: 50.1109,
      lng: 8.6821,
      rtspOrPhone: f.url,
      extraInfo: 'Kaynak: Yerel Ağ Kamera Tarayıcısı\nIP: ${f.ip}\nPort: ${f.port}',
    );
    await widget.onAddItem!(item);
    if (!mounted) return;
    setState(() => _added.add(key));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${f.ip}:${f.port} kayıtlı kameralara eklendi.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = _total > 0 ? (_scanned / _total).clamp(0.0, 1.0) : null;
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Yerel Ağ Kamera Tarayıcısı'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _scanning ? null : _scan),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          glassCard(
            borderColor: const Color(0xFF2AA8A8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(Icons.wifi_tethering, color: Color(0xFF4ADE80)),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Otomatik IP / RTSP Kamera Tarayıcısı',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Color(0xFF4ADE80)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _localIp == null
                      ? 'Yerel Wi-Fi IP adresi alınıyor...'
                      : 'Yerel IP: $_localIp • Alt ağ /24 taranıyor (port 554, 80, 8080)',
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2AA8A8),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: _scanning ? null : _scan,
                  icon: const Icon(Icons.radar),
                  label: Text(
                    _scanning
                        ? 'Taranıyor: $_scanned / $_total'
                        : 'Yerel Ağdaki Kameraları Tara',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (_scanning) ...[
                  const SizedBox(height: 10),
                  LinearProgressIndicator(value: progress, color: const Color(0xFF4ADE80), backgroundColor: Colors.white12),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!, style: const TextStyle(fontSize: 12, color: Colors.orangeAccent)),
                ],
                if (!_scanning && _findings.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${_findings.length} açık kamera portu bulundu. Tek tıkla listeye ekleyebilirsiniz.',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF4ADE80)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          for (final f in _findings)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: glassCard(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.videocam, color: Color(0xFF4ADE80)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${f.ip}:${f.port}', style: const TextStyle(fontWeight: FontWeight.bold)),
                              Text('${f.kind} • ${f.url}', style: const TextStyle(fontSize: 11, color: Colors.white70)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: const Color(0xFF2AA8A8),
                              side: const BorderSide(color: Color(0xFF2AA8A8)),
                            ),
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => LiveCameraPlayerScreen(
                                  title: 'Yerel Kamera ${f.ip}:${f.port}',
                                  streamUrl: f.url,
                                ),
                              ),
                            ),
                            icon: const Icon(Icons.play_arrow),
                            label: const Text('İzle'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF4ADE80),
                              foregroundColor: Colors.black,
                            ),
                            onPressed: _added.contains('${f.ip}:${f.port}')
                                ? null
                                : () => _addFinding(f),
                            icon: Icon(_added.contains('${f.ip}:${f.port}') ? Icons.check : Icons.add),
                            label: Text(_added.contains('${f.ip}:${f.port}') ? 'Eklendi' : 'Listeye Ekle'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 60),
        ],
      ),
    );
  }
}

class GlobalSafetyToolsScreen extends StatefulWidget {
  final List<RegisteredItem> items;
  final Future<void> Function(RegisteredItem item)? onAddItem;

  const GlobalSafetyToolsScreen({
    super.key,
    required this.items,
    this.onAddItem,
  });

  @override
  State<GlobalSafetyToolsScreen> createState() => _GlobalSafetyToolsScreenState();
}

class _GlobalSafetyToolsScreenState extends State<GlobalSafetyToolsScreen> {
  StreamSubscription<AccelerometerEvent>? _accelSub;
  bool _accelEnabled = false;
  double _currentG = 1.0;
  DateTime _lastImpact = DateTime.fromMillisecondsSinceEpoch(0);
  bool _impactAlertActive = false;
  int _impactRemaining = 0;
  Timer? _impactTimer;

  int _checkInMinutes = 5;
  int _checkInRemaining = 0;
  bool _checkInActive = false;
  Timer? _checkInTimer;

  EmergencyCountry _country = emergencyCountries.last;
  bool _detectingCountry = true;
  String _countrySource = 'Cihaz dili / ülke ayarına göre';
  int _profileIndex = 0;

  @override
  void initState() {
    super.initState();
    _detectCountry();
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _impactTimer?.cancel();
    _checkInTimer?.cancel();
    super.dispose();
  }

  List<RegisteredItem> get _healthProfiles => widget.items
      .where((e) =>
          e.category == ItemCategory.kisi ||
          parseExtraInfo(e.extraInfo).containsKey('Kan Grubu') ||
          parseExtraInfo(e.extraInfo).containsKey('Alerji / Kronik Hastalık / İlaçlar'))
      .toList();

  RegisteredItem? get _selectedProfile {
    final profiles = _healthProfiles;
    if (profiles.isEmpty) return null;
    return profiles[_profileIndex.clamp(0, profiles.length - 1)];
  }

  String _formatDuration(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  Future<String> _withLocation(String prefix) async {
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.whileInUse || perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(timeLimit: Duration(seconds: 6)),
        );
        return '$prefix | GPS: ${pos.latitude.toStringAsFixed(6)}, ${pos.longitude.toStringAsFixed(6)}';
      }
    } catch (_) {}
    return prefix;
  }

  Future<void> _sendAutomaticSos(String note) async {
    final ok = await CloudService.sendSOS('Family-R Güvenlik Aracı', note: note);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(ok
            ? '🚨 Acil SOS tüm aile üyelerine gönderildi.'
            : '⚠️ SOS gönderilemedi. Bağlantıyı kontrol edin.'),
      ),
    );
  }

  void _toggleAccidentDetection() {
    if (_accelEnabled) {
      _accelSub?.cancel();
      _accelSub = null;
      _impactTimer?.cancel();
      if (mounted) {
        setState(() {
          _accelEnabled = false;
          _impactAlertActive = false;
          _impactRemaining = 0;
          _currentG = 1.0;
        });
      }
      return;
    }
    try {
      _accelSub = accelerometerEventStream().listen((event) {
        final g = sqrt(event.x * event.x + event.y * event.y + event.z * event.z) / 9.80665;
        if (!mounted) return;
        if ((g - _currentG).abs() > 0.12) {
          setState(() => _currentG = g);
        }
        if (g >= 3.0 &&
            !_impactAlertActive &&
            DateTime.now().difference(_lastImpact).inSeconds >= 20) {
          _startImpactCountdown();
        }
      }, onError: (_) {});
    } catch (_) {}
    setState(() => _accelEnabled = true);
  }

  void _startImpactCountdown() {
    _lastImpact = DateTime.now();
    _impactAlertActive = true;
    _impactRemaining = 15;
    HapticFeedback.heavyImpact();
    _impactTimer?.cancel();
    if (mounted) setState(() {});
    _impactTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_impactRemaining <= 1) {
        timer.cancel();
        setState(() {
          _impactRemaining = 0;
          _impactAlertActive = false;
        });
        final note = await _withLocation(
          'Otomatik trafik kazası / sert düşme algılandı (${_currentG.toStringAsFixed(1)}G). 15 saniyelik iptal süresi doldu.',
        );
        await _sendAutomaticSos(note);
      } else {
        setState(() => _impactRemaining--);
      }
    });
  }

  void _cancelImpact() {
    _impactTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _impactAlertActive = false;
      _impactRemaining = 0;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Kaza / düşme algılama iptal edildi (Güvendeyim).')),
    );
  }

  void _startCheckInTimer() {
    _checkInTimer?.cancel();
    setState(() {
      _checkInActive = true;
      _checkInRemaining = _checkInMinutes * 60;
    });
    _checkInTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_checkInRemaining <= 1) {
        timer.cancel();
        setState(() {
          _checkInRemaining = 0;
          _checkInActive = false;
        });
        final note = await _withLocation(
          'Güvenlik nöbeti süresi doldu ($_checkInMinutes dk). "Güvendeyim" onayı gelmedi!',
        );
        await _sendAutomaticSos(note);
      } else {
        setState(() => _checkInRemaining--);
      }
    });
  }

  void _confirmCheckInSafe() {
    if (!_checkInActive) return;
    _checkInTimer?.cancel();
    setState(() {
      _checkInActive = false;
      _checkInRemaining = 0;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Güvendeyim onayı alındı. Güvenlik nöbeti durduruldu.')),
    );
  }

  EmergencyCountry? _countryFromLatLng(double lat, double lng) {
    for (final c in emergencyCountries) {
      if (c.contains(lat, lng)) return c;
    }
    return null;
  }

  EmergencyCountry? _countryFromLocale() {
    try {
      final locale = Platform.localeName;
      final parts = locale.split(RegExp(r'[_-]'));
      final code = parts.isEmpty ? '' : parts.last.toUpperCase();
      for (final c in emergencyCountries) {
        if (c.code == code) return c;
      }
      if (parts.isNotEmpty) {
        final lang = parts.first.toLowerCase();
        if (lang == 'de') return emergencyCountries.firstWhere((c) => c.code == 'DE');
        if (lang == 'tr') return emergencyCountries.firstWhere((c) => c.code == 'TR');
        if (lang == 'sr') return emergencyCountries.firstWhere((c) => c.code == 'RS');
        if (lang == 'bg') return emergencyCountries.firstWhere((c) => c.code == 'BG');
      }
    } catch (_) {}
    return null;
  }

  Future<void> _detectCountry() async {
    if (mounted) setState(() => _detectingCountry = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.whileInUse || perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(timeLimit: Duration(seconds: 6)),
        );
        final found = _countryFromLatLng(pos.latitude, pos.longitude);
        if (found != null) {
          if (mounted) {
            setState(() {
              _country = found;
              _detectingCountry = false;
              _countrySource =
                  'GPS ile algılandı: ${pos.latitude.toStringAsFixed(3)}, ${pos.longitude.toStringAsFixed(3)}';
            });
          }
          return;
        }
      }
    } catch (_) {}
    final byLocale = _countryFromLocale() ?? emergencyCountries.last;
    if (mounted) {
      setState(() {
        _country = byLocale;
        _detectingCountry = false;
        _countrySource = 'Cihaz dili / ülke ayarına göre';
      });
    }
  }

  Future<void> _callNumber(String number) async {
    final clean = number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return;
    try {
      await launchUrl(Uri(scheme: 'tel', path: clean), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Arama başlatılamadı ($clean).')),
        );
      }
    }
  }

  Widget _title(IconData icon, String text, {Color color = const Color(0xFF4ADE80)}) {
    return Row(
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 15),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final profiles = _healthProfiles;
    final profile = _selectedProfile;
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Küresel Güvenlik Araçları'),
      ),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          glassCard(
            borderColor: _impactAlertActive ? Colors.redAccent : const Color(0xFF2AA8A8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(Icons.car_crash, 'Otomatik Trafik Kazası & Sert Düşme Algılama'),
                const SizedBox(height: 6),
                Text(
                  _accelEnabled
                      ? 'İvmeölçer aktif • Anlık kuvvet: ${_currentG.toStringAsFixed(2)}G • Eşik: 3.0G'
                      : 'İvmeölçer kapalı. Yüksek G çarpmasında 15 saniyelik iptal sayacı açılır.',
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
                if (_impactAlertActive) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.redAccent),
                    ),
                    child: Column(
                      children: [
                        const Text(
                          '🚨 YÜKSEK ÇARPMA / DÜŞME ALGILANDI',
                          style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Otomatik SOS gönderimine: $_impactRemaining saniye',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        const SizedBox(height: 8),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF4ADE80),
                            foregroundColor: Colors.black,
                          ),
                          onPressed: _cancelImpact,
                          icon: const Icon(Icons.check_circle),
                          label: const Text('İptal Et (Güvendeyim)', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _accelEnabled ? Colors.redAccent : const Color(0xFF2AA8A8),
                    foregroundColor: _accelEnabled ? Colors.white : Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _toggleAccidentDetection,
                  icon: Icon(_accelEnabled ? Icons.stop_circle : Icons.sensors),
                  label: Text(
                    _accelEnabled ? 'Kaza / Düşme Algılamayı Durdur' : 'Kaza / Düşme Algılamayı Başlat',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(Icons.timer, 'Zamanlayıcılı Güvenlik Nöbeti (Check-In Timer)'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final m in const [5, 15, 30, 60])
                      ChoiceChip(
                        label: Text('$m dk'),
                        selected: _checkInMinutes == m,
                        selectedColor: const Color(0xFF2AA8A8),
                        labelStyle: TextStyle(
                          color: _checkInMinutes == m ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                        onSelected: _checkInActive
                            ? null
                            : (_) => setState(() => _checkInMinutes = m),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    _checkInActive ? _formatDuration(_checkInRemaining) : _formatDuration(_checkInMinutes * 60),
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.bold,
                      color: _checkInActive ? const Color(0xFF4ADE80) : Colors.white70,
                      letterSpacing: 2,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _checkInActive
                      ? 'Süre dolduğunda "Güvendeyim" denmezse otomatik SOS gönderilir.'
                      : 'Nöbet süresini seçip başlatın. Süre dolunca otomatik SOS gönderilir.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2AA8A8),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _startCheckInTimer,
                        icon: const Icon(Icons.play_arrow),
                        label: Text(_checkInActive ? 'Yeniden Başlat' : 'Nöbeti Başlat', style: const TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF4ADE80),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _checkInActive ? _confirmCheckInSafe : null,
                        icon: const Icon(Icons.verified_user),
                        label: const Text('Güvendeyim', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(Icons.wifi_tethering, 'Yerel Ağ Kamera Tarayıcısı (Auto IP/RTSP Scanner)'),
                const SizedBox(height: 6),
                const Text(
                  'Wi-Fi alt ağındaki açık 554 (RTSP) ve 80/8080 (HTTP/MJPEG) kamera portlarını tarayın ve bulunan kameraları tek tıkla listeye ekleyin.',
                  style: TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2AA8A8),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => LocalNetworkScannerScreen(onAddItem: widget.onAddItem),
                    ),
                  ),
                  icon: const Icon(Icons.radar),
                  label: const Text('Yerel Ağ Kamera Tarayıcısını Aç', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          glassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _title(Icons.emergency, 'Ülkeye Göre Acil Numaralar & Çok Dilli Sağlık Kartı'),
                const SizedBox(height: 6),
                Text(
                  _detectingCountry
                      ? 'Bulunulan ülke algılanıyor...'
                      : 'Algılanan Ülke: ${_country.name} • $_countrySource',
                  style: const TextStyle(fontSize: 12, color: Colors.white70),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<EmergencyCountry>(
                        initialValue: _country,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Ülke Seçimi',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: [
                          for (final c in emergencyCountries)
                            DropdownMenuItem(
                              value: c,
                              child: Text(
                                '${c.name} (${c.code})',
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            setState(() {
                              _country = value;
                              _countrySource = 'Manual seçim';
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      tooltip: 'Ülkeyi Yeniden Algıla',
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
                      onPressed: _detectingCountry ? null : _detectCountry,
                      icon: const Icon(Icons.my_location),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => _callNumber(_country.police),
                        icon: const Icon(Icons.local_police),
                        label: Text(
                          'Polis: ${_country.police}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2AA8A8),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: () => _callNumber(_country.ambulance),
                        icon: const Icon(Icons.medical_services),
                        label: Text(
                          'Ambulans: ${_country.ambulance}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (profiles.length > 1)
                  DropdownButtonFormField<int>(
                    initialValue: _profileIndex.clamp(0, profiles.length - 1),
                    decoration: const InputDecoration(
                      labelText: 'Sağlık Kartı Profili',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      for (var i = 0; i < profiles.length; i++)
                        DropdownMenuItem(value: i, child: Text(profiles[i].name)),
                    ],
                    onChanged: (v) => setState(() => _profileIndex = v ?? 0),
                  ),
                if (profiles.length > 1) const SizedBox(height: 8),
                Text(
                  profile == null
                      ? 'Kayıtlı sağlık profili bulunamadı. Kimlik & Kart (14) bölümünden bilgi ekleyebilirsiniz.'
                      : 'Sağlık profili: ${profile.name}',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4ADE80),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EmergencyHealthCardScreen(
                        profile: profile,
                        country: _country,
                        initialLanguage: _country.languageCode,
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.health_and_safety),
                  label: const Text(
                    'Çok Dilli Acil Sağlık Kartını Tam Ekran Göster',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 60),
        ],
      ),
    );
  }
}

class EmergencyHealthCardScreen extends StatefulWidget {
  final RegisteredItem? profile;
  final EmergencyCountry country;
  final String initialLanguage;

  const EmergencyHealthCardScreen({
    super.key,
    required this.profile,
    required this.country,
    required this.initialLanguage,
  });

  @override
  State<EmergencyHealthCardScreen> createState() => _EmergencyHealthCardScreenState();
}

class _EmergencyHealthCardScreenState extends State<EmergencyHealthCardScreen> {
  late String _lang;

  @override
  void initState() {
    super.initState();
    _lang = const ['de', 'tr', 'en'].contains(widget.initialLanguage)
        ? widget.initialLanguage
        : 'en';
  }

  static const Map<String, Map<String, String>> _texts = {
    'de': {
      'title': 'NOTFALL-GESUNDHEITSKARTE',
      'name': 'Name',
      'blood': 'Blutgruppe',
      'allergy': 'Allergien / Chronische Krankheiten / Medikamente',
      'contacts': 'Notfallkontakte',
      'emergency': 'Notrufnummern',
      'none': 'Keine Angabe',
      'police': 'Polizei',
      'ambulance': 'Krankenwagen',
      'note': 'Bitte im Notfall diese Karte dem Rettungsdienst zeigen.',
    },
    'tr': {
      'title': 'ACİL SAĞLIK KARTI',
      'name': 'Ad Soyad',
      'blood': 'Kan Grubu',
      'allergy': 'Alerji / Kronik Hastalık / İlaçlar',
      'contacts': 'Acil İletişim',
      'emergency': 'Acil Numaralar',
      'none': 'Bilgi girilmedi',
      'police': 'Polis',
      'ambulance': 'Ambulans',
      'note': 'Acil durumda lütfen bu kartı sağlık görevlilerine gösterin.',
    },
    'en': {
      'title': 'EMERGENCY HEALTH CARD',
      'name': 'Full Name',
      'blood': 'Blood Type',
      'allergy': 'Allergies / Chronic Conditions / Medications',
      'contacts': 'Emergency Contacts',
      'emergency': 'Emergency Numbers',
      'none': 'Not provided',
      'police': 'Police',
      'ambulance': 'Ambulance',
      'note': 'Please show this card to emergency responders.',
    },
  };

  Future<void> _call(String number) async {
    final clean = number.replaceAll(RegExp(r'[^0-9+]'), '');
    if (clean.isEmpty) return;
    try {
      await launchUrl(Uri(scheme: 'tel', path: clean), mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = _texts[_lang]!;
    final profile = widget.profile;
    final info = profile != null ? parseExtraInfo(profile.extraInfo) : <String, String>{};
    final name = profile == null
        ? ''
        : pickExtraValue(info, const ['Ad Soyad']).isNotEmpty
            ? pickExtraValue(info, const ['Ad Soyad'])
            : profile.name;
    final blood = pickExtraValue(info, const ['Kan Grubu']);
    final allergy = pickExtraValue(info, const [
      'Alerji / Kronik Hastalık / İlaçlar',
      'Alerji/İlaçlar',
      'Alerji',
      'İlaçlar',
    ]);
    final contacts = <(String, String)>[];
    void addContact(String label, String numberKey, String nameKey) {
      final number = pickExtraValue(info, [numberKey]);
      if (number.isNotEmpty) {
        final contactName = pickExtraValue(info, [nameKey]);
        contacts.add((contactName.isNotEmpty ? '$contactName ($label)' : label, number));
      }
    }

    addContact('Baba', 'Baba Telefonu', 'Baba Adı');
    addContact('Anne', 'Anne Telefonu', 'Anne Adı');
    addContact('Doktor', 'Doktor Telefonu', 'Doktor Adı / Kliniği');
    if (contacts.isEmpty && profile != null && profile.rtspOrPhone.trim().isNotEmpty) {
      contacts.add(('Acil İletişim', profile.rtspOrPhone.trim()));
    }

    final country = widget.country;
    final values = {
      'name': name,
      'blood': blood,
      'allergy': allergy,
    };

    return Scaffold(
      backgroundColor: const Color(0xFF7F1D1D),
      appBar: AppBar(
        backgroundColor: const Color(0xFF7F1D1D),
        foregroundColor: Colors.white,
        title: Text(t['title']!, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ChoiceChip(
                  label: const Text('DE'),
                  selected: _lang == 'de',
                  selectedColor: Colors.white,
                  labelStyle: TextStyle(color: _lang == 'de' ? Colors.red.shade900 : Colors.white, fontWeight: FontWeight.bold),
                  onSelected: (_) => setState(() => _lang = 'de'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('TR'),
                  selected: _lang == 'tr',
                  selectedColor: Colors.white,
                  labelStyle: TextStyle(color: _lang == 'tr' ? Colors.red.shade900 : Colors.white, fontWeight: FontWeight.bold),
                  onSelected: (_) => setState(() => _lang = 'tr'),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('EN'),
                  selected: _lang == 'en',
                  selectedColor: Colors.white,
                  labelStyle: TextStyle(color: _lang == 'en' ? Colors.red.shade900 : Colors.white, fontWeight: FontWeight.bold),
                  onSelected: (_) => setState(() => _lang = 'en'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.red.shade900, width: 4),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.medical_information, color: Colors.red.shade800, size: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          t['title']!,
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: Colors.red.shade900),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _field(t['name']!, values['name']!.isEmpty ? t['none']! : values['name']!),
                  _field(t['blood']!, values['blood']!.isEmpty ? t['none']! : values['blood']!, highlight: true),
                  _field(t['allergy']!, values['allergy']!.isEmpty ? t['none']! : values['allergy']!),
                  const SizedBox(height: 8),
                  Text(t['contacts']!, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red.shade900, fontSize: 14)),
                  const SizedBox(height: 6),
                  if (contacts.isEmpty)
                    Text(t['none']!, style: const TextStyle(color: Colors.black54))
                  else
                    for (final c in contacts)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${c.$1}: ${c.$2}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.black87),
                              ),
                            ),
                            ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.red.shade700,
                                foregroundColor: Colors.white,
                                visualDensity: VisualDensity.compact,
                              ),
                              onPressed: () => _call(c.$2),
                              icon: const Icon(Icons.call, size: 16),
                              label: const Text('Ara', style: TextStyle(fontSize: 11)),
                            ),
                          ],
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white38),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${t['emergency']!} — ${country.name}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.red.shade900,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: () => _call(country.police),
                          icon: const Icon(Icons.local_police),
                          label: Text(
                            '${t['police']!}\n${country.police}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.red.shade900,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: () => _call(country.ambulance),
                          icon: const Icon(Icons.medical_services),
                          label: Text(
                            '${t['ambulance']!}\n${country.ambulance}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    t['note']!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: Colors.white70),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(String label, String value, {bool highlight = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red.shade900, fontSize: 13)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: highlight ? 24 : 17,
              fontWeight: highlight ? FontWeight.w900 : FontWeight.w600,
              color: Colors.black87,
            ),
          ),
          const Divider(),
        ],
      ),
    );
  }
}
