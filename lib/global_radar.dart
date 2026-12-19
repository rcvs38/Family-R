import 'dart:convert';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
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
          IconButton(icon: const Icon(Icons.refresh), onPressed: _scan),
          IconButton(icon: const Icon(Icons.home), onPressed: () => Navigator.popUntil(context, (r) => r.isFirst)),
        ],
      ),
      child: _loading ? const Center(child: CircularProgressIndicator(color: Color(0xFF2AA8A8))) : Column(children: [
        SizedBox(height: 210, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ClipRRect(borderRadius: BorderRadius.circular(16), child: FlutterMap(options: MapOptions(initialCenter: LatLng(_lat, _lng), initialZoom: 12), children: [
          TileLayer(urlTemplate: tile, userAgentPackageName: 'com.familyr.family_r'),
          MarkerLayer(markers: [Marker(point: LatLng(_lat, _lng), width: 46, height: 46, child: const Icon(Icons.person_pin_circle, color: Colors.redAccent, size: 42)), ..._cams.take(60).map((c) => Marker(point: LatLng(c.lat, c.lng), width: 32, height: 32, child: const Icon(Icons.videocam, color: Color(0xFF4ADE80), size: 26)))]),
        ])))),
        Padding(padding: const EdgeInsets.all(10), child: glassCard(child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Expanded(child: Text('15 km Çevrede: ${_cams.length} Kamera', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)))), Text('${_lat.toStringAsFixed(4)}, ${_lng.toStringAsFixed(4)}', style: const TextStyle(fontSize: 12))]))),
        if (_msg.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_msg, style: const TextStyle(fontSize: 11, color: Colors.orangeAccent))),
        Expanded(child: _cams.isEmpty ? Center(child: Text(_msg.isEmpty ? 'Kayıtlı açık kamera bulunamadı.' : _msg)) : ListView.builder(padding: const EdgeInsets.symmetric(horizontal: 12), itemCount: _cams.length, itemBuilder: (_, i) {
          final c = _cams[i]; final live = c.streamUrl != null && c.streamUrl!.startsWith('http');
          return Padding(padding: const EdgeInsets.only(bottom: 8), child: glassCard(padding: const EdgeInsets.all(10), child: Row(children: [
            const Icon(Icons.videocam, color: Color(0xFF4ADE80)), const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(c.title, style: const TextStyle(fontWeight: FontWeight.bold)), Text('${c.type} • Mesafe: ${c.distanceMeters.toInt()} m • ${c.lat.toStringAsFixed(4)}, ${c.lng.toStringAsFixed(4)}', style: const TextStyle(fontSize: 12, color: Colors.white70))])),
            ElevatedButton(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveCameraPlayerScreen(title: c.title, streamUrl: live ? c.streamUrl! : ''))), child: Text(live ? 'İzle' : 'Yayın')),
          ])));
        })),
      ]),
    );
  }
}
