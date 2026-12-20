import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'cloud_media.dart';

class TeacherModule {
  final FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _pinKey = 'family_r_teacher_pin';
  static const String _defaultPin = '1001';

  /// New personal/teacher card fields that are stored in the teacher profile.
  static const List<String> kNewProfileFields = const [
    'Doğum Tarihi',
    'Uyrukluk',
    'Engelli Durumu',
    'Fiziksel Ölçümler',
    'Sağlık Sigortası',
    'Konuşulan Diller',
  ];

  Future<String> _getStoredPin() async {
    try {
      final stored = await _storage.read(key: _pinKey);
      if (stored != null && stored.trim().isNotEmpty) return stored.trim();
    } catch (_) {}
    return _defaultPin;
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
    await setTeacherPin(_defaultPin);
  }

  Future<void> unlockTeacher() async {
    await _storage.delete(key: _pinKey);
  }

  Future<void> saveTeacherProfile(Map<String, String> profile) async {
    await CloudService.saveIdentitySecure('teacher_profile', profile);
  }
}