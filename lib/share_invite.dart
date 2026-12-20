import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr/qr.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'cloud_media.dart';
import 'localization.dart';

const String kGithubHomeUrl = 'https://github.com';
const String kGithubApkUrl =
    'https://github.com/Family-R/Family-R/releases/latest/download/app-release.apk';

Future<String> resolveFamilyCode() async {
  try {
    final code = await CloudService.ensureFamilyCode();
    if (code.trim().isNotEmpty) return code.trim();
  } catch (_) {}
  return 'FAM-2026-R';
}

String buildInviteMessage(AppLocalizations l, String familyCode) {
  return l.t('share_invite_message', {
    'family_code': familyCode,
    'apk_link': kGithubApkUrl,
    'github_link': kGithubHomeUrl,
  });
}

/// Opens the invite/share bottom sheet with WhatsApp, e-mail, SMS, contacts
/// (native share sheet), copy and QR code options.
Future<void> showShareInviteSheet(BuildContext context) async {
  final code = await resolveFamilyCode();
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF0E2923),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
    ),
    builder: (_) => ShareInviteSheet(familyCode: code),
  );
}

class ShareInviteSheet extends StatefulWidget {
  final String familyCode;
  const ShareInviteSheet({super.key, required this.familyCode});

  @override
  State<ShareInviteSheet> createState() => _ShareInviteSheetState();
}

class _ShareInviteSheetState extends State<ShareInviteSheet> {
  bool _busy = false;

  void _snack(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _shareNative(AppLocalizations l) async {
    final message = buildInviteMessage(l, widget.familyCode);
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: message,
          subject: l.t('share_email_subject'),
          title: l.t('share_dialog_title'),
        ),
      );
    } catch (_) {
      _snack(l.t('share_action_failed'));
    }
  }

  Future<void> _launchOrShare(AppLocalizations l, Uri uri) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened) {
        await _shareNative(l);
      }
    } catch (_) {
      await _shareNative(l);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyInvite(AppLocalizations l) async {
    final message = buildInviteMessage(l, widget.familyCode);
    try {
      await Clipboard.setData(ClipboardData(text: message));
      _snack(l.t('share_copied'));
    } catch (_) {
      _snack(l.t('share_action_failed'));
    }
  }

  Future<void> _copyCode(AppLocalizations l) async {
    try {
      await Clipboard.setData(ClipboardData(text: widget.familyCode));
      _snack(l.t('share_code_copied'));
    } catch (_) {
      _snack(l.t('share_action_failed'));
    }
  }

  Future<void> _openQr(AppLocalizations l) async {
    await showDialog<void>(
      context: context,
      builder: (_) => InviteQrDialog(familyCode: widget.familyCode),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final message = buildInviteMessage(l, widget.familyCode);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 14, 16, 18 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.share, color: Color(0xFF4ADE80)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.t('share_dialog_title'),
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)),
                  ),
                ),
                IconButton(
                  tooltip: l.t('generic_close'),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF2AA8A8).withValues(alpha: 0.6)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.group, color: Color(0xFF2AA8A8), size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SelectableText(
                      l.t('share_family_code', {'code': widget.familyCode}),
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: l.t('share_copy'),
                    icon: const Icon(Icons.copy, size: 18, color: Color(0xFF4ADE80)),
                    onPressed: () => _copyCode(l),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l.t('share_invite_preview'),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)),
            ),
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Text(message, style: const TextStyle(fontSize: 12, color: Colors.white70, height: 1.4)),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF25D366),
                    foregroundColor: Colors.black,
                  ),
                  onPressed: _busy
                      ? null
                      : () => _launchOrShare(
                            l,
                            Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}'),
                          ),
                  icon: const Icon(Icons.chat, size: 18),
                  label: Text(l.t('share_whatsapp')),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2AA8A8),
                    foregroundColor: Colors.black,
                  ),
                  onPressed: _busy
                      ? null
                      : () => _launchOrShare(
                            l,
                            Uri.parse(
                              'mailto:?subject=${Uri.encodeComponent(l.t('share_email_subject'))}'
                              '&body=${Uri.encodeComponent(message)}',
                            ),
                          ),
                  icon: const Icon(Icons.email, size: 18),
                  label: Text(l.t('share_email')),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4ADE80),
                    foregroundColor: Colors.black,
                  ),
                  onPressed: _busy
                      ? null
                      : () => _launchOrShare(
                            l,
                            Uri.parse('sms:?body=${Uri.encodeComponent(message)}'),
                          ),
                  icon: const Icon(Icons.sms, size: 18),
                  label: Text(l.t('share_sms')),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _shareNative(l),
                  icon: const Icon(Icons.contacts, size: 18),
                  label: Text(l.t('share_contacts')),
                ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _openQr(l),
                  icon: const Icon(Icons.qr_code_2, size: 18),
                  label: Text(l.t('share_qr_button')),
                ),
                OutlinedButton.icon(
                  onPressed: () => _copyInvite(l),
                  icon: const Icon(Icons.copy_all, size: 18),
                  label: Text(l.t('share_copy')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class InviteQrDialog extends StatelessWidget {
  final String familyCode;
  const InviteQrDialog({super.key, required this.familyCode});

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final message = buildInviteMessage(l, familyCode);
    return Dialog(
      backgroundColor: const Color(0xFF0E2923),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.qr_code_2, color: Color(0xFF4ADE80)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l.t('share_qr_title'),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF4ADE80)),
                  ),
                ),
                IconButton(
                  tooltip: l.t('generic_close'),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
              ),
              child: SizedBox(
                width: 240,
                height: 240,
                child: CustomPaint(painter: _QrPainter(message)),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              l.t('share_family_code', {'code': familyCode}),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
            ),
            const SizedBox(height: 6),
            Text(
              l.t('share_qr_hint'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11, color: Colors.white70),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2AA8A8),
                foregroundColor: Colors.black,
              ),
              onPressed: () async {
                try {
                  await SharePlus.instance.share(
                    ShareParams(
                      text: message,
                      subject: l.t('share_email_subject'),
                      title: l.t('share_dialog_title'),
                    ),
                  );
                } catch (_) {}
              },
              icon: const Icon(Icons.share, size: 18),
              label: Text(l.t('share_contacts')),
            ),
          ],
        ),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  final String data;
  _QrPainter(this.data);

  @override
  void paint(Canvas canvas, Size size) {
    try {
      final qrCode = QrCode.fromData(
        data: data,
        errorCorrectLevel: QrErrorCorrectLevel.M,
      );
      final qrImage = QrImage(qrCode);
      final count = qrImage.moduleCount;
      final quiet = 4;
      final total = count + quiet * 2;
      final cell = size.shortestSide / total;
      final paint = Paint()..color = Colors.black;
      for (var row = 0; row < count; row++) {
        for (var col = 0; col < count; col++) {
          if (!qrImage.isDark(row, col)) continue;
          canvas.drawRect(
            Rect.fromLTWH(
              (col + quiet) * cell,
              (row + quiet) * cell,
              cell + 0.25,
              cell + 0.25,
            ),
            paint,
          );
        }
      }
    } catch (_) {
      // Should never happen for reasonable invite lengths; keep an empty box.
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) => oldDelegate.data != data;
}
