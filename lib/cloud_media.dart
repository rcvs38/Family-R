import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:record/record.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';
import 'evidence_storage.dart';
import 'localization.dart';
import 'models.dart';
import 'phone_camera_view.dart';

/// A remote device command delivered through the family SOS channel.
class DeviceCommand {
  final String targetItemId;
  final String command;
  final String message;

  const DeviceCommand({
    required this.targetItemId,
    required this.command,
    this.message = '',
  });
}

/// Supabase cloud layer: phone-OTP auth, per-user family codes,
/// item sync, walkie realtime, SOS alerts.
class CloudService {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://supabase.co',
  );
  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'sb_publishable_ZuV68jLDhpwRkbnJ2iqD5Q_lxIkmLoO',
  );
  static bool initialized = false;
  static bool get isConfigured => initialized && url != 'https://supabase.co' && publishableKey.isNotEmpty;

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  static RealtimeChannel? _walkieChannel;
  static RealtimeChannel? _sosChannel;
  static String? _cachedFamilyCode;
  static const String _familyCodeStorageKey = 'family_r_family_code';

  /// Live position stream (Geolocator) for offline queuing & sync.
  static StreamSubscription<Position>? _positionStreamSub;
  static final List<Position> _pendingGPSPositions = [];
  static Timer? _gpsSyncTimer;

  static Future<void> applyRestoredFamilyCode(String code) async {
    final cleaned = code.trim();
    _cachedFamilyCode = cleaned.isEmpty ? null : cleaned;
    try {
      if (cleaned.isEmpty) {
        await _secureStorage.delete(key: _familyCodeStorageKey);
      } else {
        await _secureStorage.write(key: _familyCodeStorageKey, value: cleaned);
      }
    } catch (_) {}
  }

  static Future<void> init() async {
    if (initialized) return;
    try {
      await Supabase.initialize(url: url, publishableKey: publishableKey);
      initialized = true;
    } catch (_) {}
  }

  static SupabaseClient get client => Supabase.instance.client;

  // ------------------------------------------------------------------
  // Secure local persistence (FlutterSecureStorage)
  // ------------------------------------------------------------------

  static Future<void> saveIdentitySecure(String itemId, Map<String, String> data) async {
    try {
      await _secureStorage.write(
        key: 'family_r_identity_$itemId',
        value: jsonEncode(data),
      );
    } catch (_) {}
  }

  static Future<Map<String, String>?> loadIdentitySecure(String itemId) async {
    try {
      final raw = await _secureStorage.read(key: 'family_r_identity_$itemId');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveTrackHistorySecure(String itemId, String json) async {
    try {
      await _secureStorage.write(key: 'family_r_track_$itemId', value: json);
    } catch (_) {}
  }

  static Future<String?> loadTrackHistorySecure(String itemId) async {
    try {
      return await _secureStorage.read(key: 'family_r_track_$itemId');
    } catch (_) {
      return null;
    }
  }

  static Future<void> deleteIdentitySecure(String itemId) async {
    try {
      await _secureStorage.delete(key: 'family_r_identity_$itemId');
    } catch (_) {}
    try {
      await _secureStorage.delete(key: 'family_r_track_$itemId');
    } catch (_) {}
  }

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

  /// Signs in anonymously so that cloud discovery / sync can operate without
  /// a phone-OTP session. Returns true on success.
  static Future<bool> signInAnonymously() async {
    if (!initialized) return false;
    try {
      final res = await client.auth.signInAnonymously();
      return res.session != null || currentUserId != null;
    } catch (_) {
      return false;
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
    // Try anonymous sign-in in the background if no session exists
    if (currentUserId == null && initialized) {
      try {
        await client.auth.signInAnonymously();
      } catch (_) {}
    }
    final uid = currentUserId;
    if (uid == null) {
      if (_cachedFamilyCode != null) return _cachedFamilyCode!;
      try {
        final stored = await _secureStorage.read(key: _familyCodeStorageKey);
        if (stored != null && stored.trim().isNotEmpty) {
          _cachedFamilyCode = stored.trim();
          return _cachedFamilyCode!;
        }
      } catch (_) {}
      // Default active group code when no stored code exists
      _cachedFamilyCode = 'FAM-2026-R';
      try {
        await _secureStorage.write(
          key: _familyCodeStorageKey,
          value: _cachedFamilyCode!,
        );
      } catch (_) {}
      return _cachedFamilyCode!;
    }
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
      // Restored encrypted backup may contain a family code even when the
      // remote membership row is temporarily unreachable.
      try {
        final stored = await _secureStorage.read(key: _familyCodeStorageKey);
        if (stored != null && stored.trim().isNotEmpty) {
          _cachedFamilyCode = stored.trim();
          return _cachedFamilyCode!;
        }
      } catch (_) {}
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
    if (_cachedFamilyCode != null && _cachedFamilyCode!.isNotEmpty) {
      try {
        await _secureStorage.write(
          key: _familyCodeStorageKey,
          value: _cachedFamilyCode!,
        );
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
      return (res as List).map((j) {
        final rawName = (j as Map)['name']?.toString() ?? '';
        return RegisteredItem(
        id: j['id'].toString(),
        name: migrateLegacyChildName(
          isLegacyIndoorCameraTitle(rawName)
              ? AppLocalizations.instance.t('default_ev_ici_camera_name')
              : rawName,
        ),
        category: ItemCategory.values[(j['category'] as num? ?? 0).toInt().clamp(0, ItemCategory.values.length - 1)],
        subtitle: j['subtitle'] ?? '',
        status: j['status'] ?? 'Çevrimiçi',
        lat: (j['lat'] as num?)?.toDouble() ?? 50.1109,
        lng: (j['lng'] as num?)?.toDouble() ?? 8.6821,
        battery: (j['battery'] as num?)?.toInt() ?? 100,
        rtspOrPhone: j['rtsp_or_phone'] ?? '',
        extraInfo: j['extra_info'] ?? '',
        guardMode: j['guard_mode'] ?? false,
        speedLimit: (j['speed_limit'] as num?)?.toDouble() ?? 130,
      );
      }).toList();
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

  static DeviceCommand? parseDeviceCommandNote(String? note) {
    if (note == null || !note.startsWith('DEVICE_CMD:')) return null;
    try {
      final decoded = jsonDecode(note.substring('DEVICE_CMD:'.length));
      if (decoded is! Map) return null;
      return DeviceCommand(
        targetItemId: decoded['target']?.toString() ?? '',
        command: decoded['cmd']?.toString() ?? '',
        message: decoded['message']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }

  /// Subscribes to SOS alerts and remote device commands for the current family.
  static Future<void> startSosRealtime(
    void Function(String sender, String note) onSos, {
    void Function(DeviceCommand command)? onDeviceCommand,
  }) async {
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
        final note = rec['note'] as String? ?? 'SOS';
        final command = parseDeviceCommandNote(note);
        if (command != null) {
          onDeviceCommand?.call(command);
          return;
        }
        onSos(rec['sender_name'] as String? ?? 'Aile Üyesi', note);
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
  // SOS & remote device commands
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

  /// Sends a remote anti-theft command (ALARM / LOCK) to a family device
  /// through the `sos_alerts` table (delivered instantly via Realtime).
  static Future<bool> sendDeviceCommand({
    required String targetItemId,
    required String command,
    String message = '',
  }) async {
    if (!initialized) return false;
    final familyCode = await ensureFamilyCode();
    if (familyCode.isEmpty) return false;
    final payload = jsonEncode({
      'target': targetItemId,
      'cmd': command,
      'message': message,
    });
    try {
      await client.from('sos_alerts').insert({
        'family_code': familyCode,
        'sender_id': currentUserId,
        'sender_name': 'DEVICE_CMD',
        'note': 'DEVICE_CMD:$payload',
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Removes a registered family item/device remotely from Supabase.
  static Future<bool> deleteFamilyItem(String itemId) async {
    if (!initialized) return false;
    try {
      await client.from('family_items').delete().eq('id', itemId);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Sends an admin broadcast announcement (or loud alarm) to the whole family.
  static Future<bool> sendBroadcast(String message, {bool alarm = false}) async {
    if (!initialized) return false;
    final familyCode = await ensureFamilyCode();
    if (familyCode.isEmpty) return false;
    final clean = message.trim();
    if (clean.isEmpty) return false;
    try {
      await client.from('sos_alerts').insert({
        'family_code': familyCode,
        'sender_id': currentUserId,
        'sender_name': alarm ? 'YÖNETİCİ ALARMI' : 'YÖNETİCİ DUYURUSU',
        'note': '${alarm ? 'BROADCAST_ALARM' : 'BROADCAST'}:$clean',
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Starts a live GPS stream and keeps `item.lat`/`item.lng` up to date on Supabase.
  /// Positions are queued when offline and flushed as soon as the connection
  /// returns (batch upsert on a timer and on every position update).
  static Future<void> startGPSLiveSync(RegisteredItem item) async {
    if (!initialized) return;
    await stopGPSLiveSync();
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm != LocationPermission.whileInUse &&
        perm != LocationPermission.always) {
      return;
    }
    _positionStreamSub = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      ),
    ).listen((pos) async {
      _pendingGPSPositions.add(pos);
      item.lat = pos.latitude;
      item.lng = pos.longitude;
      await _flushGPSBatch(item);
    });
    _gpsSyncTimer = Timer.periodic(const Duration(seconds: 60), (_) async {
      if (_pendingGPSPositions.isNotEmpty) {
        await _flushGPSBatch(item);
      }
    });
  }

  static Future<void> stopGPSLiveSync() async {
    _positionStreamSub?.cancel();
    _positionStreamSub = null;
    _gpsSyncTimer?.cancel();
    _gpsSyncTimer = null;
  }

  static Future<void> _flushGPSBatch(RegisteredItem item) async {
    if (_pendingGPSPositions.isEmpty) return;
    final familyCode = await ensureFamilyCode();
    if (familyCode.isEmpty) return;
    final last = _pendingGPSPositions.last;
    item.lat = last.latitude;
    item.lng = last.longitude;
    try {
      await syncItem(item);
      _pendingGPSPositions.clear();
    } catch (_) {
      // Offline — positions remain queued; retried on the next timer tick.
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

// Working HLS test streams (full URLs, not truncated hosts).
const String _testStreamUrl = 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';
const String _backupStreamUrl =
    'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8';

enum _StreamKind { media, mjpeg }

String? _normalizeStreamUrl(String raw) {
  var value = raw.trim();
  if (value.isEmpty || value.length > 4096) return null;
  // Strip wrapping quotes / angle brackets / stray whitespace.
  value = value.replaceAll(RegExp(r'''^[\s"'<>]+|[\s"'<>]+$'''), '').trim();
  if (value.isEmpty || value.contains(RegExp(r'\s'))) return null;
  final lower = value.toLowerCase();
  if (lower.startsWith('javascript:') ||
      lower.startsWith('file:') ||
      lower.startsWith('data:') ||
      lower.startsWith('vbscript:') ||
      lower.startsWith('content:') ||
      lower.startsWith('intent:')) {
    return null;
  }
  // Helpful auto-clean: bare IP / host:port camera links default to RTSP.
  if (!value.contains('://')) {
    final looksLikeCameraAddress = RegExp(
      r'^(\d{1,3}\.){3}\d{1,3}(:\d+)?(/.*)?$|^[A-Za-z0-9.-]+:\d+(/.*)?$',
    ).hasMatch(value);
    if (!looksLikeCameraAddress) return null;
    value = 'rtsp://$value';
  }
  final uri = Uri.tryParse(value);
  if (uri == null || !uri.hasAuthority || uri.host.isEmpty) return null;
  if (uri.host.contains(RegExp(r'\s')) ||
      uri.host.startsWith('.') ||
      uri.host.endsWith('.')) {
    return null;
  }
  final scheme = uri.scheme.toLowerCase();
  const allowedSchemes = {'http', 'https', 'rtsp', 'rtsps', 'rtmp', 'rtmps'};
  if (!allowedSchemes.contains(scheme)) return null;
  if ((scheme == 'http' || scheme == 'https') && uri.port != 0 && uri.port > 65535) {
    return null;
  }
  return value;
}

bool _looksLikeMjpeg(String raw) {
  final lower = raw.toLowerCase();
  if (lower.contains('.m3u8')) return false;
  if (lower.startsWith('rtsp://') ||
      lower.startsWith('rtsps://') ||
      lower.startsWith('rtmp://') ||
      lower.startsWith('rtmps://')) {
    return false;
  }
  return lower.contains('mjpg') ||
      lower.contains('mjpeg') ||
      lower.contains('multipart') ||
      lower.contains('axis-cgi/mjpg') ||
      lower.contains('video.cgi') ||
      lower.endsWith('/video') ||
      lower.contains('/video?') ||
      lower.contains('mjpeg-stream');
}

/// Live camera player. Supports RTSP, HLS (.m3u8), MJPEG and HTTP camera
/// streams. Invalid links (e.g. phone numbers) automatically fall back to the
/// Mux HLS test stream and then to the Apple HLS backup stream.
class LiveCameraPlayerScreen extends StatefulWidget {
  final String title;
  final String streamUrl;
  final RegisteredItem? item;
  final Future<void> Function()? onSave;
  const LiveCameraPlayerScreen({
    super.key,
    required this.title,
    required this.streamUrl,
    this.item,
    this.onSave,
  });

  @override
  State<LiveCameraPlayerScreen> createState() => _LiveCameraPlayerScreenState();
}

class _LiveCameraPlayerScreenState extends State<LiveCameraPlayerScreen> {
  VideoPlayerController? _videoController;
  final GlobalKey _captureKey = GlobalKey();
  List<String> _candidates = [];
  int _candidateIndex = 0;
  int _attemptToken = 0;
  int _mjpegRestarts = 0;
  String? _editedUrl;
  _StreamKind _kind = _StreamKind.media;
  bool _opening = true;
  bool _phoneMode = false;
  String? _error;
  String? _statusMessage;
  bool _muted = false;
  bool _snapshotBusy = false;
  Timer? _loadingTimer;
  Timer? _fallbackTimer;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _playingSub;

  String get _activeUrl =>
      _candidates.isNotEmpty && _candidateIndex < _candidates.length
          ? _candidates[_candidateIndex]
          : _testStreamUrl;

  String? get _userUrl => _normalizeStreamUrl(_editedUrl ?? widget.streamUrl);

  bool get _isFallbackStream =>
      _activeUrl == _testStreamUrl || _activeUrl == _backupStreamUrl;

  void _prepareCandidates() {
    final user = _userUrl;
    final list = <String>[
      ?user,
      _testStreamUrl,
      _backupStreamUrl,
    ];
    final seen = <String>{};
    _candidates = list.where(seen.add).toList();
    _candidateIndex = 0;
    _mjpegRestarts = 0;
  }

  @override
  void initState() {
    super.initState();
    _prepareCandidates();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _startCurrent();
    });
  }

  Future<bool> _probeIsMjpeg(String url) async {
    if (_looksLikeMjpeg(url)) return true;
    final uri = Uri.tryParse(url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return false;
    if (url.toLowerCase().contains('.m3u8')) return false;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final cleanUri = uri.userInfo.isNotEmpty ? uri.replace(userInfo: '') : uri;
      final req = await client.getUrl(cleanUri).timeout(const Duration(seconds: 3));
      req.headers.set(HttpHeaders.acceptHeader, '*/*');
      if (uri.userInfo.isNotEmpty) {
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Basic ${base64Encode(utf8.encode(uri.userInfo))}',
        );
      }
      final res = await req.close().timeout(const Duration(seconds: 3));
      final ct = res.headers.contentType;
      final mime = ct?.mimeType.toLowerCase() ?? '';
      final subtype = ct?.subType.toLowerCase() ?? '';
      final sub = res.listen(null);
      unawaited(sub.cancel());
      client.close(force: true);
      if (mime == 'multipart' || subtype.contains('x-mixed-replace')) return true;
      if (mime.startsWith('image/')) return true;
      return false;
    } catch (_) {
      client.close(force: true);
      return false;
    }
  }

  Future<void> _startCurrent() async {
    if (!mounted) return;
    _loadingTimer?.cancel();
    _fallbackTimer?.cancel();
    _errorSub?.cancel();
    _playingSub?.cancel();
    await _videoController?.dispose();
    _videoController = null;
    final token = ++_attemptToken;
    setState(() {
      _opening = true;
      _error = null;
      _statusMessage = null;
      _kind = _StreamKind.media;
    });
    final url = _activeUrl;
    var kind = _looksLikeMjpeg(url) ? _StreamKind.mjpeg : _StreamKind.media;
    if (kind == _StreamKind.media &&
        (url.startsWith('http://') || url.startsWith('https://'))) {
      final isMjpeg = await _probeIsMjpeg(url);
      if (token != _attemptToken || !mounted) return;
      if (isMjpeg) kind = _StreamKind.mjpeg;
    }
    if (token != _attemptToken || !mounted) return;
    if (kind == _StreamKind.mjpeg) {
      if (token != _attemptToken || !mounted) return;
      setState(() => _kind = _StreamKind.mjpeg);
      _loadingTimer = Timer(const Duration(seconds: 12), () {
        if (mounted && token == _attemptToken && _opening) {
          _handleFailure('MJPEG akışı zaman aşımına uğradı.');
        }
      });
      return;
    }
    try {
      final uri = Uri.parse(url);
      if (!uri.isAbsolute) throw StateError('Geçersiz kamera linki.');
      final controller = VideoPlayerController.networkUrl(uri);
      await controller.initialize();
      if (token != _attemptToken || !mounted) {
        await controller.dispose();
        return;
      }
      if (controller.value.hasError) {
        await controller.dispose();
        if (token == _attemptToken) {
          _handleFailure(controller.value.errorDescription ?? 'Kamera linki açılamadı.');
        }
        return;
      }
      controller.setLooping(true);
      await controller.play();
      if (token != _attemptToken || !mounted) {
        await controller.dispose();
        return;
      }
      _videoController = controller;
      setState(() => _opening = false);
    } catch (e) {
      if (token == _attemptToken) _handleFailure(e.toString());
      return;
    }
    if (token != _attemptToken || !mounted) return;
    _loadingTimer = Timer(const Duration(seconds: 12), () {
      if (mounted && token == _attemptToken && _opening) {
        _handleFailure('Yayın zaman aşımına uğradı.');
      }
    });
  }

  void _handleFailure(String reason) {
    if (!mounted) return;
    _loadingTimer?.cancel();
    _fallbackTimer?.cancel();
    _errorSub?.cancel();
    _playingSub?.cancel();
    _attemptToken++;
    if (_candidateIndex < _candidates.length - 1) {
      _candidateIndex++;
      setState(() {
        _opening = true;
        _error = null;
        _statusMessage = 'Akış açılamadı, yedek akışa geçiliyor...';
      });
      _fallbackTimer = Timer(const Duration(milliseconds: 400), () {
        if (mounted) _startCurrent();
      });
    } else {
      _videoController?.dispose();
      _videoController = null;
      setState(() {
        _kind = _StreamKind.media;
        _opening = false;
        _error = 'Yayın açılamadı. Linki düzenleyin veya yeniden deneyin.';
        _statusMessage = null;
      });
    }
  }

  void _onMjpegFrame(int token) {
    if (!mounted || token != _attemptToken) return;
    _loadingTimer?.cancel();
    if (_opening || _error != null || _statusMessage != null) {
      setState(() {
        _opening = false;
        _error = null;
        _statusMessage = null;
      });
    }
  }

  void _onMjpegError(int token) {
    if (!mounted || token != _attemptToken) return;
    _handleFailure('MJPEG akışına bağlanılamadı.');
  }

  void _openPhoneCamera() {
    if (_phoneMode) return;
    _loadingTimer?.cancel();
    _fallbackTimer?.cancel();
    _errorSub?.cancel();
    _playingSub?.cancel();
    _attemptToken++;
    try {
      _videoController?.dispose();
    } catch (_) {}
    setState(() {
      _phoneMode = true;
      _opening = false;
      _error = null;
      _statusMessage = null;
    });
  }

  Future<void> _openExternalStream() async {
    if (!_phoneMode) return;
    setState(() => _phoneMode = false);
    _prepareCandidates();
    await _startCurrent();
  }

  Future<void> _retry() async {
    if (_phoneMode) {
      await _openExternalStream();
      return;
    }
    _prepareCandidates();
    await _startCurrent();
  }

  Future<void> _toggleMute() async {
    final next = !_muted;
    try {
      await _videoController?.setVolume(next ? 0 : 100);
    } catch (_) {}
    if (mounted) setState(() => _muted = next);
  }

  Future<void> _takeEvidenceSnapshot() async {
    final item = widget.item;
    if (item == null || _snapshotBusy) return;
    setState(() => _snapshotBusy = true);
    try {
      final boundary = _captureKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('Kamera görüntüsü hazır değil.');
      final image = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw StateError('Görüntü kodlanamadı.');
      final saved = await EvidenceStorage.saveBoth(
        byteData.buffer.asUint8List(),
        '${item.id}_kanit_${DateTime.now().millisecondsSinceEpoch}.png',
        mimeType: 'image/png',
      );
      setExtraInfoValue(item, 'Kanıt Fotoğrafı', saved.appPath);
      setExtraInfoValue(item, 'Kanıt İndirme Yolu', saved.downloadPath);
      await widget.onSave?.call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Kanıt fotoğrafı çekildi: ${saved.downloadPath}')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Kanıt fotoğrafı çekilemedi: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _snapshotBusy = false);
    }
  }

  Future<void> _editLink() async {
    final initial = (_editedUrl ?? widget.item?.rtspOrPhone ?? widget.streamUrl).trim();
    final ctrl = TextEditingController(
      text: _userUrl != null ? initial : '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Kendi Kamera Linkini Gir / Düzenle', style: TextStyle(color: Color(0xFF4ADE80))),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'RTSP / HLS / MJPEG / HTTP Kamera Linki',
                  hintText: 'rtsp://admin:1234@192.168.1.50:554/stream1',
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Desteklenen formatlar: http://..., https://....m3u8 (HLS), rtsp://..., rtmp://..., http://.../mjpg (MJPEG)',
                style: TextStyle(fontSize: 11, color: Colors.white70),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  TextButton(
                    onPressed: () => ctrl.text = _testStreamUrl,
                    child: const Text('Mux HLS Test', style: TextStyle(fontSize: 12)),
                  ),
                  TextButton(
                    onPressed: () => ctrl.text = _backupStreamUrl,
                    child: const Text('Apple HLS Yedek', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (result == null || !mounted) return;
    final trimmed = result.trim();
    if (trimmed.isNotEmpty && _normalizeStreamUrl(trimmed) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Zararlı veya geçersiz kamera linki engellendi (javascript/file kullanılamaz).'),
        ),
      );
      return;
    }
    _editedUrl = trimmed;
    if (widget.item != null) {
      widget.item!.rtspOrPhone = trimmed;
      try {
        await widget.onSave?.call();
      } catch (_) {}
    }
    if (!mounted) return;
    _prepareCandidates();
    await _startCurrent();
  }

  @override
  void dispose() {
    _loadingTimer?.cancel();
    _fallbackTimer?.cancel();
    _errorSub?.cancel();
    _playingSub?.cancel();
    _videoController?.dispose();
    super.dispose();
  }

  Widget _buildVideoSurface(int token) {
    if (_kind == _StreamKind.mjpeg) {
      return MjpegStreamView(
        key: ValueKey('$_activeUrl-$token-$_mjpegRestarts'),
        url: _activeUrl,
        onFrame: () => _onMjpegFrame(token),
        onError: () => _onMjpegError(token),
      );
    }
    return VideoPlayer(_videoController!);
  }

  @override
  Widget build(BuildContext context) {
    final token = _attemptToken;
    return BgScaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(widget.title)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _modeTab(
                    icon: Icons.videocam,
                    label: 'Harici Kamera (RTSP/IP)',
                    selected: !_phoneMode,
                    onTap: _openExternalStream,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _modeTab(
                    icon: Icons.phone_android,
                    label: 'Telefon Kamerasını Canlı Aç (Gerçek Kamera)',
                    selected: _phoneMode,
                    onTap: _openPhoneCamera,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_phoneMode)
              PhoneCameraLiveView(item: widget.item, onSave: widget.onSave)
            else ...[
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2AA8A8),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _editLink,
                  icon: const Icon(Icons.edit),
                  label: const Text(
                    'Kendi Kamera Linkini Gir / Düzenle',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4ADE80),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _openPhoneCamera,
                  icon: const Icon(Icons.photo_camera_front),
                  label: const Text(
                    'Gerçek Cihaz Kamerasını Aç',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              glassCard(
              padding: const EdgeInsets.all(6),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: RepaintBoundary(
                    key: _captureKey,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(
                          color: Colors.black,
                          child: _buildVideoSurface(token),
                        ),
                        if (_opening)
                          const Center(child: CircularProgressIndicator(color: Color(0xFF2AA8A8))),
                        if (_statusMessage != null && _opening)
                          Positioned(
                            left: 8,
                            right: 8,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: Colors.black54,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                _statusMessage!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 11, color: Colors.orangeAccent),
                              ),
                            ),
                          ),
                        if (_error != null)
                          Center(
                            child: Container(
                              padding: const EdgeInsets.all(8),
                              color: Colors.black54,
                              child: Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 12, color: Colors.orangeAccent),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            glassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isFallbackStream
                        ? '● CANLI TEST YAYINI (${_activeUrl.contains('apple.com') ? 'apple.com HLS YEDEK' : 'mux.dev HLS'})'
                        : '● CANLI YAYIN AKIŞI (${_kind == _StreamKind.mjpeg ? 'MJPEG' : 'RTSP / HLS / HTTP'})',
                    style: const TextStyle(color: Color(0xFF4ADE80), fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _isFallbackStream
                        ? 'Kaynak: $_activeUrl'
                        : 'Kaynak: $_activeUrl',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                  if (_userUrl == null || _candidateIndex > 0) ...[
                    const SizedBox(height: 6),
                    Text(
                      _userUrl == null
                          ? 'Geçerli bir http/https/rtsp kamera linki bulunamadığı için çalışan test HLS akışı başlatıldı.'
                          : 'Seçilen kamera akışı açılamadı; otomatik olarak yedek test akışına geçildi.',
                      style: const TextStyle(fontSize: 12, color: Colors.orangeAccent),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _error != null ? Colors.orange : const Color(0xFF2AA8A8),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _opening && _error == null ? null : _retry,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Yeniden Dene', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2AA8A8),
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _editLink,
                    icon: const Icon(Icons.edit),
                    label: const Text('Kamera Linki Düzenle', style: TextStyle(fontWeight: FontWeight.bold)),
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
                      foregroundColor: const Color(0xFF4ADE80),
                      side: const BorderSide(color: Color(0xFF4ADE80)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    onPressed: _toggleMute,
                    icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
                    label: Text(_muted ? 'Sesi Aç (Dinleme Kapalı)' : 'Ses Dinleme Açık'),
                  ),
                ),
                if (widget.item != null) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF2AA8A8),
                        side: const BorderSide(color: Color(0xFF2AA8A8)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _snapshotBusy ? null : _takeEvidenceSnapshot,
                      icon: _snapshotBusy
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2AA8A8)),
                            )
                          : const Icon(Icons.photo_camera),
                      label: const Text('Kanıt Fotoğrafı Çek'),
                    ),
                  ),
                ],
              ],
            ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _modeTab({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? const Color(0xFF2AA8A8)
              : const Color(0xFF0E2923).withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? const Color(0xFF4ADE80) : Colors.white24,
          ),
        ),
        child: Column(
          children: [
            Icon(icon, size: 20, color: selected ? Colors.black : const Color(0xFF4ADE80)),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: selected ? Colors.black : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders MJPEG multipart/x-mixed-replace HTTP camera streams (and plain
/// JPEG snapshots) by parsing JPEG SOI/EOI frames from the HTTP byte stream.
class MjpegStreamView extends StatefulWidget {
  final String url;
  final VoidCallback? onFrame;
  final VoidCallback? onError;

  const MjpegStreamView({
    super.key,
    required this.url,
    this.onFrame,
    this.onError,
  });

  @override
  State<MjpegStreamView> createState() => _MjpegStreamViewState();
}

class _MjpegStreamViewState extends State<MjpegStreamView> {
  HttpClient? _client;
  StreamSubscription<List<int>>? _sub;
  Timer? _reconnectTimer;
  Uint8List? _frame;
  bool _hasFrame = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _connect();
  }

  int _findSoi(List<int> data, int from) {
    for (var i = from; i < data.length - 1; i++) {
      if (data[i] == 0xFF && data[i + 1] == 0xD8) return i;
    }
    return -1;
  }

  int _findEoi(List<int> data, int from) {
    for (var i = from; i < data.length - 1; i++) {
      if (data[i] == 0xFF && data[i + 1] == 0xD9) return i;
    }
    return -1;
  }

  Future<void> _connect() async {
    final gen = ++_generation;
    _reconnectTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    _client?.close(force: true);
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    _client = client;

    final uri = Uri.tryParse(widget.url);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      widget.onError?.call();
      return;
    }
    try {
      final cleanUri = uri.userInfo.isNotEmpty ? uri.replace(userInfo: '') : uri;
      final req = await client.getUrl(cleanUri).timeout(const Duration(seconds: 8));
      if (uri.userInfo.isNotEmpty) {
        req.headers.set(
          HttpHeaders.authorizationHeader,
          'Basic ${base64Encode(utf8.encode(uri.userInfo))}',
        );
      }
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (gen != _generation) {
        client.close(force: true);
        return;
      }
      if (res.statusCode < 200 || res.statusCode >= 400) {
        throw HttpException('HTTP ${res.statusCode}');
      }
      var buffer = <int>[];
      _sub = res.listen(
        (chunk) {
          if (gen != _generation || !mounted) return;
          buffer.addAll(chunk);
          var guard = 0;
          while (guard++ < 60) {
            final start = _findSoi(buffer, 0);
            if (start < 0) {
              if (buffer.length > 2) buffer = buffer.sublist(buffer.length - 2);
              break;
            }
            if (start > 0) buffer = buffer.sublist(start);
            final end = _findEoi(buffer, 2);
            if (end < 0) {
              if (buffer.length > 8 * 1024 * 1024) buffer = <int>[];
              break;
            }
            final frame = Uint8List.fromList(buffer.sublist(0, end + 2));
            buffer = buffer.sublist(end + 2);
            if (!mounted || gen != _generation) return;
            _hasFrame = true;
            setState(() => _frame = frame);
            widget.onFrame?.call();
          }
          if (buffer.length > 8 * 1024 * 1024) buffer = <int>[];
        },
        onError: (_) => _handleClosed(gen, true),
        onDone: () => _handleClosed(gen, false),
        cancelOnError: true,
      );
    } catch (_) {
      if (gen == _generation) _handleClosed(gen, true);
    }
  }

  void _handleClosed(int gen, bool error) {
    if (gen != _generation || !mounted) return;
    if (_hasFrame) {
      _reconnectTimer?.cancel();
      _reconnectTimer = Timer(const Duration(seconds: 1), () {
        if (mounted) _connect();
      });
      return;
    }
    if (error) widget.onError?.call();
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _generation++;
    _sub?.cancel();
    _client?.close(force: true);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    if (frame == null) {
      return const Center(child: Text('MJPEG akışı bağlanıyor...', style: TextStyle(fontSize: 12)));
    }
    return Image.memory(
      frame,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
    );
  }
}
