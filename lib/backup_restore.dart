import 'dart:convert';
import 'dart:io';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'cloud_media.dart';
import 'evidence_storage.dart';
import 'share_invite.dart';

class BackupResult {
  final bool success;
  final String message;
  final String path;
  final int count;

  const BackupResult({
    required this.success,
    required this.message,
    this.path = '',
    this.count = 0,
  });
}

/// Encrypted full backup & restore.
///
/// Creates a single `.familyr.json` file in
/// `/storage/emulated/0/Download/Family-R/` containing every ID card,
/// camera link, family code and app setting (FlutterSecureStorage keys),
/// encrypted with AES-256-CBC. The latest backup can be restored with one tap.
class BackupRestoreService {
  static const FlutterSecureStorage _storage = FlutterSecureStorage();
  static const String _backupKeyStorage = 'family_r_backup_key';
  static const String _format = 'familyr-encrypted-backup';
  static const int _formatVersion = 1;
  // Fixed 32-byte application key (AES-256) so backups remain restorable even
  // after a reinstall. Each file still uses a random IV.
  static const String _appKey = 'FamilyR-Backup-AES256-Key-2026!!';

  static enc.Encrypter _encrypter() =>
      enc.Encrypter(enc.AES(enc.Key.fromUtf8(_appKey), mode: enc.AESMode.cbc));

  static Future<Directory> _appBackupDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/Family-R');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<String> _currentFamilyCode() async {
    try {
      final code = await resolveFamilyCode();
      if (code.trim().isNotEmpty) return code.trim();
    } catch (_) {}
    try {
      return (await _storage.read(key: 'family_r_family_code')) ?? '';
    } catch (_) {}
    return '';
  }

  static Future<BackupResult> createBackup() async {
    try {
      Map<String, String> keys = {};
      try {
        keys = Map<String, String>.from(await _storage.readAll());
      } catch (_) {
        keys = {};
      }
      keys.remove(_backupKeyStorage);
      final familyCode = await _currentFamilyCode();
      if (familyCode.isNotEmpty) {
        keys['family_r_family_code'] = familyCode;
      }
      final payload = <String, dynamic>{
        'createdAt': DateTime.now().toIso8601String(),
        'appVersion': '8.0.0',
        'familyCode': familyCode,
        'keys': keys,
      };
      final plain = jsonEncode(payload);
      final iv = enc.IV.fromSecureRandom(16);
      final encrypted = _encrypter().encrypt(plain, iv: iv);
      final envelope = jsonEncode(<String, dynamic>{
        'format': _format,
        'version': _formatVersion,
        'encrypted': true,
        'algorithm': 'AES-256-CBC',
        'createdAt': DateTime.now().toIso8601String(),
        'iv': iv.base64,
        'data': encrypted.base64,
      });
      final fileName =
          'familyr_backup_${DateTime.now().millisecondsSinceEpoch}.familyr.json';
      final bytes = utf8.encode(envelope);
      // Keep an in-app copy for reliable one-tap restore.
      try {
        final dir = await _appBackupDir();
        await File('${dir.path}/$fileName').writeAsBytes(bytes, flush: true);
      } catch (_) {}
      final savedPath = await EvidenceStorage.saveToDownloads(
        bytes,
        fileName,
        mimeType: 'application/json',
      );
      int itemCount = 0;
      try {
        final rawItems = keys['family_r_items'];
        if (rawItems != null && rawItems.trim().isNotEmpty) {
          final decoded = jsonDecode(rawItems);
          if (decoded is List) itemCount = decoded.length;
        }
      } catch (_) {}
      return BackupResult(
        success: true,
        message: 'Şifreli yedek kaydedildi: $savedPath',
        path: savedPath,
        count: itemCount,
      );
    } catch (_) {
      return const BackupResult(
        success: false,
        message: 'Yedekleme işlemi başarısız oldu.',
      );
    }
  }

  static Future<File?> _findLatestBackupFile() async {
    final candidates = <File>[];
    try {
      final dir = await _appBackupDir();
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.familyr.json')) {
          candidates.add(entity);
        }
      }
    } catch (_) {}
    // Fallback: public Download folder (readable on most devices / older Android).
    try {
      final pub = Directory(EvidenceStorage.androidDownloadDir);
      if (await pub.exists()) {
        await for (final entity in pub.list()) {
          if (entity is File && entity.path.endsWith('.familyr.json')) {
            candidates.add(entity);
          }
        }
      }
    } catch (_) {}
    if (candidates.isEmpty) return null;
    candidates.sort(
      (a, b) => b.statSync().modified.compareTo(a.statSync().modified),
    );
    return candidates.first;
  }

  static Future<BackupResult> restoreLatest() async {
    try {
      final file = await _findLatestBackupFile();
      if (file == null) {
        return const BackupResult(
          success: false,
          message: 'Geri yüklenecek geçerli bir yedek bulunamadı.',
        );
      }
      final raw = await file.readAsString();
      return await restoreFromRaw(raw);
    } catch (_) {
      return const BackupResult(
        success: false,
        message: 'Geri yüklenecek geçerli bir yedek bulunamadı.',
      );
    }
  }

  static Future<BackupResult> restoreFromRaw(String raw) async {
    try {
      final envelope = jsonDecode(raw);
      if (envelope is! Map) throw const FormatException('Invalid envelope');
      if (envelope['format'] != _format) {
        throw const FormatException('Invalid backup format');
      }
      final iv = enc.IV.fromBase64(envelope['iv'].toString());
      final encryptedData = enc.Encrypted.fromBase64(envelope['data'].toString());
      final plain = _encrypter().decrypt(encryptedData, iv: iv);
      final decoded = jsonDecode(plain);
      if (decoded is! Map) throw const FormatException('Invalid payload');
      final rawKeys = decoded['keys'];
      if (rawKeys is! Map) throw const FormatException('Missing keys');
      final restored = <String, String>{};
      for (final entry in rawKeys.entries) {
        restored[entry.key.toString()] = entry.value.toString();
      }
      final familyCode = (decoded['familyCode'] ?? '').toString().trim();
      if (familyCode.isNotEmpty) {
        restored['family_r_family_code'] = familyCode;
      }
      // Replace current secure storage content with the backup content.
      try {
        final existing = await _storage.readAll();
        for (final key in existing.keys) {
          if (key == _backupKeyStorage) continue;
          try {
            await _storage.delete(key: key);
          } catch (_) {}
        }
      } catch (_) {}
      for (final entry in restored.entries) {
        try {
          await _storage.write(key: entry.key, value: entry.value);
        } catch (_) {}
      }
      if (familyCode.isNotEmpty) {
        await CloudService.applyRestoredFamilyCode(familyCode);
      }
      int itemCount = restored.length;
      try {
        final rawItems = restored['family_r_items'];
        if (rawItems != null && rawItems.trim().isNotEmpty) {
          final items = jsonDecode(rawItems);
          if (items is List) itemCount = items.length;
        }
      } catch (_) {}
      return BackupResult(
        success: true,
        message: 'Yedek geri yüklendi ($itemCount kayıt).',
        count: itemCount,
      );
    } catch (_) {
      return const BackupResult(
        success: false,
        message: 'Geri yüklenecek geçerli bir yedek bulunamadı.',
      );
    }
  }
}
