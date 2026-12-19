import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'models.dart';

/// Supabase cloud layer: phone-OTP auth, per-user family codes,
/// item sync, walkie realtime, SOS alerts.
class CloudService {
  static const String url = 'https://supabase.co';
  static const String publishableKey = 'sb_publishable_ZuV68jLDhpwRkbnJ2iqD5Q_lxIkmLoO';
  static bool initialized = false;

  static RealtimeChannel? _walkieChannel;
  static RealtimeChannel? _sosChannel;
  static String? _cachedFamilyCode;

  static Future<void> init() async {
    if (initialized) return;
    try {
      await Supabase.initialize(url: url, publishableKey: publishableKey);
      initialized = true;
    } catch (_) {}
  }

  static SupabaseClient get client => Supabase.instance.client;

  // ------------------------------------------------------------------
  // Authentication (Supabase phone OTP)
  // ------------------------------------------------------------------

  /// Sends a real SMS OTP to [phone] via Supabase Auth.
  static Future<bool> sendOtp(String phone) async {
    if (!initialized) return false;
    try {
      await client.auth.signInWithOtp(phone: phone);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Verifies the SMS code. Returns true when the session was created.
  static Future<bool> verifyOtp(String phone, String token) async {
    if (!initialized) return false;
    try {
      final res = await client.auth.verifyOTP(
        phone: phone,
        token: token,
        type: OtpType.sms,
      );
      return res.session != null || res.user != null;
    } catch (_) {
      return false;
    }
  }

  static String? get currentUserId => initialized ? client.auth.currentUser?.id : null;
  static String? get currentUserPhone => initialized ? client.auth.currentUser?.phone : null;

  static Future<void> signOut() async {
    _cachedFamilyCode = null;
    await stopRealtime();
    if (initialized) {
      try { await client.auth.signOut(); } catch (_) {}
    }
  }

  // ------------------------------------------------------------------
  // Family code: per-user, random, invite-based (replaces FAM-2026-R)
  // ------------------------------------------------------------------

  static String _randomFamilyCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rnd = Random.secure();
    return List.generate(8, (_) => chars[rnd.nextInt(chars.length)]).join();
  }

  /// Returns the family code of the logged-in user.
  /// Creates a fresh random code (role: owner) on first login.
  static Future<String> ensureFamilyCode() async {
    final uid = currentUserId;
    if (uid == null) return '';
    if (_cachedFamilyCode != null) return _cachedFamilyCode!;
    try {
      final rows = await client
          .from('family_members')
          .select('family_code')
          .eq('user_id', uid)
          .order('joined_at')
          .limit(1);
      if (rows.isNotEmpty) {
        _cachedFamilyCode = rows.first['family_code'] as String?;
      }
    } catch (_) {}
    if (_cachedFamilyCode == null || _cachedFamilyCode!.isEmpty) {
      final code = _randomFamilyCode();
      try {
        await client.from('family_members').insert({
          'user_id': uid,
          'family_code': code,
          'role': 'owner',
        });
        _cachedFamilyCode = code;
      } catch (_) {}
    }
    return _cachedFamilyCode ?? '';
  }

  /// Joins an existing family using an invite code. Returns true on success.
  static Future<bool> joinFamily(String inviteCode) async {
    final uid = currentUserId;
    if (uid == null || inviteCode.trim().isEmpty) return false;
    final code = inviteCode.trim().toUpperCase();
    try {
      await client.from('family_members').insert({
        'user_id': uid,
        'family_code': code,
        'role': 'member',
      });
      _cachedFamilyCode = code;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Leaves a family code (removes membership row).
  static Future<void> leaveFamily(String code) async {
    final uid = currentUserId;
    if (uid == null) return;
    try {
      await client.from('family_members').delete().eq('user_id', uid).eq('family_code', code);
      _cachedFamilyCode = null;
    } catch (_) {}
  }

  // ------------------------------------------------------------------
  // Item sync (family_items)
  // ------------------------------------------------------------------

  static Future<void> syncItem(RegisteredItem item) async {
    if (!initialized) return;
    final familyCode = await ensureFamilyCode();
    if (familyCode.isEmpty) return;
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

  static Future<List<RegisteredItem>> fetchFamilyItems() async {
    if (!initialized) return [];
    final familyCode = await ensureFamilyCode();
    if (familyCode.isEmpty) return [];
    try {
      final res = await client.from('family_items').select().eq('family_code', familyCode);
      return (res as List).map((j) => RegisteredItem(
        id: (j as Map)['id'].toString(),
        name: j['name'] ?? '',
        category: ItemCategory.values[j['category'] ?? 0],
        subtitle: j['subtitle'] ?? '',
        status: j['status'] ?? 'Çevrimiçi',
        lat: (j['lat'] as num?)?.toDouble() ?? 50.1109,
        lng: (j['lng'] as num?)?.toDouble() ?? 8.6821,
        battery: (j['battery'] as num?)?.toInt() ?? 100,
        rtspOrPhone: j['rtsp_or_phone'] ?? '',
        extraInfo: j['extra_info'] ?? '',
        guardMode: j['guard_mode'] ?? false,
        speedLimit: (j['speed_limit'] as num?)?.toDouble() ?? 130,
      )).toList();
    } catch (_) {
      return [];
    }
  }

  // ------------------------------------------------------------------
  // Walkie-talkie realtime (Supabase Realtime -> playBase64)
  // ------------------------------------------------------------------

  /// Subscribes to inserts on walkie_messages for the current family.
  /// Incoming audio is played via [WalkieService.playBase64].
  static Future<void> startWalkieRealtime() async {
    if (!initialized) return;
    final familyCode = await ensureFamilyCode();
    if (familyCode.isEmpty) return;
    await _stopWalkieChannel();
    _walkieChannel = client.channel('walkie-$familyCode');
    _walkieChannel!.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'walkie_messages',
      callback: (PostgresChangePayload payload) {
        final rec = payload.newRecord;
        final senderId = rec['sender_id'] as String?;
        // Do not replay our own messages.
        if (senderId != null && senderId == currentUserId) return;
        final b64 = rec['audio_base64'] as String?;
        if (b64 != null && b64.isNotEmpty) {
          WalkieService.playBase64(b64);
        }
      },
    );
    _walkieChannel!.subscribe();
  }

  static Future<void> _stopWalkieChannel() async {
    if (_walkieChannel != null) {
      try { await client.removeChannel(_walkieChannel!); } catch (_) {}
      _walkieChannel = null;
    }
  }

  /// Subscribes to SOS alerts for the current family.
  static Future<void> startSosRealtime(void Function(String sender, String note) onSos) async {
    if (!initialized) return;
    final familyCode = await ensureFamilyCode();
    if (familyCode.isEmpty) return;
    await _stopSosChannel();
    _sosChannel = client.channel('sos-$familyCode');
    _sosChannel!.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'sos_alerts',
      callback: (PostgresChangePayload payload) {
        final rec = payload.newRecord;
        final senderId = rec['sender_id'] as String?;
        if (senderId != null && senderId == currentUserId) return;
        onSos(rec['sender_name'] as String? ?? 'Aile Üyesi', rec['note'] as String? ?? 'SOS');
      },
    );
    _sosChannel!.subscribe();
  }

  static Future<void> _stopSosChannel() async {
    if (_sosChannel != null) {
      try { await client.removeChannel(_sosChannel!); } catch (_) {}
      _sosChannel = null;
    }
  }

  static Future<void> stopRealtime() async {
    await _stopWalkieChannel();
    await _stopSosChannel();
  }

  // ------------------------------------------------------------------
  // SOS
  // ------------------------------------------------------------------

  /// Sends a real SOS alert to the whole family (insert into sos_alerts,
  /// delivered to other members through Supabase Realtime).
  static Future<bool> sendSOS(String senderName, {String note = 'ACİL DURUM! Yardım gerekiyor!'}) async {
    if (!initialized) return false;
    final familyCode = await ensureFamilyCode();
    if (familyCode.isEmpty) return false;
    try {
      await client.from('sos_alerts').insert({
        'family_code': familyCode,
        'sender_id': currentUserId,
        'sender_name': senderName,
        'note': note,
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Walkie-talkie: record, send (base64 in walkie_messages) and play.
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

  static Future<void> stopAndSend(String senderName, String targetId) async {
    try {
      final path = await _recorder.stop();
      if (path == null) return;
      final file = File(path);
      if (!(await file.exists())) return;
      final bytes = await file.readAsBytes();
      final b64 = base64Encode(bytes);
      if (!CloudService.initialized) return;
      final familyCode = await CloudService.ensureFamilyCode();
      if (familyCode.isEmpty) return;
      await CloudService.client.from('walkie_messages').insert({
        'family_code': familyCode,
        'sender_id': CloudService.currentUserId,
        'sender_name': senderName,
        'target_id': targetId,
        'audio_base64': b64,
      });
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

/// Live camera player (unchanged behavior)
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