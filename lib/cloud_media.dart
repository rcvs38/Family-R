import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'models.dart';

class CloudService {
  static const String url = 'https://supabase.co';
  static const String anonKey = 'sb_publishable_ZuV68jLDhpwRkbnJ2iqD5Q_lxIkmLoO';
  static bool initialized = false;

  static Future<void> init() async {
    if (initialized) return;
    try {
      await Supabase.initialize(url: url, anonKey: anonKey);
      initialized = true;
    } catch (_) {}
  }

  static SupabaseClient get client => Supabase.instance.client;

  static Future<void> syncItem(RegisteredItem item, {String familyCode = 'FAM-2026-R'}) async {
    if (!initialized) return;
    try {
      await client.from('family_items').upsert({
        'id': item.id,
        'family_code': familyCode,
        'name': item.name,
        'category': item.category.index,
        'subtitle': item.subtitle,
        'status': item.status,
        'lat': item.lat,
        'lng': item.lng,
        'battery': item.battery,
        'rtsp_or_phone': item.rtspOrPhone,
        'extra_info': item.extraInfo,
        'guard_mode': item.guardMode,
        'speed_limit': item.speedLimit,
        'updated_at': DateTime.now().toIso8601String(),
      });
    } catch (_) {}
  }

  static Future<List<RegisteredItem>> fetchFamilyItems({String familyCode = 'FAM-2026-R'}) async {
    if (!initialized) return [];
    try {
      final res = await client.from('family_items').select().eq('family_code', familyCode);
      return (res as List).map((j) => RegisteredItem(
        id: j['id'],
        name: j['name'],
        category: ItemCategory.values[j['category'] ?? 0],
        subtitle: j['subtitle'] ?? '',
        status: j['status'] ?? 'Çevrimiçi',
        lat: (j['lat'] as num?)?.toDouble() ?? 50.1109,
        lng: (j['lng'] as num?)?.toDouble() ?? 8.6821,
        battery: j['battery'] ?? 100,
        rtspOrPhone: j['rtsp_or_phone'] ?? '',
        extraInfo: j['extra_info'] ?? '',
        guardMode: j['guard_mode'] ?? false,
        speedLimit: (j['speed_limit'] as num?)?.toDouble() ?? 130,
      )).toList();
    } catch (_) {
      return [];
    }
  }
}

class WalkieService {
  static final AudioRecorder _recorder = AudioRecorder();
  static final AudioPlayer _player = AudioPlayer();
  static String? _currentPath;

  static Future<void> startRecording() async {
    try {
      if (await _recorder.hasPermission()) {
        final dir = await getTemporaryDirectory();
        _currentPath = '${dir.path}/ptt_${DateTime.now().millisecondsSinceEpoch}.m4a';
        await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: _currentPath!);
      }
    } catch (_) {}
  }

  static Future<void> stopAndSend(String senderName, String targetId, {String familyCode = 'FAM-2026-R'}) async {
    try {
      final path = await _recorder.stop();
      if (path != null && File(path).existsSync()) {
        final bytes = await File(path).readAsBytes();
        final b64 = base64Encode(bytes);
        if (CloudService.initialized) {
          await CloudService.client.from('walkie_messages').insert({
            'family_code': familyCode,
            'sender_name': senderName,
            'target_id': targetId,
            'audio_base64': b64,
          });
        }
      }
    } catch (_) {}
  }

  static Future<void> playBase64(String b64) async {
    try {
      final dir = await getTemporaryDirectory();
      final f = File('${dir.path}/rx_${DateTime.now().millisecondsSinceEpoch}.m4a');
      await f.writeAsBytes(base64Decode(b64));
      await _player.play(DeviceFileSource(f.path));
    } catch (_) {}
  }
}

class LiveCameraPlayerScreen extends StatefulWidget {
  final String title;
  final String streamUrl;
  const LiveCameraPlayerScreen({super.key, required this.title, required this.streamUrl});

  @override
  State<LiveCameraPlayerScreen> createState() => _LiveCameraPlayerScreenState();
}

class _LiveCameraPlayerScreenState extends State<LiveCameraPlayerScreen> {
  late final Player _player;
  late final VideoController _controller;

  @override
  void initState() {
    super.initState();
    _player = Player();
    _controller = VideoController(_player);
    final url = widget.streamUrl.startsWith('http') || widget.streamUrl.startsWith('rtsp')
        ? widget.streamUrl
        : 'https://mux.dev';
    _player.open(Media(url));
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BgScaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(widget.title)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            glassCard(
              padding: const EdgeInsets.all(6),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Video(controller: _controller),
                ),
              ),
            ),
            const SizedBox(height: 12),
            glassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('● CANLI YAYIN AKIŞI (Donanım Hızlandırmalı)', style: TextStyle(color: Color(0xFF4ADE80), fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text('Kaynak: ${widget.streamUrl.isEmpty ? "Test Canlı Kamera Yayını (HLS/RTSP)" : widget.streamUrl}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}