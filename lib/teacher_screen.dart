import 'package:material_ui/material_ui.dart';

/// Öğretmen Bölümü ekranı: sınıf oluşturma, öğrenci yönetimi,
/// kimlik kartı, rapor editörü ve Yazdır (Drucker) butonları.
class TeacherModuleScreen extends StatelessWidget {
  const TeacherModuleScreen({super.key});

  @override
  Widget build(BuildContext context) {
    Widget bigButton({
      required IconData icon,
      required String label,
      required VoidCallback onPressed,
    }) => Padding(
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

    return Scaffold(
      appBar: AppBar(title: const Text('🎓 Öğretmen Bölümü')),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bigButton(icon: Icons.school, label: 'Sınıf Oluştur', onPressed: () {}),
              bigButton(icon: Icons.person_add, label: 'Öğrenci Ekle', onPressed: () {}),
              bigButton(icon: Icons.person_remove, label: 'Öğrenci Sil', onPressed: () {}),
              bigButton(icon: Icons.photo_camera, label: 'Öğrenci Fotoğrafı (Kamera / Galeri)', onPressed: () {}),
              bigButton(icon: Icons.badge, label: 'Öğrenci Kimlik Kartı', onPressed: () {}),
              bigButton(icon: Icons.edit_document, label: 'Rapor Editörü (Kaydet / Farklı Kaydet / Dosya Aktar / Kamera ile Tarama)', onPressed: () {}),
              bigButton(icon: Icons.announcement, label: 'Toplu Duyuru WhatsApp / E-posta / SMS', onPressed: () {}),
              bigButton(icon: Icons.print, label: 'Yazdır (Drucker)', onPressed: () {}),
            ],
          ),
        ),
      ),
    );
  }
}