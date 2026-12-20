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

/// Version string used throughout the app.
const String kAppVersion = '9.0.0';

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
  final int _filter = 0;

  @override
  Widget build(BuildContext context) {
    final list = _items.where((i) => _filter == 0 || i.category.index == _filter - 1).toList();

    /// Prominent "Öğretmen Bölümü" button shown below the AppBar.
    Widget teacherButton() => ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF2AA8A8),
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
          ),
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => TeacherModuleScreen()),
            );
          },
          icon: const Icon(Icons.school, size: 28),
          label: const Text(
            '🎓 Öğretmen Bölümü',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        );

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Image.asset('assets/images/app_logo.png'),
        title: Text(AppLocalizations.of(context).t('home_title')),
        actions: [
          IconButton(
            tooltip: AppLocalizations.of(context).t('tooltip_share_app'),
            icon: const Icon(Icons.share, color: Color(0xFF4ADE80)),
            onPressed: () => showShareInviteSheet(context),
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).t('tooltip_user_manual'),
            icon: const Icon(Icons.menu_book, color: Color(0xFF2AA8A8)),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const UserManualScreen()),
            ),
          ),
          IconButton(
            tooltip: AppLocalizations.of(context).t('tooltip_general_settings'),
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => GeneralSettingsScreen(items: _items, onAddItem: _addItemToMap),
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: AppLocalizations.of(context).t('tooltip_more'),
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
                    Text(AppLocalizations.of(context).t('tooltip_safety_tools')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'admin',
                child: Row(
                  children: [
                    const Icon(Icons.admin_panel_settings, color: Color(0xFF2AA8A8), size: 20),
                    const SizedBox(width: 8),
                    Text(AppLocalizations.of(context).t('tooltip_admin_center')),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'exit',
                child: Row(
                  children: [
                    const Icon(Icons.lock, color: Colors.redAccent, size: 20),
                    const SizedBox(width: 8),
                    Text(AppLocalizations.of(context).t('exit_lock_button'), style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
          // Teacher module button in AppBar actions
          IconButton(
            tooltip: 'Öğretmen Bölümü',
            icon: const Icon(Icons.school, color: Color(0xFF4ADE80)),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => TeacherModuleScreen()),
              );
            },
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            teacherButton(),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                itemCount: list.length,
                itemBuilder: (context, index) {
                  final item = list[index];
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
                                  Text('${item.status} • ${AppLocalizations.of(context).t('item_battery', {'battery': '${item.battery}'})}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () {},
        icon: const Icon(Icons.add),
        label: Text(AppLocalizations.of(context).t('fab_add')),
        backgroundColor: const Color(0xFF2AA8A8),
        foregroundColor: Colors.black,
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