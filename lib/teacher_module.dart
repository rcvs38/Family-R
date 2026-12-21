import 'dart:io';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'cloud_media.dart';
import 'printer_service.dart';

/// Teacher Module core engine: class creation, student CRUD,
/// comprehensive student identity cards, report editor, bulk announcements
/// and printing (Yazdır / Drucker).
class TeacherModule {
  static const String _pinKey = 'family_r_teacher_pin';
  static const String defaultPin = '1001';

  /// The default teacher PIN (1001). Public constant for external access.
  static String get kDefaultPin => defaultPin;

  final FlutterSecureStorage _storage = FlutterSecureStorage();

  /// New personal/teacher card fields that are stored in the teacher profile.
  static const List<String> kNewProfileFields = [
    'Doğum Tarihi',
    'Uyrukluk',
    'Engelli Durumu',
    'Fiziksel Ölçümler',
    'Sağlık Sigortası',
    'Konuşulan Diller',
  ];

  /// Student identity-card / comprehensive info fields.
  static const List<String> kStudentCardFields = [
    'Doğum Tarihi',
    'Uyruk',
    'Engelli Durumu',
    'Fiziksel Ölçümler',
    'Sağlık Sigortası',
    'Anne Telefonu',
    'Baba Telefonu',
    'Doktor Telefonu',
  ];

  Future<String> _getStoredPin() async {
    try {
      final stored = await _storage.read(key: _pinKey);
      if (stored != null && stored.trim().isNotEmpty) return stored.trim();
    } catch (_) {}
    return defaultPin;
  }

  Future<bool> verifyTeacherPin(String pin) async {
    final stored = await _getStoredPin();
    return pin.trim() == stored;
  }

  Future<void> setTeacherPin(String pin) async {
    await _storage.write(key: _pinKey, value: pin.trim());
  }

  Future<void> changeTeacherPin(String oldPin, String newPin) async {
    if (!(await verifyTeacherPin(oldPin))) return;
    await setTeacherPin(newPin);
  }

  Future<void> lockTeacher() async {
    await setTeacherPin(defaultPin);
  }

  Future<void> unlockTeacher() async {
    await _storage.delete(key: _pinKey);
  }

  Future<void> saveTeacherProfile(Map<String, String> profile) async {
    await CloudService.saveIdentitySecure('teacher_profile', profile);
  }

  // ------------------------------------------------------------------
  // Class management
  // ------------------------------------------------------------------

  /// Creates a new empty class.
  static TeacherModule createClass() => TeacherModule();

  static const List<String> _defaultClasses = ['A Sınıf', 'B Sınıf', 'C Sınıf'];

  /// Returns a list of example class names for a new teacher.
  static List<String> exampleClasses() => List<String>.from(_defaultClasses);

  // ------------------------------------------------------------------
  // Student CRUD
  // ------------------------------------------------------------------

  static const String _studentsKey = 'family_r_teacher_students';

  /// Adds a student to the class.
  Future<void> addStudent({
    required String id,
    required String name,
    String category = 'Öğrenci',
    String subtitle = 'Öğrenci',
    String status = 'Aktif',
    double lat = 50.1109,
    double lng = 8.6821,
    int battery = 100,
    String extraInfo = '',
  }) async {
    // Stored as a JSON-encoded student record.
    final student = <String, dynamic>{
      'id': id,
      'name': name,
      'category': category,
      'subtitle': subtitle,
      'status': status,
      'lat': lat,
      'lng': lng,
      'battery': battery,
      'extraInfo': extraInfo,
    };
    try {
      final raw = await _storage.read(key: _studentsKey);
      final list = <Map<String, dynamic>>[];
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          list.addAll(decoded.cast<Map<String, dynamic>>());
        }
      }
      list.add(student);
      await _storage.write(key: _studentsKey, value: jsonEncode(list));
    } catch (_) {}
  }

  /// Removes a student by id.
  Future<void> removeStudent(String id) async {
    try {
      final raw = await _storage.read(key: _studentsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      final filtered = decoded.cast<Map<String, dynamic>>().where((e) => e['id'].toString() != id).toList();
      await _storage.write(key: _studentsKey, value: jsonEncode(filtered));
    } catch (_) {}
  }

  /// Lists all registered students.
  Future<List<Map<String, dynamic>>> listStudents() async {
    try {
      final raw = await _storage.read(key: _studentsKey);
      if (raw == null || raw.isEmpty) return const <Map<String, dynamic>>[];
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.cast<Map<String, dynamic>>();
    } catch (_) {}
    return const <Map<String, dynamic>>[];
  }

  // ------------------------------------------------------------------
  // Student photo
  // ------------------------------------------------------------------

  /// Captures / picks a photo for [studentId] using the device camera or gallery.
  Future<File?> addStudentPhoto({required String studentId, bool useCamera = true}) async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: useCamera ? ImageSource.camera : ImageSource.gallery,
      );
      if (picked == null) return null;
      final file = File(picked.path);
      final dir = await getApplicationDocumentsDirectory();
      final target = File('${dir.path}/teacher_photo_${studentId}_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await file.copy(target.path);
      return target;
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------
  // Student identity card (comprehensive student info)
  // ------------------------------------------------------------------

  /// Saves a comprehensive student identity card under [studentId].
  Future<void> saveStudentCard(String studentId, Map<String, String> card) async {
    await CloudService.saveIdentitySecure('teacher_student_$studentId', card);
  }

  /// Loads the stored identity card for [studentId].
  Future<Map<String, String>?> loadStudentCard(String studentId) async {
    try {
      final raw = await _storage.read(key: 'family_r_identity_teacher_student_$studentId');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return null;
    }
  }

  // ------------------------------------------------------------------
  // Teacher report editor: Kaydet / Farklı Kaydet / Dosya Aktar / Kamera ile Tarama
  // ------------------------------------------------------------------

  /// Saves report text locally (Kaydet).
  Future<void> saveReport(String text) async {
    await CloudService.saveIdentitySecure('teacher_report', {'report': text, 'saved_at': DateTime.now().toIso8601String()});
  }

  /// Saves report under a different name / new file (Farklı Kaydet).
  Future<void> saveReportDifferent(String text, String fileName) async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$fileName.txt');
    await file.writeAsString(text);
    await CloudService.saveIdentitySecure('teacher_report_$fileName', {'report': text, 'saved_at': DateTime.now().toIso8601String()});
  }

  /// Exports / transfers report text to a file on disk (Dosya Aktar).
  Future<File?> exportReport(String text, {String fileName = 'rapor.txt'}) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(text);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// Opens / scans with camera (placeholder for Kamera ile Tarama).
  Future<void> scanCamera() async {
    try {
      final picker = ImagePicker();
      await picker.pickImage(source: ImageSource.camera);
    } catch (_) {}
  }

  // ------------------------------------------------------------------
  // Bulk announcements: WhatsApp / E-posta / SMS
  // ------------------------------------------------------------------

  /// Sends a bulk announcement via WhatsApp / E-mail / SMS using the system
  /// share sheet (toplu duyuru).
  Future<void> sendBulkAnnouncement({
    required String message,
    List<String> recipients = const [],
  }) async {
    final payload = recipients.isNotEmpty ? '$message\n\nAlıcılar: ${recipients.join(', ')}' : message;
    try {
      await SharePlus.instance.share(
        ShareParams(text: payload, subject: 'Family-R Öğretmen Duyurusu', title: 'Family-R'),
      );
    } catch (_) {}
  }

  // ------------------------------------------------------------------
  // Print report / student card (Yazdır / Drucker)
  // ------------------------------------------------------------------

  /// Sends report text to the system printer (Yazdır / Drucker).
  Future<bool> printReport(String text, {String documentName = 'Öğretmen Raporu'}) async {
    return await PrinterService.printText(text, documentName: documentName);
  }

  /// Prints a student identity card.
  Future<bool> printStudentCard(String studentId) async {
    final card = await loadStudentCard(studentId) ?? <String, String>{};
    final text = card.entries.map((e) => '${e.key}: ${e.value}').join('\n');
    return await PrinterService.printText(text, documentName: 'Öğrenci Kartı $studentId');
  }
}