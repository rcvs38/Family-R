import 'package:material_ui/material_ui.dart';

import 'teacher_module.dart';

/// Öğretmen Bölümü ekranı: sınıf oluşturma, öğrenci yönetimi,
/// kimlik kartı, rapor editörü ve Yazdır (Drucker) butonları.
class TeacherModuleScreen extends StatefulWidget {
  const TeacherModuleScreen({super.key});

  @override
  State<TeacherModuleScreen> createState() => _TeacherModuleScreenState();
}

class _TeacherModuleScreenState extends State<TeacherModuleScreen> {
  final TeacherModule _mod = TeacherModule();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _setupPin();
  }

  Future<void> _setupPin() async {
    // İlk girişte varsayılan 1001 PIN belirle (eğer henüz yoksa)
    try {
      await _mod.setTeacherPin(TeacherModule.kDefaultPin);
    } catch (_) {}
    if (mounted) setState(() => _loading = false);
  }

  Widget bigButton({required IconData icon, required String label, required VoidCallback onPressed}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2AA8A8),
              foregroundColor: Colors.black,
              padding: const EdgeInsets.symmetric(vertical: 12),
            ),
            onPressed: onPressed,
            icon: Icon(icon),
            label: Text(label, style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ),
      );

  void _snack(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  // ------------------------------------------------------------------
  // Sınıf Oluştur
  // ------------------------------------------------------------------
  Future<void> _createClassDialog() async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Sınıf Oluştur'),
        content: TextField(controller: ctrl, autofocus: true, decoration: const InputDecoration(labelText: 'Sınıf adı')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Oluştur')),
        ],
      ),
    );
    if (result != null && result.isNotEmpty && mounted) {
      TeacherModule.createClass();
      _snack('Sınıf oluşturuldu: $result');
    }
  }

  // ------------------------------------------------------------------
  // Öğrenci Ekle
  // ------------------------------------------------------------------
  Future<void> _addStudentDialog() async {
    final idCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Öğrenci Ekle'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: idCtrl, decoration: const InputDecoration(labelText: 'Öğrenci ID')),
            const SizedBox(height: 6),
            TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Ad Soyad')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('İptal')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Ekle')),
        ],
      ),
    );
    if (result == true && mounted) {
      await _mod.addStudent(id: idCtrl.text.trim(), name: nameCtrl.text.trim());
      _snack('Öğrenci eklendi: ${nameCtrl.text.trim()}');
    }
  }

  // ------------------------------------------------------------------
  // Öğrenci Sil
  // ------------------------------------------------------------------
  Future<void> _removeStudentDialog() async {
    final students = await _mod.listStudents();
    if (students.isEmpty) {
      if (mounted) _snack('Öğrenci yok.');
      return;
    }
    String? selId;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Öğrenci Sil'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in students)
                ListTile(
                  title: Text(s['name'] ?? ''),
                  subtitle: Text('ID: ${s['id'] ?? ''}'),
                  onTap: () {
                    selId = s['id']?.toString();
                    Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal'))],
      ),
    );
    if (selId == null || !mounted) return;
    await _mod.removeStudent(selId!);
    _snack('Öğrenci silindi');
  }

  // ------------------------------------------------------------------
  // Öğrenci Fotoğrafı
  // ------------------------------------------------------------------
  Future<void> _studentPhotoDialog() async {
    final students = await _mod.listStudents();
    if (students.isEmpty) {
      if (mounted) _snack('Öğrenci yok.');
      return;
    }
    String? selId;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Öğrenci Seç'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in students)
                ListTile(
                  title: Text(s['name'] ?? ''),
                  subtitle: Text('ID: ${s['id'] ?? ''}'),
                  onTap: () {
                    selId = s['id']?.toString();
                    Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal'))],
      ),
    );
    if (selId == null || !mounted) return;
    await _mod.addStudentPhoto(studentId: selId!);
    _snack('Fotoğraf eklendi');
  }

  // ------------------------------------------------------------------
  // Öğrenci Kimlik Kartı
  // ------------------------------------------------------------------
  Future<void> _studentCardDialog() async {
    final students = await _mod.listStudents();
    if (students.isEmpty) {
      if (mounted) _snack('Öğrenci yok.');
      return;
    }
    Map<String, dynamic>? sel;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Kimlik Kartı'),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final s in students)
                ListTile(
                  title: Text(s['name'] ?? ''),
                  subtitle: Text('ID: ${s['id'] ?? ''}'),
                  onTap: () {
                    sel = s;
                    Navigator.pop(ctx);
                  },
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal'))],
      ),
    );
    if (sel == null || !mounted) return;
    final id = sel?['id']?.toString() ?? '';
    final card = await _mod.loadStudentCard(id) ?? <String, String>{};
    final text = card.entries.map((e) => '${e.key}: ${e.value}').join('\n');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: Text('Kimlik Kartı $id'),
        content: SingleChildScrollView(child: Text(text)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Kapat')),
          ElevatedButton(
            onPressed: () => _mod.printStudentCard(id),
            child: const Text('Yazdır'),
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // Rapor Editörü
  // ------------------------------------------------------------------
  Future<void> _reportEditorDialog() async {
    final ctrl = TextEditingController();
    await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Rapor Editörü'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: double.maxFinite,
              height: 150,
              child: TextField(controller: ctrl, maxLines: 5, decoration: const InputDecoration(labelText: 'Rapor')),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                ElevatedButton.icon(onPressed: () => Navigator.pop(ctx, 'kaydet'), icon: const Icon(Icons.save), label: const Text('Kaydet')),
                ElevatedButton.icon(onPressed: () => Navigator.pop(ctx, 'farkli_kaydet'), icon: const Icon(Icons.save_alt), label: const Text('Farklı Kaydet')),
                ElevatedButton.icon(onPressed: () => Navigator.pop(ctx, 'aktar'), icon: const Icon(Icons.send), label: const Text('Dosya Aktar')),
                ElevatedButton.icon(onPressed: () => Navigator.pop(ctx, 'tarama'), icon: const Icon(Icons.camera_alt), label: const Text('Kamera ile Tarama')),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, 'kaydet'), child: const Text('Tamam')),
        ],
      ),
    );
    if (!mounted) return;
    await _mod.saveReport(ctrl.text);
    _snack('Rapor kaydedildi.');
  }

  // ------------------------------------------------------------------
  // Toplu Duyuru
  // ------------------------------------------------------------------
  Future<void> _bulkAnnouncementDialog() async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Toplu Duyuru'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: ctrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Mesaj')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Gönder')),
        ],
      ),
    );
    if (result != null && result.isNotEmpty && mounted) {
      await _mod.sendBulkAnnouncement(message: result);
      _snack('Duyuru gönderildi.');
    }
  }

  // ------------------------------------------------------------------
  // Yazdır (Drucker)
  // ------------------------------------------------------------------
  Future<void> _printDialog() async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E2923),
        title: const Text('Yazdır'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: double.maxFinite,
              height: 150,
              child: TextField(controller: ctrl, maxLines: 5, decoration: const InputDecoration(labelText: 'İçerik')),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('İptal')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Yazdır')),
        ],
      ),
    );
    if (result != null && result.isNotEmpty && mounted) {
      await _mod.printReport(result);
      _snack('Yazdırma işlemi başlatıldı.');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        body: Center(child: CircularProgressIndicator(color: Color(0xFF4ADE80))),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('🎓 Öğretmen Bölümü')),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bigButton(icon: Icons.school, label: 'Sınıf Oluştur', onPressed: _createClassDialog),
              bigButton(icon: Icons.person_add, label: 'Öğrenci Ekle', onPressed: _addStudentDialog),
              bigButton(icon: Icons.person_remove, label: 'Öğrenci Sil', onPressed: _removeStudentDialog),
              bigButton(icon: Icons.photo_camera, label: 'Öğrenci Fotoğrafı (Kamera / Galeri)', onPressed: _studentPhotoDialog),
              bigButton(icon: Icons.badge, label: 'Öğrenci Kimlik Kartı', onPressed: _studentCardDialog),
              bigButton(
                icon: Icons.edit_document,
                label: 'Rapor Editörü (Kaydet / Farklı Kaydet / Dosya Aktar / Kamera ile Tarama)',
                onPressed: _reportEditorDialog,
              ),
              bigButton(icon: Icons.announcement, label: 'Toplu Duyuru WhatsApp / E-posta / SMS', onPressed: _bulkAnnouncementDialog),
              bigButton(icon: Icons.print, label: 'Yazdır (Drucker)', onPressed: _printDialog),
            ],
          ),
        ),
      ),
    );
  }
}