import 'package:media_kit/media_kit.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'cloud_media.dart';
import 'remote_device_center.dart';
import 'models.dart';
import 'control_panel.dart';
import 'global_radar.dart';
import 'admin_update.dart';
import 'security_shield.dart';
import 'localization.dart';
import 'user_manual.dart';
import 'share_invite.dart';
import 'auto_gps_discovery.dart';

const MethodChannel _familyRSystemChannel = MethodChannel('com.familyr.family_r/system');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await AppLocalizations.instance.init();
  await CloudService.init();
  unawaited(AdminUpdateService.init());
  SecurityShieldService.startMonitoring();
  runApp(const FamilyRApp());
}

class FamilyRApp extends StatelessWidget {
  const FamilyRApp({super.key});
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.instance;
    return LocalizationScope(
      loc: loc,
      child: ListenableBuilder(
        listenable: loc,
        builder: (context, _) {
          return MaterialApp(
            title: 'Family-R',
            debugShowCheckedModeBanner: false,
            theme: ThemeData.dark().copyWith(
              primaryColor: const Color(0xFF2AA8A8),
              colorScheme: const ColorScheme.dark(primary: Color(0xFF2AA8A8), secondary: Color(0xFF4ADE80)),
            ),
            builder: (context, child) => Directionality(
              textDirection: loc.isRtl ? TextDirection.rtl : TextDirection.ltr,
              child: ForceUpdateGate(child: child ?? const SizedBox.shrink()),
            ),
            home: const SplashScreen(),
          );
        },
      ),
    );
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => AppLockGate(
              unlockedBuilder: (_) => const HomeHubScreen(),
            ),
          ),
        );
      }
    });
  }
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return BgScaffold(
      child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Image.asset('assets/images/app_logo.png', width: 170, height: 170),
        const SizedBox(height: 16),
        Text(l.t('app_tagline'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 15)),
        const SizedBox(height: 24),
        const CircularProgressIndicator(color: Color(0xFF2AA8A8)),
      ])),
    );
  }
}

class PhoneLoginScreen extends StatefulWidget {
  const PhoneLoginScreen({super.key});
  @override
  State<PhoneLoginScreen> createState() => _PhoneLoginScreenState();
}

class _PhoneLoginScreenState extends State<PhoneLoginScreen> {
  final _phoneCtrl = TextEditingController(text: '+49 170 0000000');
  final _codeCtrl = TextEditingController(text: 'FAM-2026-R');
  bool _gdpr = true;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return BgScaffold(
      child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(children: [
        const SizedBox(height: 8),
        const Center(child: LanguageSelector()),
        const SizedBox(height: 14),
        Image.asset('assets/images/app_logo.png', width: 130, height: 130),
        const SizedBox(height: 20),
        glassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(l.t('login_title'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: l.t('login_phone_label'), prefixIcon: const Icon(Icons.phone_android), border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: _codeCtrl, decoration: InputDecoration(labelText: l.t('login_code_label'), prefixIcon: const Icon(Icons.group), border: const OutlineInputBorder())),
          CheckboxListTile(value: _gdpr, contentPadding: EdgeInsets.zero, onChanged: (v) => setState(() => _gdpr = v ?? false), title: Text(l.t('login_gdpr'), style: const TextStyle(fontSize: 12))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
            icon: const Icon(Icons.login),
            label: Text(l.t('login_button'), style: const TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () {
              if (!_gdpr) return;
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                  builder: (_) => AppLockGate(
                    unlockedBuilder: (_) => const HomeHubScreen(),
                  ),
                ),
              );
            },
          ),
        ])),
      ])),
    );
  }
}

class HomeHubScreen extends StatefulWidget {
  const HomeHubScreen({super.key});
  @override
  State<HomeHubScreen> createState() => _HomeHubScreenState();
}

class _HomeHubScreenState extends State<HomeHubScreen> {
  final _storage = const FlutterSecureStorage();
  int _filter = 0;
  List<RegisteredItem> _items = [];
  String _familyCode = 'FAM-2026-R';

  @override
  void initState() {
    super.initState();
    _load().then((_) {
      if (mounted) _initRealtimeSubscriptions();
    });
    _loadFamilyCode();
  }

  Future<void> _loadFamilyCode() async {
    final code = await resolveFamilyCode();
    if (!mounted) return;
    if (code != _familyCode) setState(() => _familyCode = code);
  }

  Future<void> _initRealtimeSubscriptions() async {
    // Start real-time walkie & SOS / device commands for the current family
    final familyCode = await CloudService.ensureFamilyCode();
    if (familyCode.isNotEmpty) {
      await CloudService.startWalkieRealtime();
      await CloudService.startSosRealtime(
        (sender, note) {
          if (mounted) _handleIncomingSos(sender, note);
        },
        onDeviceCommand: (command) {
          if (mounted) _handleDeviceCommand(command);
        },
      );
    }
  }

  void _handleIncomingSos(String sender, String note) {
    debugPrint('SOS alert: $note from $sender');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _showIncomingSosDialog(sender, note);
    });
  }

  Future<void> _showIncomingSosDialog(String sender, String note) async {
    final l = AppLocalizations.of(context);
    final duress = note.startsWith('DURESS_SOS:') || note.startsWith('DURESS_GPS:');
    final alarm = note.startsWith('BROADCAST_ALARM:');
    final broadcast = !duress && !alarm && note.startsWith('BROADCAST:');
    String title;
    String body;
    if (duress) {
      final prefix = note.startsWith('DURESS_SOS:') ? 'DURESS_SOS:' : 'DURESS_GPS:';
      final coords = note.substring(prefix.length).trim();
      title = l.t('incoming_duress_title');
      final detail = note.startsWith('DURESS_SOS:')
          ? l.t('incoming_duress_sos_priority')
          : l.t('incoming_duress_gps_label');
      final location = coords.isNotEmpty
          ? l.t('incoming_location', {'coords': coords})
          : l.t('incoming_no_location');
      body = l.t('incoming_duress_body', {'sender': sender, 'detail': detail, 'location': location});
      unawaited(AntiTheftService.startAlarm());
    } else if (alarm) {
      title = l.t('incoming_alarm_title');
      body = note.substring('BROADCAST_ALARM:'.length).trim();
      unawaited(AntiTheftService.startAlarm());
    } else if (broadcast) {
      title = l.t('incoming_broadcast_title');
      body = note.substring('BROADCAST:'.length).trim();
    } else {
      title = l.t('incoming_sos_title', {'sender': sender});
      body = note;
    }
    await showDialog<void>(
      context: context,
      barrierDismissible: !(duress || alarm),
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: Text(title, style: const TextStyle(color: Colors.redAccent, fontSize: 17)),
        content: Text(body.isEmpty ? l.t('incoming_sos_empty') : body),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: (duress || alarm) ? Colors.redAccent : const Color(0xFF2AA8A8),
              foregroundColor: (duress || alarm) ? Colors.white : Colors.black,
            ),
            onPressed: () async {
              if (duress || alarm) await AntiTheftService.stopAlarm();
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: Text((duress || alarm) ? l.t('alarm_stop_close') : l.t('generic_ok')),
          ),
        ],
      ),
    );
  }

  Future<void> _addItemFromTool(RegisteredItem item) async {
    if (_items.any((e) => e.id == item.id)) return;
    if (mounted) setState(() => _items.add(item));
    await _save();
  }

  Future<void> _openAutoGpsDiscovery() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AutoGpsDiscoveryScreen(
          items: _items,
          onAddItem: _addItemFromTool,
          onUpdateItem: (item) async {
            if (mounted) setState(() {});
            await _save();
          },
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _showExitDialog() async {
    final l = AppLocalizations.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: Text(l.t('exit_dialog_title'), style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80))),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.lock, color: Colors.redAccent),
              title: Text(l.t('exit_lock_close_title')),
              subtitle: Text(l.t('exit_lock_close_sub')),
              onTap: () {
                Navigator.pop(ctx);
                SystemNavigator.pop();
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.logout, color: Color(0xFF2AA8A8)),
              title: Text(l.t('exit_logout_title')),
              subtitle: Text(l.t('exit_logout_sub')),
              onTap: () async {
                Navigator.pop(ctx);
                await CloudService.stopRealtime();
                await CloudService.signOut();
                if (!mounted) return;
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const PhoneLoginScreen()),
                  (route) => false,
                );
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.delete_forever, color: Colors.redAccent),
              title: Text(l.t('exit_reset_title')),
              subtitle: Text(l.t('exit_reset_sub')),
              onTap: () async {
                Navigator.pop(ctx);
                await CloudService.stopRealtime();
                await CloudService.signOut();
                try {
                  await _storage.deleteAll();
                } catch (_) {}
                if (!mounted) return;
                Navigator.of(context).pushAndRemoveUntil(
                  MaterialPageRoute(builder: (_) => const PhoneLoginScreen()),
                  (route) => false,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  void _handleDeviceCommand(DeviceCommand command) {
    final l = AppLocalizations.of(context);
    final targetsThisDevice = _items.any((item) => item.id == command.targetItemId);
    if (!targetsThisDevice) return;
    if (command.command == 'ALARM') {
      AntiTheftService.startAlarm();
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF0E2923),
          title: Text(l.t('device_alarm_title'), style: const TextStyle(color: Colors.redAccent)),
          content: Text(
            command.message.isNotEmpty ? command.message : l.t('device_alarm_default'),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.redAccent,
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                await AntiTheftService.stopAlarm();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(l.t('device_unlock_button')),
            ),
          ],
        ),
      );
    } else if (command.command == 'LOCK') {
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF0E2923),
          title: Text(l.t('device_lock_title'), style: const TextStyle(color: Color(0xFF4ADE80))),
          content: Text(
            command.message.isNotEmpty ? command.message : l.t('device_lock_default'),
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2AA8A8),
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.pop(ctx),
              child: Text(l.t('device_unlock_button')),
            ),
          ],
        ),
      );
    }
  }

  List<RegisteredItem> _defaultItems() => [
        RegisteredItem(id: '1', name: 'Ahmet (Çocuk)', category: ItemCategory.kisi, subtitle: 'Frankfurt Merkez • Okul Yolu', status: 'Çevrimiçi', lat: 50.1109, lng: 8.6821, battery: 86, rtspOrPhone: '+49 171 1112233', extraInfo: 'Kan Grubu: A Rh+ | Pasaport: U123456'),
        RegisteredItem(id: '2', name: AppLocalizations.instance.t('default_ev_ici_camera_name'), category: ItemCategory.evIci, subtitle: 'Salon & Koridor • ONVIF/RTSP', status: 'Aktif (HD)', lat: 50.1155, lng: 8.6724, rtspOrPhone: 'rtsp://admin:1234@192.168.1.50:554/stream1', extraInfo: 'Komşu Acil: +49 172 9988776'),
        RegisteredItem(id: '3', name: 'Ana Giriş Kapısı', category: ItemCategory.evKapisi, subtitle: 'Dış Kapı Zili • Çift Yönlü Ses', status: 'Bağlı', lat: 50.1156, lng: 8.6725, rtspOrPhone: 'rtsp://admin:1234@192.168.1.51:554/door', extraInfo: 'Gece Görüşü: Açık | İnterkom Aktif'),
        RegisteredItem(id: '4', name: 'Aile Aracı (Dashcam)', category: ItemCategory.araba, subtitle: 'F-FR 2026 • İzin Yolu Hazır', status: 'Park Halinde', lat: 50.1140, lng: 8.6750, battery: 95, rtspOrPhone: 'rtsp://192.168.43.1:554/live', extraInfo: 'Plaka: F-FR 2026 | Sigorta: Allianz #99812'),
        RegisteredItem(
          id: '5',
          name: 'Kendi Laptop / PC',
          category: ItemCategory.laptopPc,
          subtitle: 'Ev Ofis • Webcam & Uzaktan Erişim',
          status: 'Çevrimiçi',
          lat: 50.1123,
          lng: 8.6790,
          battery: 72,
          rtspOrPhone: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
          extraInfo: 'Seri No / IMEI: PC-FR-2026-001\nWebcam Kamera Linki: https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
        ),
        RegisteredItem(
          id: '6',
          name: 'Yedek Cep Telefonu',
          category: ItemCategory.cepTelefonu,
          subtitle: 'Aile Yedek Hattı • Ön/Arka Kamera',
          status: 'Çevrimiçi',
          lat: 50.1130,
          lng: 8.6805,
          battery: 88,
          rtspOrPhone: 'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8',
          extraInfo: 'Seri No / IMEI: 356789012345678',
        ),
      ];

  Future<void> _load() async {
    final raw = await _storage.read(key: 'family_r_items');
    if (raw != null && raw.trim().isNotEmpty) {
      List<RegisteredItem> loaded = [];
      try {
        loaded = (jsonDecode(raw) as List)
            .map((e) => RegisteredItem.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      } catch (_) {
        loaded = [];
      }
      if (loaded.isEmpty) loaded = _defaultItems();
      var changed = false;
      for (final item in loaded) {
        if (isLegacyIndoorCameraTitle(item.name)) {
          item.name = AppLocalizations.instance.t('default_ev_ici_camera_name');
          changed = true;
        }
      }
      final defaults = _defaultItems();
      if (!loaded.any((e) => e.category == ItemCategory.laptopPc)) {
        loaded.add(defaults.firstWhere((e) => e.category == ItemCategory.laptopPc));
        changed = true;
      }
      if (!loaded.any((e) => e.category == ItemCategory.cepTelefonu)) {
        loaded.add(defaults.firstWhere((e) => e.category == ItemCategory.cepTelefonu));
        changed = true;
      }
      if (mounted) setState(() => _items = loaded);
      if (changed) await _save();
    } else {
      _items = _defaultItems();
      await _save();
      if (mounted) setState(() {});
    }
  }

  Future<void> _save() async { await _storage.write(key: 'family_r_items', value: jsonEncode(_items.map((e) => e.toJson()).toList())); for (final i in _items) { await CloudService.syncItem(i); } }

  void _addDialog() {
    final l = AppLocalizations.of(context);
    final n = TextEditingController(); final s = TextEditingController(); final c = TextEditingController();
    var cat = ItemCategory.evIci;
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      backgroundColor: const Color(0xFF0E2923),
      title: Text(l.t('add_dialog_title'), style: const TextStyle(fontSize: 16, color: Color(0xFF4ADE80))),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<ItemCategory>(initialValue: cat, decoration: InputDecoration(labelText: l.t('add_category_label')), items: [
          DropdownMenuItem(value: ItemCategory.kisi, child: Text(l.t('add_cat_kisi'))),
          DropdownMenuItem(value: ItemCategory.evIci, child: Text(l.t('add_cat_evIci'))),
          DropdownMenuItem(value: ItemCategory.evKapisi, child: Text(l.t('add_cat_evKapisi'))),
          DropdownMenuItem(value: ItemCategory.araba, child: Text(l.t('add_cat_araba'))),
          DropdownMenuItem(value: ItemCategory.laptopPc, child: Text(l.t('add_cat_laptopPc'))),
          DropdownMenuItem(value: ItemCategory.cepTelefonu, child: Text(l.t('add_cat_cepTelefonu'))),
        ], onChanged: (v) => setD(() => cat = v!)),
        const SizedBox(height: 8),
        TextField(controller: n, decoration: InputDecoration(labelText: l.t('add_name_label'))),
        const SizedBox(height: 8),
        TextField(controller: s, decoration: InputDecoration(labelText: l.t('add_location_label'))),
        const SizedBox(height: 8),
        TextField(controller: c, decoration: InputDecoration(labelText: l.t('add_camera_label'), hintText: 'rtsp://admin:1234@192.168.1.50:554/stream')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.t('generic_cancel'))),
        ElevatedButton(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
          onPressed: () async {
            if (n.text.trim().isEmpty) return;
            setState(() => _items.add(RegisteredItem(id: '${DateTime.now().millisecondsSinceEpoch}', name: n.text.trim(), category: cat, subtitle: s.text.isEmpty ? l.t('add_default_subtitle') : s.text, status: l.t('add_default_status'), lat: 50.0857, lng: 8.8277, rtspOrPhone: c.text.trim())));
            await _save();
            if (ctx.mounted) Navigator.pop(ctx);
          },
          child: Text(l.t('generic_save')),
        ),
      ],
    )));
  }

  IconData _icon(ItemCategory c) {
    switch (c) {
      case ItemCategory.kisi:
        return Icons.person;
      case ItemCategory.evIci:
        return Icons.home;
      case ItemCategory.evKapisi:
        return Icons.door_front_door;
      case ItemCategory.araba:
        return Icons.directions_car;
      case ItemCategory.laptopPc:
        return Icons.laptop;
      case ItemCategory.cepTelefonu:
        return Icons.smartphone;
    }
  }

  String _categoryLabel(AppLocalizations l, ItemCategory c) {
    switch (c) {
      case ItemCategory.kisi:
        return l.t('cat_kisi');
      case ItemCategory.evIci:
        return l.t('cat_evIci');
      case ItemCategory.evKapisi:
        return l.t('cat_evKapisi');
      case ItemCategory.araba:
        return l.t('cat_araba');
      case ItemCategory.laptopPc:
        return l.t('cat_laptopPc');
      case ItemCategory.cepTelefonu:
        return l.t('cat_cepTelefonu');
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final list = _items.where((i) => _filter == 0 || i.category.index == _filter - 1).toList();
    final tabs = [
      l.t('filter_all'),
      for (final c in ItemCategory.values) _categoryLabel(l, c),
    ];
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent, elevation: 0,
        leading: Padding(padding: const EdgeInsets.all(8), child: Image.asset('assets/images/app_logo.png')),
        title: Text(l.t('home_title'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(42),
          child: Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Center(child: LanguageSelector()),
          ),
        ),
        actions: [
          IconButton(
            tooltip: l.t('tooltip_share_app'),
            icon: const Icon(Icons.share, color: Color(0xFF4ADE80)),
            onPressed: () => showShareInviteSheet(context),
          ),
          IconButton(
            tooltip: l.t('tooltip_user_manual'),
            icon: const Icon(Icons.menu_book, color: Color(0xFF2AA8A8)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const UserManualScreen()),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            tooltip: l.t('tooltip_general_settings'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => GeneralSettingsScreen(items: _items, onAddItem: _addItemFromTool))),
          ),
          PopupMenuButton<String>(
            tooltip: l.t('tooltip_more'),
            onSelected: (value) {
              if (value == 'safety') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GlobalSafetyToolsScreen(items: _items, onAddItem: _addItemFromTool),
                  ),
                );
              } else if (value == 'admin') {
                openAdminControlCenter(context);
              } else if (value == 'exit') {
                _showExitDialog();
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'safety',
                child: Row(children: [
                  const Icon(Icons.health_and_safety, color: Color(0xFF4ADE80), size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text(l.t('tooltip_safety_tools'))),
                ]),
              ),
              PopupMenuItem(
                value: 'admin',
                child: Row(children: [
                  const Icon(Icons.admin_panel_settings, color: Color(0xFF2AA8A8), size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text(l.t('tooltip_admin_center'))),
                ]),
              ),
              PopupMenuItem(
                value: 'exit',
                child: Row(children: [
                  const Icon(Icons.lock, color: Colors.redAccent, size: 20),
                  const SizedBox(width: 8),
                  Flexible(child: Text(l.t('exit_lock_button'), style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold))),
                ]),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF2AA8A8),
        foregroundColor: Colors.black,
        onPressed: _addDialog,
        icon: const Icon(Icons.add),
        label: Text(l.t('fab_add'), style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: kToolbarHeight + 44),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFF59E0B),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 11),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _openAutoGpsDiscovery,
                icon: const Icon(Icons.radar, size: 20),
                label: Text(
                  l.t('auto_gps_button'),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ),
          ),
          SizedBox(height: 46, child: ListView.builder(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), itemCount: tabs.length, itemBuilder: (_, i) => Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(label: Text(tabs[i]), selected: _filter == i, selectedColor: const Color(0xFF2AA8A8), labelStyle: TextStyle(color: _filter == i ? Colors.black : Colors.white, fontWeight: FontWeight.bold), onSelected: (_) => setState(() => _filter = i)),
          ))),
          Expanded(child: ListView.builder(padding: const EdgeInsets.all(12), itemCount: list.length, itemBuilder: (_, i) {
            final item = list[i];
            return Padding(padding: const EdgeInsets.only(bottom: 10), child: InkWell(
              onTap: () async { await Navigator.push(context, MaterialPageRoute(builder: (_) => Universal14ControlPanel(item: item, onSave: _save, onAddItem: _addItemFromTool))); setState(() {}); },
              child: glassCard(child: Row(children: [
                CircleAvatar(radius: 25, backgroundColor: const Color(0xFF2AA8A8).withValues(alpha: 0.25), child: Icon(_icon(item.category), color: const Color(0xFF4ADE80), size: 28)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(item.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  Text(item.subtitle, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                  Text('${item.status} • ${l.t('item_battery', {'battery': '${item.battery}'})}', style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 12)),
                ])),
                const SizedBox(width: 6),
                Column(children: [
                  Icon(
                    item.category.isRemoteDevice ? Icons.shield : Icons.grid_view_rounded,
                    color: item.category.isRemoteDevice ? const Color(0xFF4ADE80) : const Color(0xFF2AA8A8),
                  ),
                  Text(
                    item.category.isRemoteDevice ? l.t('item_menu_14_protect') : l.t('item_menu_14'),
                    style: const TextStyle(fontSize: 10),
                    textAlign: TextAlign.center,
                  ),
                ]),
              ])),
            ));
          })),
        ]),
      ),
    );
  }
}

class GeneralSettingsScreen extends StatefulWidget {
  final List<RegisteredItem>? items;
  final Future<void> Function(RegisteredItem item)? onAddItem;
  const GeneralSettingsScreen({super.key, this.items, this.onAddItem});
  @override
  State<GeneralSettingsScreen> createState() => _GeneralSettingsScreenState();
}

class _GeneralSettingsScreenState extends State<GeneralSettingsScreen> {
  bool _sos = true, _travel = true, _ghost = false;
  String _gps = '30';
  AppLockMode _lockMode = AppLockMode.none;
  String _lockPin = '';
  String _duressPin = '';
  bool _bioAvailable = false;
  bool _loadingLock = true;
  String _familyCode = 'FAM-2026-R';
  String? _downloadingCode;

  @override
  void initState() {
    super.initState();
    _loadLockSettings();
    _loadFamilyCode();
  }

  Future<void> _loadFamilyCode() async {
    final code = await resolveFamilyCode();
    if (!mounted) return;
    setState(() => _familyCode = code);
  }

  Future<void> _loadLockSettings() async {
    final mode = await AppLockService.getMode();
    final pin = await AppLockService.getPin();
    final duress = await AppLockService.getDuressPin();
    final bio = await AppLockService.canUseBiometrics();
    if (!mounted) return;
    setState(() {
      _lockMode = mode;
      _lockPin = pin;
      _duressPin = duress;
      _bioAvailable = bio;
      _loadingLock = false;
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  String _lockModeLabel(AppLocalizations l, AppLockMode mode) {
    switch (mode) {
      case AppLockMode.none:
        return l.t('lock_mode_none');
      case AppLockMode.pin:
        return l.t('lock_mode_pin');
      case AppLockMode.biometric:
        return l.t('lock_mode_bio');
      case AppLockMode.pinBiometric:
        return l.t('lock_mode_pin_bio');
    }
  }

  String _lockShortLabel(AppLocalizations l, AppLockMode mode) {
    switch (mode) {
      case AppLockMode.none:
        return l.t('lock_short_none');
      case AppLockMode.pin:
        return l.t('lock_short_pin');
      case AppLockMode.biometric:
        return l.t('lock_short_bio');
      case AppLockMode.pinBiometric:
        return l.t('lock_short_pin_bio');
    }
  }

  Future<String?> _askPin({
    required String title,
    required String label,
    bool allowEmpty = false,
    String? forbidden,
    bool obscure = true,
  }) async {
    final l = AppLocalizations.of(context);
    final ctrl = TextEditingController();
    final confirmCtrl = TextEditingController();
    String? error;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: const Color(0xFF0E2923),
          title: Text(title, style: const TextStyle(fontSize: 16, color: Color(0xFF4ADE80))),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: ctrl,
                autofocus: true,
                obscureText: obscure,
                keyboardType: TextInputType.number,
                maxLength: 8,
                decoration: InputDecoration(
                  labelText: label,
                  helperText: allowEmpty ? l.t('lock_pin_helper') : l.t('lock_pin_rule'),
                  counterText: '',
                ),
              ),
              TextField(
                controller: confirmCtrl,
                obscureText: obscure,
                keyboardType: TextInputType.number,
                maxLength: 8,
                decoration: InputDecoration(labelText: l.t('lock_pin_confirm_label', {'label': label}), counterText: '', errorText: error),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.t('generic_cancel'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
              onPressed: () {
                final p1 = ctrl.text.trim();
                final p2 = confirmCtrl.text.trim();
                if (allowEmpty && p1.isEmpty && p2.isEmpty) {
                  Navigator.pop(ctx, '');
                  return;
                }
                if (!RegExp(r'^\d{4,8}$').hasMatch(p1)) {
                  setDialog(() => error = l.t('lock_pin_err_format'));
                  return;
                }
                if (p1 != p2) {
                  setDialog(() => error = l.t('lock_pin_err_match'));
                  return;
                }
                if (forbidden != null && forbidden.isNotEmpty && p1 == forbidden) {
                  setDialog(() => error = l.t('lock_pin_err_same_duress'));
                  return;
                }
                Navigator.pop(ctx, p1);
              },
              child: Text(l.t('generic_save')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    confirmCtrl.dispose();
    return result;
  }

  Future<void> _changeLockPin() async {
    final l = AppLocalizations.of(context);
    final pin = await _askPin(
      title: l.t('lock_pin_dialog_title'),
      label: l.t('lock_pin_label'),
      forbidden: _duressPin,
    );
    if (pin == null) return;
    await AppLockService.setPin(pin);
    if (!mounted) return;
    setState(() => _lockPin = pin);
    _snack(l.t('lock_pin_saved'));
  }

  Future<void> _changeDuressPin() async {
    final l = AppLocalizations.of(context);
    final pin = await _askPin(
      title: l.t('lock_duress_dialog_title'),
      label: l.t('lock_duress_label'),
      allowEmpty: true,
      forbidden: _lockPin,
    );
    if (pin == null) return;
    await AppLockService.setDuressPin(pin);
    if (!mounted) return;
    setState(() => _duressPin = pin);
    _snack(pin.isEmpty ? l.t('lock_duress_removed') : l.t('lock_duress_saved'));
  }

  Future<void> _selectLockMode(AppLockMode mode) async {
    final l = AppLocalizations.of(context);
    if (mode.usesBiometric && !_bioAvailable) {
      if (mode == AppLockMode.biometric) {
        _snack(l.t('lock_bio_unavailable_mode'));
        return;
      }
      _snack(l.t('lock_bio_fallback'));
    }
    if (mode.usesPin && _lockPin.isEmpty) {
      final pin = await _askPin(
        title: l.t('lock_pin_create_title'),
        label: l.t('lock_pin_create_label'),
        forbidden: _duressPin,
      );
      if (pin == null) return;
      await AppLockService.setPin(pin);
      _lockPin = pin;
    }
    await AppLockService.setMode(mode);
    if (!mounted) return;
    setState(() => _lockMode = mode);
    _snack(l.t('lock_mode_saved', {'mode': _lockShortLabel(l, mode)}));
  }

  Future<void> _testBiometric() async {
    final l = AppLocalizations.of(context);
    final ok = await AppLockService.authenticateBiometric(l.t('lock_bio_test_reason'));
    if (!mounted) return;
    _snack(ok ? l.t('lock_bio_test_ok') : l.t('lock_bio_test_fail'));
    _loadLockSettings();
  }

  Future<void> _downloadPack(LanguageInfo info) async {
    if (_downloadingCode != null) return;
    final l = AppLocalizations.of(context);
    setState(() => _downloadingCode = info.code);
    final ok = await AppLocalizations.instance.downloadAndActivate(info);
    if (!mounted) return;
    setState(() => _downloadingCode = null);
    _snack(ok
        ? l.t('language_pack_activated', {'language': info.nativeName})
        : l.t('language_download_failed'));
  }

  Future<void> _removePack(LanguageInfo info) async {
    final l = AppLocalizations.of(context);
    await AppLocalizations.instance.removeExtraPack(info.code);
    if (!mounted) return;
    _snack(l.t('language_removed'));
  }

  Future<String?> _pickJsonFile() async {
    try {
      return await _familyRSystemChannel.invokeMethod<String>('pickTextFile');
    } catch (_) {
      return null;
    }
  }

  Future<void> _openLanguageImportDialog() async {
    final l = AppLocalizations.of(context);
    final ctrl = TextEditingController();
    String? error;
    final imported = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          backgroundColor: const Color(0xFF0E2923),
          title: Text(l.t('language_import_dialog_title'), style: const TextStyle(fontSize: 16, color: Color(0xFF4ADE80))),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l.t('language_import_hint'), style: const TextStyle(fontSize: 11, color: Colors.white70)),
                const SizedBox(height: 8),
                TextField(
                  controller: ctrl,
                  maxLines: 8,
                  style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                  decoration: InputDecoration(
                    hintText: '{"code":"it","name":"Italiano","strings":{...}}',
                    border: const OutlineInputBorder(),
                    errorText: error,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final content = await _pickJsonFile();
                    if (content != null && content.trim().isNotEmpty) {
                      ctrl.text = content;
                      setDialog(() => error = null);
                    }
                  },
                  icon: const Icon(Icons.folder_open, size: 18),
                  label: Text(l.t('language_pick_file')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.t('generic_cancel'))),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
              onPressed: () async {
                final code = await AppLocalizations.instance.importCustomPack(ctrl.text);
                if (code == null) {
                  setDialog(() => error = l.t('language_invalid_json'));
                  return;
                }
                if (ctx.mounted) Navigator.pop(ctx, code);
              },
              child: Text(l.t('language_import_button')),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (imported != null && mounted) {
      final info = AppLocalizations.instance.infoFor(imported);
      _snack(l.t('language_imported', {'language': info.nativeName}));
    }
  }

  Widget _sectionTitle(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, color: const Color(0xFF4ADE80), size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80), fontSize: 15)),
        ),
      ],
    );
  }

  Widget _languagePackRow(AppLocalizations l, LanguageInfo info, {required bool custom}) {
    final loc = AppLocalizations.instance;
    final installed = loc.isInstalled(info.code);
    final active = loc.currentCode == info.code;
    final downloading = _downloadingCode == info.code;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.black26,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: active ? const Color(0xFF4ADE80) : Colors.white12),
      ),
      child: Row(
        children: [
          Text(info.flag, style: const TextStyle(fontSize: 22)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        info.nativeName,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                    ),
                    if (custom) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF2AA8A8).withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(l.t('language_custom_badge'), style: const TextStyle(fontSize: 9, color: Color(0xFF2AA8A8))),
                      ),
                    ],
                  ],
                ),
                Text('${info.code.toUpperCase()} • ${info.englishName}', style: const TextStyle(fontSize: 10, color: Colors.white60)),
              ],
            ),
          ),
          if (downloading)
            const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF2AA8A8)))
          else if (installed) ...[
            if (active)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF4ADE80).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(l.t('language_active_badge'), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80))),
              )
            else
              TextButton(
                onPressed: () => AppLocalizations.instance.setLanguage(info.code),
                child: Text(l.t('language_activate'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: l.t('language_remove'),
              icon: const Icon(Icons.delete_outline, size: 18, color: Colors.redAccent),
              onPressed: () => _removePack(info),
            ),
          ] else
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2AA8A8),
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: const Size(0, 32),
              ),
              onPressed: () => _downloadPack(info),
              child: Text(l.t('language_download'), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final loc = AppLocalizations.instance;
    final currentInfo = loc.currentInfo;
    final customPacks = loc.installedExtraLanguages
        .where((e) => languageInfoForCode(e.code) == null)
        .toList();
    return BgScaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, title: Text(l.t('settings_title'))),
      child: ListView(padding: EdgeInsets.fromLTRB(14, kToolbarHeight + 8, 14, 40), children: [
        glassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.t('settings_group_title'), style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80))),
          Text(l.t('settings_group_line', {'code': _familyCode})),
          const Divider(),
          Text(l.t('settings_gps_title'), style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80))),
          DropdownButton<String>(value: _gps, isExpanded: true, items: [
            DropdownMenuItem(value: '5', child: Text(l.t('gps_5'))),
            DropdownMenuItem(value: '30', child: Text(l.t('gps_30'))),
            DropdownMenuItem(value: '120', child: Text(l.t('gps_120'))),
          ], onChanged: (v) => setState(() => _gps = v!)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(l.t('settings_sos')), value: _sos, onChanged: (v) => setState(() => _sos = v)),
          ListTile(contentPadding: EdgeInsets.zero, title: Text(l.t('settings_camera')), subtitle: Text(l.t('settings_camera_sub'))),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(l.t('settings_travel')), value: _travel, onChanged: (v) => setState(() => _travel = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(l.t('settings_ghost')), value: _ghost, onChanged: (v) => setState(() => _ghost = v)),
          ListTile(contentPadding: EdgeInsets.zero, title: Text(l.t('settings_cache')), subtitle: Text(l.t('settings_cache_sub'))),
        ])),
        const SizedBox(height: 12),
        glassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionTitle(Icons.share, l.t('share_section_title')),
              const SizedBox(height: 6),
              Text(l.t('share_section_desc'), style: const TextStyle(fontSize: 11, color: Colors.white70)),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4ADE80),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () => showShareInviteSheet(context),
                icon: const Icon(Icons.share),
                label: Text(l.t('share_button'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        glassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionTitle(Icons.translate, l.t('language_section_title')),
              const SizedBox(height: 6),
              Text(l.t('language_section_desc'), style: const TextStyle(fontSize: 11, color: Colors.white70)),
              const SizedBox(height: 8),
              Text(
                l.t('language_current', {'language': '${currentInfo.flag} ${currentInfo.nativeName} (${loc.currentCode.toUpperCase()})'}),
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)),
              ),
              const SizedBox(height: 10),
              Text(l.t('language_builtin_title'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Align(alignment: Alignment.centerLeft, child: LanguageSelector(showExtraActive: false)),
              const SizedBox(height: 12),
              Text(l.t('language_extra_title'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              for (final info in kDownloadableLanguages) _languagePackRow(l, info, custom: false),
              if (customPacks.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(l.t('language_custom_title'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                for (final info in customPacks) _languagePackRow(l, info, custom: true),
              ],
              const SizedBox(height: 8),
              Text(l.t('language_custom_title'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(l.t('language_upload_desc'), style: const TextStyle(fontSize: 11, color: Colors.white70)),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _openLanguageImportDialog,
                icon: const Icon(Icons.upload_file, size: 18),
                label: Text(l.t('language_upload_button')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        glassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionTitle(Icons.lock, l.t('lock_section_title')),
              const SizedBox(height: 6),
              Text(
                _bioAvailable ? l.t('lock_bio_available') : l.t('lock_bio_unavailable'),
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
              const SizedBox(height: 8),
              if (_loadingLock)
                const Center(child: Padding(padding: EdgeInsets.all(10), child: CircularProgressIndicator(color: Color(0xFF2AA8A8))))
              else ...[
                RadioGroup<AppLockMode>(
                  groupValue: _lockMode,
                  onChanged: (v) {
                    if (v != null) _selectLockMode(v);
                  },
                  child: Column(
                    children: [
                      for (final mode in AppLockMode.values)
                        RadioListTile<AppLockMode>(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: mode,
                          activeColor: const Color(0xFF4ADE80),
                          title: Text(_lockModeLabel(l, mode), style: const TextStyle(fontSize: 13)),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.black26,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.t('lock_active_mode', {'mode': _lockShortLabel(l, _lockMode)}),
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF4ADE80)),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l.t('lock_pin_status', {
                          'pin': _lockPin.isEmpty
                              ? l.t('lock_pin_not_set')
                              : l.t('lock_pin_set', {'digits': '${_lockPin.length}'}),
                          'duress': _duressPin.isEmpty ? l.t('lock_duress_off') : l.t('lock_duress_on'),
                        }),
                        style: const TextStyle(fontSize: 11, color: Colors.white70),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        l.t('lock_info_text'),
                        style: const TextStyle(fontSize: 11, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _changeLockPin,
                      icon: const Icon(Icons.password, size: 18),
                      label: Text(_lockPin.isEmpty ? l.t('lock_set_pin') : l.t('lock_change_pin')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _changeDuressPin,
                      icon: const Icon(Icons.shield, size: 18),
                      label: Text(_duressPin.isEmpty ? l.t('lock_set_duress') : l.t('lock_change_duress')),
                    ),
                    OutlinedButton.icon(
                      onPressed: _testBiometric,
                      icon: const Icon(Icons.fingerprint, size: 18),
                      label: Text(l.t('lock_test_bio')),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        const SecurityShieldStatusCard(),
        const SizedBox(height: 12),
        glassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionTitle(Icons.admin_panel_settings, l.t('admin_section_title')),
              const SizedBox(height: 6),
              Text(
                l.t('admin_section_desc'),
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF2AA8A8),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () => openAdminControlCenter(context),
                icon: const Icon(Icons.admin_panel_settings),
                label: Text(l.t('admin_open_button'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        glassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _sectionTitle(Icons.health_and_safety, l.t('safety_section_title')),
              const SizedBox(height: 6),
              Text(
                l.t('safety_section_desc'),
                style: const TextStyle(fontSize: 11, color: Colors.white70),
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4ADE80),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GlobalSafetyToolsScreen(
                      items: widget.items ?? const [],
                      onAddItem: widget.onAddItem,
                    ),
                  ),
                ),
                icon: const Icon(Icons.health_and_safety),
                label: Text(l.t('safety_open_button'), style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const UserManualScreen()),
          ),
          icon: const Icon(Icons.menu_book, size: 18),
          label: Text(l.t('manual_title')),
        ),
        const SizedBox(height: 40),
      ]),
    );
  }
}
