import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

String _label(String name) => name
    .replaceAll('_', ' ')
    .split(' ')
    .map(
      (word) =>
          word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}',
    )
    .join(' ');
String _value(dynamic value) {
  if (value == null) return '';
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is List) return value.map(_value).join('\n');
  if (value is Map) {
    return value.entries
        .map((e) => '${_label(e.key.toString())}: ${_value(e.value)}')
        .join('\n');
  }
  return value.toString();
}

pw.Text _text(String text, {pw.TextStyle? style}) => pw.Text(
  text,
  style: style,
  textDirection: RegExp(r'[\u0600-\u06ff]').hasMatch(text)
      ? pw.TextDirection.rtl
      : pw.TextDirection.ltr,
);

/// Serializes authorized server document data. Totals, grades, fees, deductions
/// and certificate identifiers are supplied by Flask; none are recalculated.
Future<Uint8List> buildSchoolDocumentPdf({
  required String title,
  required Map<String, dynamic> data,
  PdfPageFormat format = PdfPageFormat.a4,
  pw.Font? font,
  List<pw.Font> fallback = const [],
}) async {
  final document = pw.Document(title: title, author: 'SchoolSync');
  final blue = PdfColor.fromHex('#155EEF');
  final widgets = <pw.Widget>[];
  for (final entry in data.entries) {
    if (entry.value == null ||
        entry.value == '' ||
        entry.key.startsWith('link_')) {
      continue;
    }
    widgets.add(
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 14, bottom: 6),
        child: _text(
          _label(entry.key),
          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: blue),
        ),
      ),
    );
    final rows = entry.key == 'student' && entry.value is Map
        ? Map<String, dynamic>.fromEntries(
            (entry.value as Map).entries
                .where(
                  (e) => const {
                    'name',
                    'full_name',
                    'student_system_id',
                    'roll_number',
                    'grade_name',
                    'section_name',
                    'school_name',
                    'school_address',
                    'father_name',
                    'admission_date',
                    'academic_stream',
                  }.contains(e.key),
                )
                .map((e) => MapEntry(e.key.toString(), e.value)),
          )
        : entry.value;
    if (rows is List && rows.isNotEmpty && rows.every((row) => row is Map)) {
      final keys = <String>{
        for (final row in rows.cast<Map>())
          ...row.keys.map((k) => k.toString()),
      }.toList();
      // Field/value blocks remain legible even for wide payroll or board rows.
      for (var i = 0; i < rows.length; i++) {
        final row = rows[i] as Map;
        widgets.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8),
            child: _text(
              'Record ${i + 1}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
          ),
        );
        for (final key in keys) {
          if (row[key] == null) continue;
          widgets.add(_text('${_label(key)}: ${_value(row[key])}'));
        }
        widgets.add(pw.Divider(color: PdfColors.grey300));
      }
    } else if (entry.key == 'verification_url' && rows is String) {
      widgets.add(
        pw.BarcodeWidget(
          data: rows,
          barcode: pw.Barcode.qrCode(),
          width: 130,
          height: 130,
        ),
      );
      widgets.add(_text(rows));
    } else {
      widgets.add(_text(_value(rows)));
    }
  }
  document.addPage(
    pw.MultiPage(
      pageFormat: format,
      maxPages: 1000,
      theme: pw.ThemeData.withFont(
        base: font ?? pw.Font.helvetica(),
        fontFallback: fallback,
      ),
      header: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          _text(
            'SchoolSync',
            style: pw.TextStyle(
              fontSize: 22,
              fontWeight: pw.FontWeight.bold,
              color: blue,
            ),
          ),
          _text(title, style: const pw.TextStyle(fontSize: 16)),
          pw.Divider(color: blue),
        ],
      ),
      footer: (context) => pw.Align(
        alignment: pw.Alignment.centerRight,
        child: _text(
          'SchoolSync · ${context.pageNumber} / ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 9),
        ),
      ),
      build: (_) => widgets,
    ),
  );
  return document.save();
}
