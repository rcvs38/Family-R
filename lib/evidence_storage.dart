import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Result of saving evidence both to the public Downloads folder and to the
/// app's private document storage (used for in-app previews).
class SavedEvidence {
  final String downloadPath;
  final String appPath;

  const SavedEvidence({required this.downloadPath, required this.appPath});
}

/// Saves photos, scanned documents, snapshots and PDF reports into
/// `/storage/emulated/0/Download/Family-R/` (visible in the file manager)
/// together with an in-app private copy for reliable previews.
class EvidenceStorage {
  static const String downloadFolderName = 'Family-R';
  static const String androidDownloadDir =
      '/storage/emulated/0/Download/$downloadFolderName';
  static const MethodChannel _channel =
      MethodChannel('com.familyr.family_r/storage');

  static String _mimeFor(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.txt')) return 'text/plain';
    if (lower.endsWith('.json')) return 'application/json';
    return 'application/octet-stream';
  }

  static String sanitizeFileName(String fileName) {
    final cleaned = fileName.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'familyr_${DateTime.now().millisecondsSinceEpoch}' : cleaned;
  }

  static Future<String> _saveAppCopy(Uint8List bytes, String fileName) async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final outDir = Directory('${dir.path}/Family-R');
      if (!await outDir.exists()) await outDir.create(recursive: true);
      final file = File('${outDir.path}/${sanitizeFileName(fileName)}');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return '';
    }
  }

  static Future<String> saveToDownloads(
    Uint8List bytes,
    String fileName, {
    String? mimeType,
  }) async {
    final safeName = sanitizeFileName(fileName);
    final mime = mimeType ?? _mimeFor(safeName);

    // Android 10+ MediaStore insert: creates the file inside
    // Download/Family-R without needing legacy storage permissions.
    try {
      final result = await _channel.invokeMethod<String>('saveToDownloads', {
        'fileName': safeName,
        'bytes': bytes,
        'mimeType': mime,
      });
      if (result != null && result.trim().isNotEmpty) {
        return result;
      }
    } catch (_) {}

    // Legacy Android (<= 9) or direct fallback.
    try {
      final dir = Directory(androidDownloadDir);
      if (!await dir.exists()) await dir.create(recursive: true);
      final file = File('${dir.path}/$safeName');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {}

    // Last resort: app private storage.
    return _saveAppCopy(bytes, safeName);
  }

  static Future<SavedEvidence> saveBoth(
    Uint8List bytes,
    String fileName, {
    String? mimeType,
  }) async {
    final safeName = sanitizeFileName(fileName);
    final downloadPath =
        await saveToDownloads(bytes, safeName, mimeType: mimeType);
    final appPath = await _saveAppCopy(bytes, safeName);
    return SavedEvidence(
      downloadPath: downloadPath,
      appPath: appPath.isNotEmpty ? appPath : downloadPath,
    );
  }

  static Future<SavedEvidence> saveFile(
    File source,
    String fileName, {
    String? mimeType,
  }) async {
    final bytes = await source.readAsBytes();
    return saveBoth(bytes, fileName, mimeType: mimeType);
  }
}
