import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:google_mlkit_object_detection/google_mlkit_object_detection.dart';
import 'package:material_ui/material_ui.dart';

import 'cloud_media.dart';
import 'evidence_storage.dart';
import 'models.dart';

/// Result of an on-device AI object detection pass.
class AiGuardResult {
  final bool detected;
  final bool person;
  final bool vehicle;
  final List<String> labels;

  const AiGuardResult({
    required this.detected,
    required this.person,
    required this.vehicle,
    required this.labels,
  });
}

/// On-device human & vehicle detection using Google ML Kit Object Detection.
/// Only reports a detection when a "Person" or "Vehicle/Car" style label is
/// found; everything else is ignored.
class AiGuardService {
  ObjectDetector? _detector;

  static const List<String> _personWords = [
    'person',
    'human',
    'people',
    'man',
    'woman',
    'boy',
    'girl',
    'child',
    'insan',
    'kişi',
    'kisi',
  ];

  static const List<String> _vehicleWords = [
    'car',
    'vehicle',
    'truck',
    'bus',
    'van',
    'taxi',
    'motorcycle',
    'motorbike',
    'bicycle',
    'bike',
    'train',
    'araç',
    'arac',
    'araba',
  ];

  ObjectDetector _ensureDetector() {
    _detector ??= ObjectDetector(
      options: ObjectDetectorOptions(
        mode: DetectionMode.single,
        classifyObjects: true,
        multipleObjects: true,
      ),
    );
    return _detector!;
  }

  Future<AiGuardResult> analyze(String imagePath) async {
    final detector = _ensureDetector();
    final objects = await detector.processImage(InputImage.fromFilePath(imagePath));
    var person = false;
    var vehicle = false;
    final found = <String>{};
    for (final object in objects) {
      for (final label in object.labels) {
        if (label.confidence < 0.4) continue;
        final text = label.text.trim().toLowerCase();
        if (text.isEmpty) continue;
        final isPerson = _personWords.any((w) => text == w || text.contains(w));
        final isVehicle = _vehicleWords.any((w) => text == w || text.contains(w));
        if (isPerson) {
          person = true;
          found.add(label.text.trim());
        } else if (isVehicle) {
          vehicle = true;
          found.add(label.text.trim());
        }
      }
    }
    return AiGuardResult(
      detected: person || vehicle,
      person: person,
      vehicle: vehicle,
      labels: found.toList(),
    );
  }

  Future<void> dispose() async {
    try {
      await _detector?.close();
    } catch (_) {}
    _detector = null;
  }
}

/// Real phone camera view (front / back) with live preview, instant photo
/// capture and an AI guard mode that detects humans / vehicles on-device and
/// sends an alert with an evidence photo to the family group.
class PhoneCameraLiveView extends StatefulWidget {
  final RegisteredItem? item;
  final Future<void> Function()? onSave;

  const PhoneCameraLiveView({super.key, this.item, this.onSave});

  @override
  State<PhoneCameraLiveView> createState() => _PhoneCameraLiveViewState();
}

class _PhoneCameraLiveViewState extends State<PhoneCameraLiveView> {
  final AiGuardService _ai = AiGuardService();
  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  int _cameraIndex = 0;
  bool _initializing = true;
  bool _capturing = false;
  bool _analyzing = false;
  bool _guardEnabled = false;
  String? _error;
  String _status = '';
  Timer? _guardTimer;
  DateTime _lastAlert = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    _guardEnabled = widget.item?.guardMode ?? false;
    _initCamera();
    if (_guardEnabled) _startGuardTimer();
  }

  @override
  void dispose() {
    _guardTimer?.cancel();
    final controller = _controller;
    _controller = null;
    controller?.dispose();
    unawaited(_ai.dispose());
    super.dispose();
  }

  Future<void> _initCamera({int? index}) async {
    if (mounted) {
      setState(() {
        _initializing = true;
        _error = null;
      });
    }
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _initializing = false;
            _error = 'Bu cihazda kullanılabilir bir kamera bulunamadı.';
          });
        }
        return;
      }
      if (index != null) {
        _cameraIndex = index.clamp(0, _cameras.length - 1);
      } else {
        // Prefer the back camera on first open.
        final back = _cameras.indexWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
        );
        _cameraIndex = back >= 0 ? back : 0;
      }
      final previous = _controller;
      _controller = null;
      try {
        await previous?.dispose();
      } catch (_) {}
      final controller = CameraController(
        _cameras[_cameraIndex],
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
        _error = null;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'Kamera açılamadı: $e';
        });
      }
    }
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2) return;
    final current = _cameras[_cameraIndex].lensDirection;
    final target = current == CameraLensDirection.front
        ? CameraLensDirection.back
        : CameraLensDirection.front;
    var nextIndex = _cameras.indexWhere((c) => c.lensDirection == target);
    if (nextIndex < 0) nextIndex = (_cameraIndex + 1) % _cameras.length;
    await _initCamera(index: nextIndex);
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _capturePhoto() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) {
      return;
    }
    setState(() => _capturing = true);
    String? tempPath;
    try {
      final picture = await controller.takePicture();
      tempPath = picture.path;
      final bytes = await File(picture.path).readAsBytes();
      final saved = await EvidenceStorage.saveBoth(
        bytes,
        '${widget.item?.id ?? 'kamera'}_foto_${DateTime.now().millisecondsSinceEpoch}.jpg',
        mimeType: 'image/jpeg',
      );
      final item = widget.item;
      if (item != null) {
        setExtraInfoValue(item, 'Son Fotoğraf', saved.downloadPath);
        setExtraInfoValue(item, 'Kanıt Fotoğrafı', saved.downloadPath);
        try {
          await widget.onSave?.call();
        } catch (_) {}
      }
      _snack('Fotoğraf çekildi: ${saved.downloadPath}');
    } catch (e) {
      _snack('Fotoğraf çekilemedi: $e');
    } finally {
      if (tempPath != null) {
        try {
          await File(tempPath).delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _capturing = false);
    }
  }

  void _startGuardTimer() {
    _guardTimer?.cancel();
    _guardTimer = Timer.periodic(
      const Duration(seconds: 4),
      (_) => _runGuardCycle(),
    );
    unawaited(_runGuardCycle());
  }

  void _stopGuardTimer() {
    _guardTimer?.cancel();
    _guardTimer = null;
  }

  void _toggleGuard(bool value) {
    setState(() {
      _guardEnabled = value;
      if (!value) _status = '';
    });
    final item = widget.item;
    if (item != null) {
      item.guardMode = value;
      unawaited(widget.onSave?.call());
    }
    if (value) {
      _startGuardTimer();
    } else {
      _stopGuardTimer();
    }
  }

  Future<void> _runGuardCycle() async {
    final controller = _controller;
    if (!_guardEnabled ||
        _analyzing ||
        _capturing ||
        controller == null ||
        !controller.value.isInitialized) {
      return;
    }
    _analyzing = true;
    String? tempPath;
    try {
      final picture = await controller.takePicture();
      tempPath = picture.path;
      final result = await _ai.analyze(picture.path);
      if (!mounted) return;
      if (!result.detected) {
        if (_status.isNotEmpty) setState(() => _status = '');
        return;
      }
      final now = DateTime.now();
      if (now.difference(_lastAlert).inSeconds < 15) return;
      _lastAlert = now;
      final labels = result.labels.take(3).join(', ');
      final bytes = await File(picture.path).readAsBytes();
      final saved = await EvidenceStorage.saveBoth(
        bytes,
        'ai_kanit_${DateTime.now().millisecondsSinceEpoch}.jpg',
        mimeType: 'image/jpeg',
      );
      final item = widget.item;
      if (item != null) {
        setExtraInfoValue(item, 'AI Kanıt Fotoğrafı', saved.downloadPath);
        setExtraInfoValue(item, 'AI Algılama', labels);
        try {
          await widget.onSave?.call();
        } catch (_) {}
      }
      final note =
          'AI_GUARD: ${item?.name ?? 'Kamera'} - $labels algılandı. Kanıt: ${saved.downloadPath}';
      try {
        await CloudService.sendSOS('Nöbet Kamerası', note: note);
      } catch (_) {}
      if (mounted) {
        setState(() => _status = 'İnsan/Araç algılandı: $labels');
        _snack('AI Nöbet: $labels algılandı! Kanıt: ${saved.downloadPath}');
      }
    } catch (_) {
      // A single frame failure must not stop the guard loop.
    } finally {
      if (tempPath != null) {
        try {
          await File(tempPath).delete();
        } catch (_) {}
      }
      _analyzing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final lens = _cameras.isNotEmpty && _cameraIndex < _cameras.length
        ? _cameras[_cameraIndex].lensDirection
        : CameraLensDirection.back;
    final lensLabel = lens == CameraLensDirection.front ? 'Ön Kamera' : 'Arka Kamera';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        glassCard(
          padding: const EdgeInsets.all(6),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Container(
              height: 300,
              color: Colors.black,
              alignment: Alignment.center,
              child: _initializing
                  ? const Center(
                      child: CircularProgressIndicator(color: Color(0xFF2AA8A8)),
                    )
                  : _error != null
                      ? Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.no_photography,
                                  color: Colors.redAccent, size: 40),
                              const SizedBox(height: 8),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(fontSize: 12),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed: () => _initCamera(),
                                icon: const Icon(Icons.refresh, size: 18),
                                label: const Text('Kamerayı Yeniden Aç'),
                              ),
                            ],
                          ),
                        )
                      : controller != null && controller.value.isInitialized
                          ? AspectRatio(
                              aspectRatio: controller.value.aspectRatio,
                              child: CameraPreview(controller),
                            )
                          : const SizedBox.shrink(),
            ),
          ),
        ),
        const SizedBox(height: 8),
        glassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '● TELEFON KAMERASI CANLI ($lensLabel)',
                style: const TextStyle(
                  color: Color(0xFF4ADE80),
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                'Gerçek cihaz kamerası ön/arka olarak kullanılabilir; anlık fotoğraf çekilebilir.',
                style: TextStyle(fontSize: 11, color: Colors.white70),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2AA8A8),
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _capturing ? null : _capturePhoto,
                      icon: _capturing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.black,
                              ),
                            )
                          : const Icon(Icons.camera_alt),
                      label: const Text(
                        'Anlık Fotoğraf Çek',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF4ADE80),
                        side: const BorderSide(color: Color(0xFF4ADE80)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _switchCamera,
                      icon: const Icon(Icons.cameraswitch),
                      label: Text(lensLabel == 'Ön Kamera' ? 'Arka Kameraya Geç' : 'Ön Kameraya Geç'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        glassCard(
          borderColor: _guardEnabled ? const Color(0xFF4ADE80) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _guardEnabled,
                activeTrackColor: const Color(0xFF4ADE80),
                title: const Text(
                  'Yapay Zeka İnsan & Hareket Algılama (Nöbet Modu)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                subtitle: const Text(
                  'Kareler cihaz üzerinde analiz edilir; yalnızca İnsan veya Araç algılanınca Download/Family-R klasörüne kanıt kaydedilir ve aile grubuna uyarı gönderilir.',
                  style: TextStyle(fontSize: 11, color: Colors.white70),
                ),
                onChanged: _toggleGuard,
              ),
              if (_status.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '⚠ $_status',
                    style: const TextStyle(
                      color: Colors.orangeAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
