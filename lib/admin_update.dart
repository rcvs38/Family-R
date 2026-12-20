import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'cloud_media.dart';
import 'localization.dart';
import 'models.dart';
import 'security_shield.dart';

/// Current application version. Must match `pubspec.yaml` version name.
const String kAppVersion = '8.0.0';

class AppConfig {
  final bool forceUpdate;
  final String minRequiredVersion;
  final String updateNote;
  final String apkUrl;
  final String updatedAt;

  const AppConfig({
    required this.forceUpdate,
    required this.minRequiredVersion,
    required this.updateNote,
    required this.apkUrl,
    this.updatedAt = '',
  });

  factory AppConfig.fromMap(Map<String, dynamic> row) {
    final rawForce = row['force_update'];
    final force = rawForce == true || rawForce?.toString().toLowerCase() == 'true';
    return AppConfig(
      forceUpdate: force,
      minRequiredVersion: (row['min_required_version'] ?? '8.0.0').toString().trim(),
      updateNote: (row['update_note'] ?? '').toString(),
      apkUrl: (row['apk_url'] ?? '').toString().trim(),
      updatedAt: (row['updated_at'] ?? '').toString(),
    );
  }
}

class AdminUpdateService {
  static const String _table = 'app_config';
  static const String _rowId = 'global';
  static final ValueNotifier<AppConfig?> configNotifier = ValueNotifier<AppConfig?>(null);
  static RealtimeChannel? _channel;

  static Future<void> init() async {
    try {
      await loadConfig().timeout(const Duration(seconds: 4));
    } catch (_) {}
    unawaited(subscribeRealtime());
  }

  static Future<void> loadConfig() async {
    if (!CloudService.initialized) return;
    try {
      final rows = await CloudService.client
          .from(_table)
          .select()
          .eq('id', _rowId)
          .limit(1);
      if (rows.isNotEmpty) {
        final raw = rows.first;
        configNotifier.value = AppConfig.fromMap(Map<String, dynamic>.from(raw));
      }
    } catch (_) {}
  }

  static Future<void> subscribeRealtime() async {
    if (!CloudService.initialized) return;
    try {
      if (_channel != null) {
        try {
          await CloudService.client.removeChannel(_channel!);
        } catch (_) {}
        _channel = null;
      }
      final channel = CloudService.client.channel('family-r-app-config');
      channel.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: _table,
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'id',
          value: _rowId,
        ),
        callback: (payload) {
          final record = payload.newRecord.isNotEmpty ? payload.newRecord : payload.oldRecord;
          if (record.isEmpty) return;
          if (record['id'] != null && record['id'].toString() != _rowId) return;
          if (record['force_update'] == null && record['min_required_version'] == null) return;
          configNotifier.value = AppConfig.fromMap(Map<String, dynamic>.from(record));
        },
      );
      _channel = channel;
      channel.subscribe();
    } catch (_) {}
  }

  static Future<void> stop() async {
    try {
      if (_channel != null) await CloudService.client.removeChannel(_channel!);
    } catch (_) {}
    _channel = null;
  }

  static List<int> _versionParts(String raw) {
    final cleaned = raw.trim().replaceAll(RegExp(r'^[vV]'), '');
    final segments = cleaned.split(RegExp(r'[.+\-]'));
    final parts = <int>[];
    for (var i = 0; i < 3; i++) {
      if (i < segments.length) {
        final digits = segments[i].replaceAll(RegExp(r'[^0-9]'), '');
        parts.add(int.tryParse(digits) ?? 0);
      } else {
        parts.add(0);
      }
    }
    return parts;
  }

  /// True when [required] is strictly greater than [current].
  static bool isVersionGreater(String required, String current) {
    final r = _versionParts(required);
    final c = _versionParts(current);
    for (var i = 0; i < 3; i++) {
      if (r[i] > c[i]) return true;
      if (r[i] < c[i]) return false;
    }
    return false;
  }

  static bool isForceUpdateRequired(AppConfig? config) {
    if (config == null) return false;
    if (!config.forceUpdate) return false;
    return isVersionGreater(config.minRequiredVersion, kAppVersion);
  }

  static Future<bool> publish({
    required bool forceUpdate,
    required String minVersion,
    required String updateNote,
    required String apkUrl,
  }) async {
    if (!CloudService.initialized) return false;
    final version = minVersion.trim();
    final url = apkUrl.trim();
    if (version.isEmpty || url.isEmpty) return false;
    if (!SecurityShieldService.isSafeWebUrl(url)) {
      SecurityShieldService.reportBlockedLink(url);
      return false;
    }
    final payload = <String, dynamic>{
      'id': _rowId,
      'force_update': forceUpdate,
      'min_required_version': version,
      'update_note': updateNote.trim(),
      'apk_url': url,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    try {
      await CloudService.client.from(_table).upsert(payload, onConflict: 'id');
      configNotifier.value = AppConfig.fromMap(payload);
      return true;
    } catch (_) {
      return false;
    }
  }
}

class AdminPinService {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _pinKey = 'family_r_admin_pin';
  static const String defaultPin = '1001';
  static const String _legacyDefaultPin = '1453';

  static Future<String> getPin() async {
    try {
      final stored = await _storage.read(key: _pinKey);
      if (stored != null && stored.trim().isNotEmpty) {
        final pin = stored.trim();
        // Migrate the previous default PIN to the new default (1001).
        if (pin == _legacyDefaultPin) {
          try {
            await _storage.write(key: _pinKey, value: defaultPin);
          } catch (_) {}
          return defaultPin;
        }
        return pin;
      }
    } catch (_) {}
    try {
      await _storage.write(key: _pinKey, value: defaultPin);
    } catch (_) {}
    return defaultPin;
  }

  static Future<void> setPin(String pin) async {
    final cleaned = pin.trim();
    await _storage.write(key: _pinKey, value: cleaned);
  }

  static Future<bool> verify(String input) async {
    final pin = await getPin();
    final candidate = input.trim();
    if (candidate.isEmpty) return false;
    return candidate == pin;
  }
}

/// Full-screen, non-dismissible mandatory update screen.
class ForceUpdateScreen extends StatefulWidget {
  final AppConfig config;
  const ForceUpdateScreen({super.key, required this.config});

  @override
  State<ForceUpdateScreen> createState() => _ForceUpdateScreenState();
}

class _ForceUpdateScreenState extends State<ForceUpdateScreen> {
  bool _opening = false;
  String? _error;

  Future<void> _downloadAndUpdate() async {
    if (_opening) return;
    final url = widget.config.apkUrl.trim();
    if (url.isEmpty || !SecurityShieldService.isSafeWebUrl(url)) {
      if (url.isNotEmpty) SecurityShieldService.reportBlockedLink(url);
      setState(() => _error = 'Güncelleme bağlantısı güvenli değil veya tanımlı değil.');
      return;
    }
    setState(() {
      _opening = true;
      _error = null;
    });
    var ok = false;
    try {
      ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      if (!ok) _error = 'Tarayıcı açılamadı. Güncelleme bağlantısını tekrar deneyin.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = widget.config;
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF071A16),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF071A16), Color(0xFF123B32), Color(0xFF071A16)],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: glassCard(
                  padding: const EdgeInsets.all(20),
                  borderColor: Colors.redAccent,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(Icons.system_update, size: 72, color: Colors.redAccent),
                      const SizedBox(height: 14),
                      const Text(
                        'Zorunlu Güncelleme Mevcut',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          'Mevcut Sürüm: $kAppVersion\nHedef Sürüm: ${config.minRequiredVersion}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF4ADE80)),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text('Yönetici Güncelleme Notu', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white70)),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.black26,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Text(
                          config.updateNote.trim().isEmpty
                              ? 'Bu sürüm güvenlik ve kararlılık güncellemeleri içerir. Devam etmek için lütfen uygulamayı güncelleyin.'
                              : config.updateNote.trim(),
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 18),
                      if (_error != null) ...[
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.orangeAccent, fontSize: 12)),
                        const SizedBox(height: 10),
                      ],
                      ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2AA8A8),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        onPressed: _opening ? null : _downloadAndUpdate,
                        icon: _opening
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
                            : const Icon(Icons.download),
                        label: const Text('Şimdi İndir ve Güncelle', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Bu güncelleme zorunludur. Güncelleme tamamlanana kadar uygulama kullanılamaz.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ForceUpdateGate extends StatelessWidget {
  final Widget child;
  const ForceUpdateGate({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppConfig?>(
      valueListenable: AdminUpdateService.configNotifier,
      builder: (context, config, _) {
        if (AdminUpdateService.isForceUpdateRequired(config)) {
          return ForceUpdateScreen(config: config!);
        }
        return child;
      },
    );
  }
}

/// Prompts for the admin PIN (default 1001) and opens the control center.
Future<void> openAdminControlCenter(BuildContext context) async {
  final ctrl = TextEditingController();
  String? error;
  final verified = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (dialogCtx, setDialog) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Row(
          children: [
            Icon(Icons.admin_panel_settings, color: Color(0xFF4ADE80)),
            SizedBox(width: 8),
            Expanded(child: Text('Yönetici PİN Kodu', style: TextStyle(fontSize: 17))),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Yönetici Kontrol Merkezi\'ne erişmek için PİN kodunu girin.', style: TextStyle(fontSize: 12, color: Colors.white70)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              decoration: InputDecoration(
                labelText: 'Yönetici PİN Kodu',
                prefixIcon: const Icon(Icons.lock),
                border: const OutlineInputBorder(),
                errorText: error,
                counterText: '',
              ),
              onSubmitted: (_) async {
                if (await AdminPinService.verify(ctrl.text)) {
                  if (dialogCtx.mounted) Navigator.pop(dialogCtx, true);
                } else {
                  setDialog(() => error = 'Hatalı yönetici PİN kodu.');
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogCtx, false), child: const Text('İptal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
            onPressed: () async {
              if (await AdminPinService.verify(ctrl.text)) {
                if (dialogCtx.mounted) Navigator.pop(dialogCtx, true);
              } else {
                setDialog(() => error = 'Hatalı yönetici PİN kodu.');
              }
            },
            child: const Text('Giriş Yap'),
          ),
        ],
      ),
    ),
  );
  ctrl.dispose();
  if (verified == true && context.mounted) {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AdminControlCenterScreen()),
    );
  }
}

class AdminControlCenterScreen extends StatefulWidget {
  const AdminControlCenterScreen({super.key});

  @override
  State<AdminControlCenterScreen> createState() => _AdminControlCenterScreenState();
}

class _AdminControlCenterScreenState extends State<AdminControlCenterScreen> {
  final TextEditingController _versionCtrl = TextEditingController(text: '8.1.0');
  final TextEditingController _noteCtrl = TextEditingController();
  final TextEditingController _urlCtrl = TextEditingController(text: 'https://github.com');
  final TextEditingController _broadcastCtrl = TextEditingController();
  final TextEditingController _currentPinCtrl = TextEditingController();
  final TextEditingController _newPinCtrl = TextEditingController();
  final TextEditingController _confirmPinCtrl = TextEditingController();
  bool _forceUpdate = false;
  bool _publishing = false;
  bool _loadingConfig = true;
  bool _loadingItems = true;
  bool _sendingBroadcast = false;
  bool _changingPin = false;
  List<RegisteredItem> _items = [];

  @override
  void initState() {
    super.initState();
    _loadConfig();
    _loadItems();
  }

  @override
  void dispose() {
    _versionCtrl.dispose();
    _noteCtrl.dispose();
    _urlCtrl.dispose();
    _broadcastCtrl.dispose();
    _currentPinCtrl.dispose();
    _newPinCtrl.dispose();
    _confirmPinCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    await AdminUpdateService.loadConfig();
    if (!mounted) return;
    final cfg = AdminUpdateService.configNotifier.value;
    if (cfg != null) {
      _versionCtrl.text = cfg.minRequiredVersion.isNotEmpty ? cfg.minRequiredVersion : '8.1.0';
      _noteCtrl.text = cfg.updateNote;
      _urlCtrl.text = cfg.apkUrl.isNotEmpty ? cfg.apkUrl : 'https://github.com';
      _forceUpdate = cfg.forceUpdate;
    }
    setState(() => _loadingConfig = false);
  }

  Future<void> _loadItems() async {
    if (mounted) setState(() => _loadingItems = true);
    final list = await CloudService.fetchFamilyItems();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loadingItems = false;
    });
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _publishUpdate() async {
    if (_publishing) return;
    final version = _versionCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    if (version.isEmpty) {
      _snack('Hedef sürüm boş olamaz.');
      return;
    }
    if (url.isEmpty) {
      _snack('APK indirme bağlantısı boş olamaz.');
      return;
    }
    if (!SecurityShieldService.isSafeWebUrl(url)) {
      SecurityShieldService.reportBlockedLink(url);
      _snack('Zararlı veya geçersiz bağlantı engellendi (yalnızca http/https).');
      return;
    }
    setState(() => _publishing = true);
    final ok = await AdminUpdateService.publish(
      forceUpdate: _forceUpdate,
      minVersion: version,
      updateNote: _noteCtrl.text,
      apkUrl: url,
    );
    if (!mounted) return;
    setState(() => _publishing = false);
    _snack(ok
        ? 'Güncelleme ayarları tüm cihazlara yayınlandı (Sürüm $version).'
        : 'Yayınlanamadı. Supabase bağlantısını ve yönetici oturumunu kontrol edin.');
  }

  Future<void> _deleteItem(RegisteredItem item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Uzaktan Cihaz Sil', style: TextStyle(color: Colors.redAccent)),
        content: Text('${item.name} kaydı tüm aile cihazlarından silinsin mi?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('İptal')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    final ok = await CloudService.deleteFamilyItem(item.id);
    if (!mounted) return;
    if (ok) {
      setState(() => _items.removeWhere((e) => e.id == item.id));
      _snack('${item.name} uzaktan silindi.');
    } else {
      _snack('Cihaz silinemedi. Bağlantıyı kontrol edin.');
    }
  }

  Future<void> _sendBroadcast({required bool alarm}) async {
    if (_sendingBroadcast) return;
    final text = _broadcastCtrl.text.trim();
    if (text.isEmpty) {
      _snack('Duyuru mesajı boş olamaz.');
      return;
    }
    setState(() => _sendingBroadcast = true);
    final ok = await CloudService.sendBroadcast(text, alarm: alarm);
    if (!mounted) return;
    setState(() => _sendingBroadcast = false);
    if (ok) {
      _broadcastCtrl.clear();
      _snack(alarm ? 'Toplu alarm tüm aile cihazlarına gönderildi.' : 'Toplu duyuru tüm aile cihazlarına gönderildi.');
    } else {
      _snack('Duyuru gönderilemedi. Supabase bağlantısını kontrol edin.');
    }
  }

  Future<void> _saveAdminPin() async {
    if (_changingPin) return;
    final l = AppLocalizations.of(context);
    final current = _currentPinCtrl.text.trim();
    final next = _newPinCtrl.text.trim();
    final confirm = _confirmPinCtrl.text.trim();
    if (!await AdminPinService.verify(current)) {
      _snack(l.t('admin_pin_wrong_current'));
      return;
    }
    if (!RegExp(r'^\d{4,8}$').hasMatch(next)) {
      _snack(l.t('admin_pin_invalid_format'));
      return;
    }
    if (next != confirm) {
      _snack(l.t('admin_pin_mismatch'));
      return;
    }
    setState(() => _changingPin = true);
    await AdminPinService.setPin(next);
    if (!mounted) return;
    _currentPinCtrl.clear();
    _newPinCtrl.clear();
    _confirmPinCtrl.clear();
    setState(() => _changingPin = false);
    _snack(l.t('admin_pin_saved'));
  }

  Future<void> _changeAdminPin() async {
    final l = AppLocalizations.of(context);
    final currentCtrl = TextEditingController();
    final newCtrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;
    final changed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: const Color(0xFF0E2923),
          title: Text(l.t('admin_pin_change_title'), style: const TextStyle(fontSize: 16, color: Color(0xFF4ADE80))),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: currentCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                decoration: InputDecoration(labelText: l.t('admin_pin_current_label'), counterText: ''),
              ),
              TextField(
                controller: newCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                decoration: InputDecoration(labelText: l.t('admin_pin_new_label'), counterText: ''),
              ),
              TextField(
                controller: confirmCtrl,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 8,
                decoration: InputDecoration(labelText: l.t('admin_pin_confirm_label'), counterText: '', errorText: error),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.t('generic_cancel'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
              onPressed: () async {
                final current = currentCtrl.text.trim();
                final p1 = newCtrl.text.trim();
                final p2 = confirmCtrl.text.trim();
                if (!await AdminPinService.verify(current)) {
                  setDialog(() => error = l.t('admin_pin_wrong_current'));
                  return;
                }
                if (!RegExp(r'^\d{4,8}$').hasMatch(p1)) {
                  setDialog(() => error = l.t('admin_pin_invalid_format'));
                  return;
                }
                if (p1 != p2) {
                  setDialog(() => error = l.t('admin_pin_mismatch'));
                  return;
                }
                await AdminPinService.setPin(p1);
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(l.t('generic_save')),
            ),
          ],
        ),
      ),
    );
    currentCtrl.dispose();
    newCtrl.dispose();
    confirmCtrl.dispose();
    if (changed == true) _snack(l.t('admin_pin_saved'));
  }

  Widget _sectionHeader(IconData icon, String title, {Color color = const Color(0xFF4ADE80)}) {
    return Row(
      children: [
        Icon(icon, color: color, size: 22),
        const SizedBox(width: 8),
        Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 15))),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: const Text('Yönetici Kontrol Merkezi'),
        actions: [
          IconButton(
            tooltip: 'Yönetici PİN Kodunu Değiştir',
            onPressed: _changeAdminPin,
            icon: const Icon(Icons.password, color: Color(0xFF4ADE80)),
          ),
          IconButton(
            tooltip: 'Yenile',
            onPressed: () {
              _loadConfig();
              _loadItems();
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          glassCard(
            borderColor: const Color(0xFF4ADE80),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _sectionHeader(Icons.password, AppLocalizations.of(context).t('admin_pin_change_title')),
                const SizedBox(height: 8),
                TextField(
                  controller: _currentPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).t('admin_pin_current_label'),
                    prefixIcon: const Icon(Icons.lock),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _newPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).t('admin_pin_new_label'),
                    prefixIcon: const Icon(Icons.password),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _confirmPinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  decoration: InputDecoration(
                    labelText: AppLocalizations.of(context).t('admin_pin_confirm_label'),
                    prefixIcon: const Icon(Icons.verified_user),
                    border: const OutlineInputBorder(),
                    isDense: true,
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4ADE80),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: _changingPin ? null : _saveAdminPin,
                  icon: const Icon(Icons.save),
                  label: Text(
                    AppLocalizations.of(context).t('generic_save'),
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
                _sectionHeader(Icons.system_update, 'Zorunlu Güncelleme Yönetimi'),
                const SizedBox(height: 6),
                Text(
                  'Mevcut uygulama sürümü: $kAppVersion • Hedef sürüm daha yüksek olmalıdır (örn. 8.1.0).',
                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _versionCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Hedef Sürüm (7.1.0 vb.)',
                    prefixIcon: Icon(Icons.new_releases),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _noteCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Güncelleme Notu',
                    prefixIcon: Icon(Icons.notes),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'APK İndirme Linki',
                    hintText: 'https://github.com',
                    prefixIcon: Icon(Icons.link),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 6),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Zorunlu Güncellemeyi Aktif Et', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  subtitle: const Text('Hedef sürüm mevcut sürümden büyükse uygulama kilitlenir.', style: TextStyle(fontSize: 11)),
                  value: _forceUpdate,
                  activeTrackColor: const Color(0xFF2AA8A8),
                  onChanged: (v) => setState(() => _forceUpdate = v),
                ),
                const SizedBox(height: 6),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2AA8A8),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                  onPressed: _publishing || _loadingConfig ? null : _publishUpdate,
                  icon: const Icon(Icons.campaign),
                  label: Text(
                    _publishing ? 'Yayınlanıyor...' : 'Tüm Cihazlara Yayınla',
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
                Row(
                  children: [
                    Expanded(child: _sectionHeader(Icons.devices, 'Kayıtlı Aile Üyeleri / Cihazlar (${_items.length})')),
                    IconButton(tooltip: 'Listeyi Yenile', onPressed: _loadItems, icon: const Icon(Icons.refresh, color: Color(0xFF2AA8A8))),
                  ],
                ),
                if (_loadingItems)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator(color: Color(0xFF2AA8A8))),
                  )
                else if (_items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'Kayıtlı cihaz bulunamadı. Supabase aile oturumu açıkken aile üyeleri ve cihazlar burada listelenir.',
                      style: TextStyle(fontSize: 12, color: Colors.white70),
                    ),
                  )
                else
                  for (final item in _items)
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.black26,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white12),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.devices_other, color: Color(0xFF2AA8A8), size: 22),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(item.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                Text(
                                  '${item.category.label} • ${item.status} • ${item.subtitle}',
                                  style: const TextStyle(fontSize: 11, color: Colors.white70),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Uzaktan Cihazı Sil',
                            onPressed: () => _deleteItem(item),
                            icon: const Icon(Icons.delete_forever, color: Colors.redAccent),
                          ),
                        ],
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
                _sectionHeader(Icons.cell_tower, 'Tüm Gruba Toplu Duyuru / Alarm'),
                const SizedBox(height: 8),
                TextField(
                  controller: _broadcastCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Duyuru / Alarm Mesajı',
                    hintText: 'Örn: Bugün 18:00\'de aile toplantısı var.',
                    border: OutlineInputBorder(),
                  ),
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
                        onPressed: _sendingBroadcast ? null : () => _sendBroadcast(alarm: false),
                        icon: const Icon(Icons.campaign),
                        label: const Text('Toplu Duyuru Gönder', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.redAccent,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                        onPressed: _sendingBroadcast ? null : () => _sendBroadcast(alarm: true),
                        icon: const Icon(Icons.notifications_active),
                        label: const Text('Toplu Alarm Gönder', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 70),
        ],
      ),
    );
  }
}
