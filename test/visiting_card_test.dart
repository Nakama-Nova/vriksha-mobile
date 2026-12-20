import 'dart:typed_data';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'package:vriksha_capture/screens/visiting_card.dart';

void main() {
  test('a visiting card makes a one-page PDF in both layouts', () async {
    final font = pw.Font.ttf(ByteData.sublistView(File('assets/fonts/Inter.ttf').readAsBytesSync()));
    for (final layout in ['left', 'centre']) {
      final doc = pw.Document();
      doc.addPage(pw.Page(
        pageFormat: const PdfPageFormat(255, 156),
        margin: pw.EdgeInsets.zero,
        build: (_) => cardFace({'name': 'Asha Rao', 'title': 'Manager', 'phone': '9999999999', 'company': 'Vriksha Studio', 'layout': layout, 'colour': 'navy'}, font, null),
      ));
      final bytes = await doc.save();
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    }
  });
}
