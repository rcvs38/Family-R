import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'localization.dart';
import 'models.dart';
import 'user_manual.dart';
import 'share_invite.dart';
import 'global_radar.dart';
import 'control_panel.dart';
import 'remote_device_center.dart';
import 'admin_update.dart';
import 'cloud_media.dart';
import 'teacher_screen.dart';
import 'setup_wizard.dart';
import 'auto_gps_discovery.dart';
import 'family_radar_map.dart';
import 'security_shield.dart';

/// Version string used throughout the app.
const String kAppVersion = '9.1.1';

/// Root app widget wrapping MaterialApp.
class FamilyRApp extends StatelessWidget {
  const FamilyRApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Family-R',
      theme: ThemeData.dark().copyWith(
        primaryColor: const Color(0xFF2AA8A8),
        colorScheme: const ColorScheme.dark(primary: Color(0xFF2AA8A8), secondary: Color(0xFF4ADE80)),
      ),
      home: const HomeHubScreen(),
    );
  }
}

/// Main home screen with category items and teacher module access.
class HomeHubScreen extends StatefulWidget {
  const HomeHubScreen({super.key});
  @override
  State<HomeHubScreen> createState() => _HomeHubScreenState();
}

class _HomeHubScreenState extends State<HomeHubScreen> {
  final List<RegisteredItem> _items = [];
  int _selectedCategory = 0;
  String _familyCode = '';

  static const List<String> _categoryTitles = [
    'Tümü',
    'Kişiler',
    'Ev İçi',
    'Ev Kapısı',
    'Araba',
    'Laptop / PC',
    'Cep Telefonu',
  ];

  static const List<ItemCategory?> _categoryMap = [
    null,
    ItemCategory.kisi,
    ItemCategory.evIci,
    ItemCategory.evKapisi,
    ItemCategory.araba,
    ItemCategory.laptopPc,
    ItemCategory.cepTelefonu,
  ];

  bool _seeded = false;

  @override
  void initState() {
    super.initState();
    _loadFamilyCode();
    _seedDefaultItemsIfEmpty();
  }

  Future<void> _loadFamilyCode() async {
    final code = await CloudService.ensureFamilyCode();
    if (mounted) setState(() => _familyCode = code);
  }

  Future<void> _save() async {
    try {
      for (final item in _items) {
        await CloudService.syncItem(item);
      }
      _snack('${_items.length} öğe Supabase ile senkronize edildi.');
    } catch (_) {}
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _seedDefaultItemsIfEmpty() {
    if (_items.isNotEmpty || _seeded) return;
    _seeded = true;
    final l = AppLocalizations.of(context);
    _items.addAll([
      RegisteredItem(
        id: '1',
        name: 'Kişi 1',
        category: ItemCategory.kisi,
        subtitle: 'Aile Üyesi',
        status: 'Çevrimiçi',
        lat: 50.1109,
        lng: 8.6821,
        battery: 87,
      ),
      RegisteredItem(
        id: '2',
        name: l.t('default_ev_ici_camera_name'),
        category: ItemCategory.evIci,
        subtitle: 'Aile İçi Kamera',
        status: 'Çevrimiçi',
        lat: 50.1120,
        lng: 8.6830,
        battery: 100,
      ),
      RegisteredItem(
        id: '3',
        name: 'Ev Kapısı Kamerası',
        category: ItemCategory.evKapisi,
        subtitle: 'Giriş Kapısı',
        status: 'Çevrimiçi',
        lat: 50.1115,
        lng: 8.6815,
        battery: 92,
      ),
      RegisteredItem(
        id: '4',
        name: 'Aile Arabası',
        category: ItemCategory.araba,
        subtitle: 'Dashboard Kamera',
        status: 'Çevrimiçi',
        lat: 50.1110,
        lng: 8.6825,
        battery: 76,
      ),
      RegisteredItem(
        id: '5',
        name: 'Kendi Laptop / PC',
        category: ItemCategory.laptopPc,
        subtitle: 'Ofis Bilgisayarı',
        status: 'Çevrimiçi',
        lat: 50.1105,
        lng: 8.6810,
        battery: 65,
      ),
      RegisteredItem(
        id: '6',
        name: 'Yedek Cep Telefonu',
        category: ItemCategory.cepTelefonu,
        subtitle: 'Yedek Cihaz',
        status: 'Çevrimiçi',
        lat: 50.1108,
        lng: 8.6818,
        battery: 90,
      ),
    ]);
  }

  List<RegisteredItem> get _filteredList {
    final cat = _categoryMap[_selectedCategory];
    return _items.where((i) => cat == null || i.category == cat).toList();
  }

  // _groupCodeChip is unused - removed

  Future<void> _addItemToMap(RegisteredItem item) async {
    setState(() {
      _items.add(item);
    });
    if (item.category.isRemoteDevice) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RemoteDeviceCenterScreen(item: item, onSave: () async { setState(() {}); }),
        ),
      );
    }
  }

  Future<void> _addDialog() async {
    final l = AppLocalizations.of(context);
    final nameCtrl = TextEditingController();
    final descCtrl = TextEditingController();
    final linkCtrl = TextEditingController();
    var selectedCategory = ItemCategory.kisi;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF0E2923),
          title: Text('+ ${l.t('fab_add')}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<ItemCategory>(
                  initialValue: selectedCategory,
                  decoration: const InputDecoration(labelText: 'Kategori', hintText: 'Kategori seçin'),
                  items: const [
                    DropdownMenuItem(value: ItemCategory.kisi, child: Text('Kişi')),
                    DropdownMenuItem(value: ItemCategory.evIci, child: Text('Ev İçi')),
                    DropdownMenuItem(value: ItemCategory.evKapisi, child: Text('Ev Kapısı')),
                    DropdownMenuItem(value: ItemCategory.araba, child: Text('Araba')),
                    DropdownMenuItem(value: ItemCategory.laptopPc, child: Text('Laptop / PC')),
                    DropdownMenuItem(value: ItemCategory.cepTelefonu, child: Text('Cep Telefonu')),
                  ],
                  onChanged: (v) => setDialogState(() => selectedCategory = v!),
                ),
                const SizedBox(height: 8),
                TextField(controller: nameCtrl, autofocus: true, decoration: const InputDecoration(labelText: 'Ad', hintText: 'Cihaz / kişi adı')),
                const SizedBox(height: 8),
                TextField(controller: descCtrl, decoration: const InputDecoration(labelText: 'Açıklama', hintText: 'Açıklama girin')),
                const SizedBox(height: 8),
                TextField(controller: linkCtrl, decoration: const InputDecoration(labelText: 'Kamera RTSP/HTTP Linki veya Tel No', hintText: 'rtsp://... veya tel no')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('İptal')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2AA8A8), foregroundColor: Colors.black),
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Kaydet'),
            ),
          ],
        ),
      ),
    );
    if (result == true && mounted) {
      final item = RegisteredItem(
        id: 'item-${DateTime.now().millisecondsSinceEpoch}',
        name: nameCtrl.text.trim(),
        category: selectedCategory,
        subtitle: descCtrl.text.trim(),
        status: 'Çevrimiçi',
        lat: 50.1109,
        lng: 8.6821,
        battery: 100,
        rtspOrPhone: linkCtrl.text.trim(),
        extraInfo: '',
      );
      setState(() => _items.add(item));
      await _save();
    }
    nameCtrl.dispose();
    descCtrl.dispose();
    linkCtrl.dispose();
  }

  Widget _categoryBar() {
    return SizedBox(
      height: 40,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: _categoryTitles.length,
        itemBuilder: (context, index) {
          final isSelected = index == _selectedCategory;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: ChoiceChip(
              label: Text(_categoryTitles[index], style: TextStyle(fontSize: 12, color: isSelected ? Colors.black : Colors.white70)),
              selected: isSelected,
              selectedColor: const Color(0xFF4ADE80),
              backgroundColor: Colors.transparent,
              onSelected: (v) => setState(() => _selectedCategory = index),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: isSelected ? const Color(0xFF4ADE80) : Colors.white24, width: 1),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _glassButton({required IconData icon, required String label, required VoidCallback onTap}) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: glassCard(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: const Color(0xFF4ADE80), size: 26),
            const SizedBox(height: 6),
            Text(label, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _quickAccessBar() {
    return SizedBox(
      height: 96,
      child: Row(
        children: [
          Expanded(child: _glassButton(icon: Icons.school, label: 'Öğretmen', onTap: () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => TeacherModuleScreen()));
          })),
          const SizedBox(width: 8),
          Expanded(child: _glassButton(icon: Icons.map, label: 'Tüm Harita', onTap: () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => FamilyRadarMapScreen(items: _items, onAddItem: _addItemToMap)));
          })),
          const SizedBox(width: 8),
          Expanded(child: _glassButton(icon: Icons.gps_fixed, label: 'Oto GPS Keşfi', onTap: () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => AutoGpsDiscoveryScreen(items: _items, onAddItem: _addItemToMap)));
          })),
          const SizedBox(width: 8),
          Expanded(child: _glassButton(icon: Icons.settings, label: 'Kurulum Sihirbazı', onTap: () {
            Navigator.push(context, MaterialPageRoute(builder: (_) => const SetupWizard()));
          })),
        ],
      ),
    );
  }

  Widget _itemCard(RegisteredItem item) {
    final isRemote = item.category.isRemoteDevice;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => Universal14ControlPanel(
                item: item,
                onSave: () async { setState(() {}); },
                onAddItem: _addItemToMap,
              ),
            ),
          );
        },
        child: glassCard(
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: const Color(0xFF2AA8A8).withValues(alpha: 0.25),
                child: Icon(_icon(item.category), color: const Color(0xFF4ADE80), size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(item.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold), maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(6)),
                          child: Text(item.status, style: const TextStyle(fontSize: 10, color: Color(0xFF4ADE80), fontWeight: FontWeight.bold)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(item.subtitle, style: const TextStyle(color: Colors.white70, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(AppLocalizations.of(context).t('item_battery', {'battery': '${item.battery}'}), style: const TextStyle(color: Colors.white70, fontSize: 12)),
                  ],
                ),
              ),
              if (isRemote) ...[
                const SizedBox(width: 6),
                const Icon(Icons.phone_android, color: Color(0xFF2AA8A8), size: 16),
              ],
              IconButton(
                tooltip: 'Sil',
                icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                onPressed: () {
                  setState(() {
                    _items.remove(item);
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showExitDialog() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: Text(AppLocalizations.of(context).t('exit_dialog_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(AppLocalizations.of(context).t('exit_lock_close_title')),
            Text(AppLocalizations.of(context).t('exit_lock_close_sub')),
            Text(AppLocalizations.of(context).t('exit_logout_title')),
            Text(AppLocalizations.of(context).t('exit_logout_sub')),
            Text(AppLocalizations.of(context).t('exit_reset_title')),
            Text(AppLocalizations.of(context).t('exit_reset_sub')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppLocalizations.of(context).t('generic_cancel'))),
          ElevatedButton(
            onPressed: () async {
              await CloudService.stopRealtime();
              await CloudService.signOut();
              try {
                await FlutterSecureStorage().deleteAll();
              } catch (_) {}
              if (!mounted) return;
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const PhoneLoginScreen()),
                (route) => false,
              );
            },
            child: Text(AppLocalizations.of(context).t('exit_logout_title')),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(AppLocalizations.of(context).t('generic_cancel'))),
        ],
      ),
    );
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

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final shield = SecurityShieldService.status.value;
    final familyCode = _familyCode;

    return BgScaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Image.asset('assets/images/app_logo.png'),
        title: Text(l.t('home_title')),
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
            tooltip: l.t('tooltip_general_settings'),
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => GeneralSettingsScreen(items: _items, onAddItem: _addItemToMap),
              ),
            ),
          ),
          IconButton(
            tooltip: l.t('exit_lock_button'),
            icon: const Icon(Icons.lock_outline, color: Colors.redAccent),
            onPressed: () => _showExitDialog(),
          ),
          PopupMenuButton<String>(
            tooltip: l.t('tooltip_more'),
            icon: const Icon(Icons.more_horiz),
            onSelected: (value) {
              if (value == 'safety') {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GlobalSafetyToolsScreen(items: _items, onAddItem: _addItemToMap),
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
                child: Row(
                  children: [
                    const Icon(Icons.health_and_safety, color: Color(0xFF4ADE80), size: 20),
                    const SizedBox(width: 8),
                    Text(l.t('tooltip_safety_tools')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'admin',
                child: Row(
                  children: [
                    const Icon(Icons.admin_panel_settings, color: Color(0xFF2AA8A8), size: 20),
                    const SizedBox(width: 8),
                    Text(l.t('tooltip_admin_center')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'exit',
                child: Row(
                  children: [
                    const Icon(Icons.lock_outline, color: Colors.redAccent, size: 20),
                    const SizedBox(width: 8),
                    Text(l.t('exit_lock_button'), style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      child: Column(
        children: [
          // 1. Üst Dil & Durum Şeridi
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                LanguageSelector(showExtraActive: false),
                const Spacer(),
                // Aile Grup Kodu rozeti
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2AA8A8).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFF2AA8A8).withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.group, size: 16, color: Color(0xFF2AA8A8)),
                      const SizedBox(width: 6),
                      Text(familyCode.isEmpty ? '—' : familyCode, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF4ADE80))),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                // Virüs/Güvenlik Kalkanı durumu
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: shield.isSecure ? Colors.green.withValues(alpha: 0.15) : Colors.orangeAccent.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: shield.isSecure ? Colors.green : Colors.orangeAccent),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(shield.isSecure ? Icons.security : Icons.gpp_bad, size: 16, color: shield.isSecure ? Colors.green : Colors.orangeAccent),
                      const SizedBox(width: 6),
                      Text(shield.isSecure ? 'Güvenli' : 'Güvenlik Güncellemesi Gerekli', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          // 2. Kategori Sekmeleri (Yatay Kaydırılabilir)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _categoryBar(),
          ),
          const SizedBox(height: 10),
          // 3. Hızlı Erişim Araç Çubuğu
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _quickAccessBar(),
          ),
          const SizedBox(height: 10),
          // 4. Ana Kayıtlı Öğeler Listesi
          Expanded(
            child: _filteredList.isEmpty && !_seeded
                ? const Center(child: CircularProgressIndicator(color: Color(0xFF4ADE80)))
                : ListView.builder(
                    itemCount: _filteredList.length,
                    itemBuilder: (context, index) {
                      final item = _filteredList[index];
                      return _itemCard(item);
                    },
                  ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addDialog,
        icon: const Icon(Icons.add),
        label: Text(l.t('fab_add')),
        backgroundColor: const Color(0xFF2AA8A8),
        foregroundColor: Colors.black,
      ),
    );
  }

}

/// Stub widget for general settings screen (referenced from HomeHubScreen).
class GeneralSettingsScreen extends StatelessWidget {
  final List<RegisteredItem> items;
  final void Function(RegisteredItem) onAddItem;
  const GeneralSettingsScreen({required this.items, required this.onAddItem, super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Genel Ayarlar')),
      body: const Center(child: Text('Genel Ayarlar ekranı - henüz implementasyon devam ediyor')),
    );
  }
}

/// Stub widget for phone login screen (referenced from exit dialog).
class PhoneLoginScreen extends StatelessWidget {
  const PhoneLoginScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Telefon Girişi')),
      body: const Center(child: Text('Telefon girişi ekranı - henüz implementasyon devam ediyor')),
    );
  }
}

/// ------------------------------------------------------------------
// Main entry point
// ------------------------------------------------------------------

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await CloudService.init();
  runApp(const FamilyRApp());
}
