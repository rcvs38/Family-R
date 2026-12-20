import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'localization.dart';
import 'models.dart';

const MethodChannel _systemChannel = MethodChannel('com.familyr.family_r/system');
const String kFamilyRPackageName = 'com.familyr.family_r';

class FamilyRApp extends StatelessWidget {
  const FamilyRApp({super.key});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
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

class HomeHubScreen extends StatefulWidget {
  const HomeHubScreen({super.key});
  @override
  State<HomeHubScreen> createState() => _HomeHubScreenState();
}

class _HomeHubScreenState extends State<HomeHubScreen> {
  final List<RegisteredItem> _items = [];
  final l = AppLocalizations.of(context);
  int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final list = _items.where((i) => _filter == 0 || i.category.index == _filter - 1).toList();
    final tabs = [
      l.t('home_all'),
      for (final c in ItemCategory.values) l.t('home_cat_' + c.name),
    ];
    return Scaffold(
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
            tooltip: l.t('tooltip_tüm_harita'),
            icon: const Icon(Icons.map, color: Color(0xFF4ADE80)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => FamilyRadarMapScreen(
                  items: _items,
                  onAddItem: _addItemToMap,
                ),
              ),
            ),
          ),
          IconButton(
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
                    const Icon(Icons.lock, color: Colors.redAccent, size: 20),
                    const SizedBox(width: 8),
                    Text(l.t('exit_lock_button'), style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                  ],
                ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addItemToMap,
        icon: const Icon(Icons.add),
        label: Text(l.t('fab_add')),
        backgroundColor: const Color(0xFF2AA8A8),
        foregroundColor: Colors.black,
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: ListView(
          itemCount: list.length,
          itemBuilder: (_, i) {
            final item = list[i];
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Universal14ControlPanel(
                        item: item,
                        onSave: () => setState(() {}),
                        onAddItem: _addItemToMap,
                      ),
                    ),
                  );
                },
                child: glassCard(
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 25,
                        backgroundColor: const Color(0xFF2AA8A8).withValues(alpha: 0.25),
                        child: Icon(_icon(item.category), color: const Color(0xFF4ADE80)),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                            Text(item.subtitle, style: const TextStyle(color: Colors.white70, fontSize: 13)),
                            Text('${item.status} • ${l.t('item_battery', {'battery': '${item.battery}'})}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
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

  void _addItemToMap(RegisteredItem item) {
    // Simplified: add to local list and call onAddItem
    setState(() {
      _items.add(item);
    });
    if (item.category.isRemoteDevice) {
      // Show device management screen
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RemoteDeviceCenterScreen(item: item, onSave: () => setState(() {})),
        ),
      );
    }
  }

  void _showExitDialog() async {
    final l = AppLocalizations.of(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: Text(l.t('exit_dialog_title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(l.t('exit_lock_close_title')),
            Text(l.t('exit_lock_close_sub')),
            Text(l.t('exit_logout_title')),
            Text(l.t('exit_logout_sub')),
            Text(l.t('exit_reset_title')),
            Text(l.t('exit_reset_sub')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.t('generic_cancel'))),
          ElevatedButton(
            onPressed: () async {
              await CloudService.stopRealtime();
              await CloudService.signOut();
              try {
                await FlutterSecureStorage().deleteAll();
              } catch (_) {}
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(builder: (_) => const PhoneLoginScreen()),
                (route) => false,
              );
            },
            child: Text(l.t('exit_logout_title')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l.t('generic_cancel')),
          ),
        ],
      ),
    );
  }
}