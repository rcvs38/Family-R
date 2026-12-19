import 'package:media_kit/media_kit.dart';
import 'cloud_media.dart';
import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'models.dart';
import 'control_panel.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  await CloudService.init();
  runApp(const FamilyRApp());
}

class FamilyRApp extends StatelessWidget {
  const FamilyRApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Family-R',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        primaryColor: const Color(0xFF2AA8A8),
        colorScheme: const ColorScheme.dark(primary: Color(0xFF2AA8A8), secondary: Color(0xFF4ADE80)),
      ),
      home: const SplashScreen(),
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
      if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const PhoneLoginScreen()));
    });
  }
  @override
  Widget build(BuildContext context) {
    return BgScaffold(
      child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Image.asset('assets/images/app_logo.png', width: 170, height: 170),
        const SizedBox(height: 16),
        const Text('Aile, Ev, Kapı & Yol Güvenlik Merkezi', style: TextStyle(color: Colors.white70, fontSize: 15)),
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
  final _otpCtrl = TextEditingController();
  bool _otpSent = false;
  bool _gdpr = true;
  String? _lastError;

  @override
  Widget build(BuildContext context) {
    return BgScaffold(
      child: SingleChildScrollView(padding: const EdgeInsets.all(20), child: Column(children: [
        const SizedBox(height: 20),
        Image.asset('assets/images/app_logo.png', width: 130, height: 130),
        const SizedBox(height: 20),
        glassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Telefon Numarası ile Giriş / Kayıt', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(controller: _phoneCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon Numarası (+49 / +90)', prefixIcon: Icon(Icons.phone_android), border: OutlineInputBorder())),
          if (_otpSent) ...[
            const SizedBox(height: 12),
            TextField(controller: _otpCtrl, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'SMS Doğrulama Kodu (Demo: 123456)', prefixIcon: Icon(Icons.lock), border: OutlineInputBorder())),
          ],
          CheckboxListTile(value: _gdpr, contentPadding: EdgeInsets.zero, onChanged: (v) => setState(() => _gdpr = v ?? false), title: const Text('DSGVO / Açık Rıza ve Konum Paylaşım Şartlarını Onaylıyorum', style: TextStyle(fontSize: 12))),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14)),
            icon: Icon(_otpSent ? Icons.verified_user : Icons.sms),
            label: Text(_otpSent ? 'Doğrula ve Giriş Yap' : 'Hemen Giriş Yap', style: const TextStyle(fontWeight: FontWeight.bold)),
            onPressed: () {
              if (!_gdpr) return;
              if (!_otpSent) {
                // First press: send OTP
                CloudService.sendOtp(_phoneCtrl.text).then((sent) {
                  if (sent) {
                    setState(() => _otpSent = true);
                  } else {
                    setState(() => _lastError = 'SMS gönderilemedi. Telefon numarasını kontrol edin.');
                  }
                });
              } else {
                // Second press: verify OTP
                CloudService.verifyOtp(_phoneCtrl.text, _otpCtrl.text).then((verified) {
                  if (verified && context.mounted) {
                    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomeHubScreen()));
                  } else {
                    setState(() => _lastError = 'Doğrulama kodu hatalı veya expired.');
                  }
                });
              }
            },
          ),
          if (_lastError != null) ...[
            const SizedBox(height: 8),
            Text(_lastError!, style: const TextStyle(color: Colors.red, fontSize: 12)),
          ],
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

  @override
  void initState() {
    super.initState();
    _load();
    _initRealtimeSubscriptions();
  }

  Future<void> _initRealtimeSubscriptions() async {
    // Start real-time walkie & SOS for the current family
    final familyCode = await CloudService.ensureFamilyCode();
    if (familyCode.isNotEmpty) {
      await CloudService.startWalkieRealtime();
      await CloudService.startSosRealtime((sender, note) {
        debugPrint('SOS alert: $note from $sender');
      });
    }
  }

  Future<void> _load() async {
    final raw = await _storage.read(key: 'family_r_items');
    if (raw != null) {
      setState(() => _items = (jsonDecode(raw) as List).map((e) => RegisteredItem.fromJson(e)).toList());
    } else {
      _items = [
        RegisteredItem(id: '1', name: 'Ahmet (Çocuk)', category: ItemCategory.kisi, subtitle: 'Frankfurt Merkez • Okul Yolu', status: 'Çevrimiçi', lat: 50.1109, lng: 8.6821, battery: 86, rtspOrPhone: '+49 171 1112233', extraInfo: 'Kan Grubu: A Rh+ | Pasaport: U123456'),
        RegisteredItem(id: '2', name: 'Frankfurt Ev İçi Kamera', category: ItemCategory.evIci, subtitle: 'Salon & Koridor • ONVIF/RTSP', status: 'Aktif (HD)', lat: 50.1155, lng: 8.6724, rtspOrPhone: 'rtsp://admin:1234@192.168.1.50:554/stream1', extraInfo: 'Komşu Acil: +49 172 9988776'),
        RegisteredItem(id: '3', name: 'Ana Giriş Kapısı', category: ItemCategory.evKapisi, subtitle: 'Dış Kapı Zili • Çift Yönlü Ses', status: 'Bağlı', lat: 50.1156, lng: 8.6725, rtspOrPhone: 'rtsp://admin:1234@192.168.1.51:554/door', extraInfo: 'Gece Görüşü: Açık | İnterkom Aktif'),
        RegisteredItem(id: '4', name: 'Aile Aracı (Dashcam)', category: ItemCategory.araba, subtitle: 'F-FR 2026 • İzin Yolu Hazır', status: 'Park Halinde', lat: 50.1140, lng: 8.6750, battery: 95, rtspOrPhone: 'rtsp://192.168.43.1:554/live', extraInfo: 'Plaka: F-FR 2026 | Sigorta: Allianz #99812'),
      ];
      await _save();
      setState(() {});
    }
  }

  Future<void> _save() async { await _storage.write(key: 'family_r_items', value: jsonEncode(_items.map((e) => e.toJson()).toList())); for (final i in _items) { await CloudService.syncItem(i); } }

  void _addDialog() {
    final n = TextEditingController(); final s = TextEditingController(); final c = TextEditingController();
    var cat = ItemCategory.kisi;
    showDialog(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      backgroundColor: const Color(0xFF0E2923), title: const Text('Yeni Kayıt Ekle'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<ItemCategory>(initialValue: cat, items: const [
          DropdownMenuItem(value: ItemCategory.kisi, child: Text('ðŸ‘¤ Kişi')),
          DropdownMenuItem(value: ItemCategory.evIci, child: Text('ðŸ  Ev İçi Kamera')),
          DropdownMenuItem(value: ItemCategory.evKapisi, child: Text('ðŸšª Ev Kapısı')),
          DropdownMenuItem(value: ItemCategory.araba, child: Text('ðŸš— Araba / Dashcam')),
        ], onChanged: (v) => setD(() => cat = v!)),
        TextField(controller: n, decoration: const InputDecoration(labelText: 'Adı')),
        TextField(controller: s, decoration: const InputDecoration(labelText: 'Konum / Açıklama')),
        TextField(controller: c, decoration: const InputDecoration(labelText: 'Telefon No veya RTSP Linki')),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
        ElevatedButton(onPressed: () async {
          if (n.text.trim().isEmpty) return;
          setState(() => _items.add(RegisteredItem(id: '${DateTime.now().millisecondsSinceEpoch}', name: n.text.trim(), category: cat, subtitle: s.text.isEmpty ? 'Frankfurt' : s.text, status: 'Hazır', lat: 50.1109, lng: 8.6821, rtspOrPhone: c.text)));
          await _save();
          if (ctx.mounted) Navigator.pop(ctx);
        }, child: const Text('Kaydet')),
      ],
    )));
  }

  IconData _icon(ItemCategory c) => [Icons.person, Icons.home, Icons.door_front_door, Icons.directions_car][c.index];

  @override
  Widget build(BuildContext context) {
    final list = _items.where((i) => _filter == 0 || i.category.index == _filter - 1).toList();
    final tabs = ['Tümü', 'ðŸ‘¤ Kişiler', 'ðŸ  Ev İçi', 'ðŸšª Ev Kapısı', 'ðŸš— Araba'];
    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent, elevation: 0,
        leading: Padding(padding: const EdgeInsets.all(8), child: Image.asset('assets/images/app_logo.png')),
        title: const Text('Kayıtlı Olanlar', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          TextButton.icon(onPressed: _addDialog, icon: const Icon(Icons.add_circle, color: Color(0xFF4ADE80)), label: const Text('Ekle', style: TextStyle(color: Color(0xFF4ADE80), fontWeight: FontWeight.bold))),
          IconButton(icon: const Icon(Icons.settings), onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const GeneralSettingsScreen()))),
        ],
      ),
      child: Column(children: [
        SizedBox(height: 46, child: ListView.builder(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), itemCount: tabs.length, itemBuilder: (_, i) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(label: Text(tabs[i]), selected: _filter == i, selectedColor: const Color(0xFF2AA8A8), labelStyle: TextStyle(color: _filter == i ? Colors.black : Colors.white, fontWeight: FontWeight.bold), onSelected: (_) => setState(() => _filter = i)),
        ))),
        Expanded(child: ListView.builder(padding: const EdgeInsets.all(12), itemCount: list.length, itemBuilder: (_, i) {
          final item = list[i];
          return Padding(padding: const EdgeInsets.only(bottom: 10), child: InkWell(
            onTap: () async { await Navigator.push(context, MaterialPageRoute(builder: (_) => Universal14ControlPanel(item: item, onSave: _save))); setState(() {}); },
            child: glassCard(child: Row(children: [
              CircleAvatar(radius: 25, backgroundColor: const Color(0xFF2AA8A8).withValues(alpha: 0.25), child: Icon(_icon(item.category), color: const Color(0xFF4ADE80), size: 28)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                Text(item.subtitle, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                Text('â— ${item.status} • ðŸ”‹ %${item.battery}', style: const TextStyle(color: Color(0xFF4ADE80), fontSize: 12)),
              ])),
              const Column(children: [Icon(Icons.grid_view_rounded, color: Color(0xFF2AA8A8)), Text('14 Menü', style: TextStyle(fontSize: 11))]),
            ])),
          ));
        })),
      ]),
    );
  }
}

class GeneralSettingsScreen extends StatefulWidget {
  const GeneralSettingsScreen({super.key});
  @override
  State<GeneralSettingsScreen> createState() => _GeneralSettingsScreenState();
}

class _GeneralSettingsScreenState extends State<GeneralSettingsScreen> {
  bool _sos = true, _travel = true, _ghost = false;
  String _gps = '30 Saniye (Dengeli)';
  @override
  Widget build(BuildContext context) {
    return BgScaffold(
      appBar: AppBar(backgroundColor: Colors.transparent, title: const Text('âš™ï¸ Genel Uygulama Ayarları')),
      child: ListView(padding: const EdgeInsets.all(14), children: [
        glassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('1. Aile Grubu & Roller', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80))),
          const Text('Yönetici: +49 170 0000000 • Davet Kodu: FAM-2026-R'),
          const Divider(),
          const Text('2. GPS & Pil Optimizasyonu', style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF4ADE80))),
          DropdownButton<String>(value: _gps, isExpanded: true, items: const [
            DropdownMenuItem(value: '5 Saniye (Canlı Takip)', child: Text('5 Saniye (Canlı Takip)')),
            DropdownMenuItem(value: '30 Saniye (Dengeli)', child: Text('30 Saniye (Dengeli)')),
            DropdownMenuItem(value: '2 Dakika (Tasarruf)', child: Text('2 Dakika (Tasarruf)')),
          ], onChanged: (v) => setState(() => _gps = v!)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('3. Sessiz Modu Delen SOS Alarmı'), value: _sos, onChanged: (v) => setState(() => _sos = v)),
          const ListTile(contentPadding: EdgeInsets.zero, title: Text('4. Kamera & Ağ (RTSP / ONVIF / WireGuard)'), subtitle: Text('Uzaktan erişim tüneli ve donanım hızlandırma aktif')),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('5. İzin & Seyahat Otomasyonu'), value: _travel, onChanged: (v) => setState(() => _travel = v)),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('6. DSGVO Süreli Gizlilik / Mola Modu'), value: _ghost, onChanged: (v) => setState(() => _ghost = v)),
          const ListTile(contentPadding: EdgeInsets.zero, title: Text('7. Çevrimdışı Önbellek & Şifreli Kasa'), subtitle: Text('Flutter Secure Storage Aktif')),
        ])),
      ]),
    );
  }
}