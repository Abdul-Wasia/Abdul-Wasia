import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:pdf/widgets.dart' as pw;

import '../document_pdf.dart';

class DocumentPreviewScreen extends StatefulWidget {
  const DocumentPreviewScreen({
    super.key,
    required this.title,
    required this.data,
  });
  final String title;
  final Map<String, dynamic> data;
  @override
  State<DocumentPreviewScreen> createState() => _DocumentPreviewScreenState();
}

class _DocumentPreviewScreenState extends State<DocumentPreviewScreen> {
  // Font requests contain no school records. The printing package caches these
  // public fonts; Latin and Arabic-script names can be printed with Unicode.
  late final fonts = Future.wait<pw.Font>([
    PdfGoogleFonts.notoSansRegular(),
    PdfGoogleFonts.notoNaskhArabicRegular(),
  ]);
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: PdfPreview(
      pdfFileName:
          '${widget.title.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.pdf',
      canChangeOrientation: false,
      canChangePageFormat: false,
      allowSharing: true,
      allowPrinting: true,
      build: (format) async {
        final loaded = await fonts;
        return buildSchoolDocumentPdf(
          title: widget.title,
          data: widget.data,
          format: format,
          font: loaded.first,
          fallback: [loaded.last],
        );
      },
    ),
  );
}
