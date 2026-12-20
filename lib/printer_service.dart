import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw; // Prefix to avoid conflicts with Flutter
import 'package:printing/printing.dart';

class PrinterService {
  /// A simple text-based PDF document builder.
  static Future<Uint8List> _buildTextPdf(String text) async {
    final pdf = pw.Document();
    pdf.addPage(pw.Page(
      build: (context) => pw.Center(
        child: pw.Text(
          text,
          style: pw.TextStyle(fontSize: 20),
        ),
      ),
    ));
    return pdf.save();
  }

  /// A simple image-based PDF document builder.
  static Future<Uint8List> _buildImagePdf(Uint8List imageBytes) async {
    final pdf = pw.Document();
    pdf.addPage(pw.Page(
      build: (context) => pw.Center(
        child: pw.Image(
          pw.MemoryImage(imageBytes),
          fit: pw.BoxFit.contain,
        ),
      ),
    ));
    return pdf.save();
  }

  /// Print a text document using system print dialog.
  static Future<bool> printText(String text, {String documentName = 'Report'}) async {
    try {
      final pdfBytes = await _buildTextPdf(text);
      return await Printing.layoutPdf(
        name: documentName,
        onLayout: (PdfPageFormat format) => pdfBytes,
        format: PdfPageFormat.standard,
        dynamicLayout: true,
        usePrinterSettings: false,
        outputType: OutputType.generic,
        forceCustomPrintPaper: false,
        windowsModernDialog: false,
      );
    } catch (_) {
      return false;
    }
  }

  /// Print an image document using system print dialog.
  static Future<bool> printImage(Uint8List imageBytes, {String documentName = 'Document'}) async {
    try {
      final pdfBytes = await _buildImagePdf(imageBytes);
      return await Printing.layoutPdf(
        name: documentName,
        onLayout: (PdfPageFormat format) => pdfBytes,
        format: PdfPageFormat.standard,
        dynamicLayout: true,
        usePrinterSettings: false,
        outputType: OutputType.generic,
        forceCustomPrintPaper: false,
        windowsModernDialog: false,
      );
    } catch (_) {
      return false;
    }
  }

  /// Print PDF bytes directly (e.g., from a file or network).
  static Future<bool> printPdfBytes(Uint8List pdfBytes, {String documentName = 'Document'}) async {
    try {
      return await Printing.layoutPdf(
        name: documentName,
        onLayout: (PdfPageFormat format) => pdfBytes,
        format: PdfPageFormat.standard,
        dynamicLayout: true,
        usePrinterSettings: false,
        outputType: OutputType.generic,
        forceCustomPrintPaper: false,
        windowsModernDialog: false,
      );
    } catch (_) {
      return false;
    }
  }

  /// Print PDF bytes directly (e.g., from a file or network).
  static Future<bool> printPdfBytes(Uint8List pdfBytes, {String documentName = 'Document'}) async {
    try {
      return await Printing.layoutPdf(
        name: documentName,
        onLayout: (PdfPageFormat format) => pdfBytes,
        format: PdfPageFormat.standard,
        dynamicLayout: true,
        usePrinterSettings: false,
        outputType: OutputType.generic,
        forceCustomPrintPaper: false,
        windowsModernDialog: false,
      );
    } catch (_) {
      return false;
    }
  }

  /// Build a plain-text police report from a [RegisteredItem] and print it
  /// through the system print dialog.
  static Future<bool> printPoliceReport(RegisteredItem item) async {
    final text = _buildPoliceReportText(item);
    return await PrinterService.printText(text, documentName: 'Polis Raporu');
  }

  /// Plain-text representation of a police report (used by printers).
  static String _buildPoliceReportText(RegisteredItem item) {
    final safeId = item.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    return """
FAMILY-R ACIL DURUM / POLIS BILGI RAPORU

Rapor Tarihi: ${DateTime.now().day.toString().padLeft(2,'0').toStringAsFixed(2)}...
    """;
  }
}
