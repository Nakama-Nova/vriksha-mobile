import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../kit.dart';
import '../lang.dart';

const _cardW = 90.0 * PdfPageFormat.mm, _cardH = 55.0 * PdfPageFormat.mm;

const _colours = <String, PdfColor>{
  'brown': PdfColor.fromInt(0xff5b3a29),
  'green': PdfColor.fromInt(0xff2f6b3f),
  'navy': PdfColor.fromInt(0xff1f3a5f),
  'black': PdfColor.fromInt(0xff202020),
};

/// One 90 x 55 mm card, front side. Text is in the app's own font (Latin letters and the rupee sign).
pw.Widget cardFace(Map<String, Object?> v, pw.Font font, pw.MemoryImage? logo) {
  final c = _colours['${v['colour']}'] ?? _colours['brown']!;
  final centre = v['layout'] == 'centre';
  final al = centre ? pw.CrossAxisAlignment.center : pw.CrossAxisAlignment.start;
  pw.Widget t(String s, double size, {PdfColor? color, bool bold = false}) => s.trim().isEmpty
      ? pw.SizedBox()
      : pw.Text(s.trim(), style: pw.TextStyle(font: font, fontSize: size, color: color ?? PdfColors.grey800, fontWeight: bold ? pw.FontWeight.bold : null),
          textAlign: centre ? pw.TextAlign.center : pw.TextAlign.left);
  final contact = [
    if ('${v['phone'] ?? ''}'.trim().isNotEmpty) '${v['phone']}',
    if ('${v['email'] ?? ''}'.trim().isNotEmpty) '${v['email']}',
  ];
  return pw.Container(
    width: _cardW,
    height: _cardH,
    color: PdfColors.white,
    child: pw.Stack(children: [
      pw.Positioned(left: 0, top: 0, bottom: 0, child: pw.Container(width: 5, color: c)),
      pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(18, 12, 12, 10),
        child: pw.Column(crossAxisAlignment: al, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Row(
              mainAxisAlignment: centre ? pw.MainAxisAlignment.center : pw.MainAxisAlignment.start,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                if (v['logo'] == true && logo != null) pw.Container(width: 26, height: 26, margin: const pw.EdgeInsets.only(right: 7), child: pw.Image(logo)),
                pw.Column(crossAxisAlignment: al, children: [
                  t('${v['company'] ?? ''}', 12, color: c, bold: true),
                  t('${v['tagline'] ?? ''}', 7),
                ]),
              ]),
          pw.Column(crossAxisAlignment: al, children: [
            t('${v['name'] ?? ''}', 15, bold: true),
            t('${v['title'] ?? ''}', 9, color: c),
          ]),
          pw.Column(crossAxisAlignment: al, children: [
            for (final l in contact) t(l, 8.5),
            t('${v['address'] ?? ''}', 7),
          ]),
        ]),
      ),
    ]),
  );
}

/// Make a visiting card for [person] (a staff row), set up as the manager likes, and share it as a PDF:
/// one card, or a sheet of ten to cut.
Future<void> visitingCard(BuildContext context, Map person) async {
  final api = AppScope.of(context).session.api;
  Map profile = {};
  try {
    profile = (await api.getJson('/letters/profile') as Map?) ?? {};
  } catch (_) {} // no right to the letterhead: the manager types the company
  if (!context.mounted) return;
  final v = await showForm(context, 'Visiting card'.tr, [
    F('name', 'Name'.tr, initial: person['full_name'] ?? person['username'], required: true),
    F('title', 'Title'.tr, initial: person['title']),
    F('phone', 'Phone'.tr, initial: person['phone']),
    F('email', 'Email'.tr, initial: person['email']),
    F('company', 'Company'.tr, initial: profile['name'] ?? 'Vriksha Studio', required: true),
    F('tagline', 'Tagline'.tr, initial: profile['tagline']),
    F('address', 'Address'.tr, initial: profile['address'], kind: K.multiline),
    F('colour', 'Colour'.tr, kind: K.choice, initial: 'brown', choices: [
      ('Brown'.tr, 'brown'), ('Green'.tr, 'green'), ('Navy'.tr, 'navy'), ('Black'.tr, 'black'),
    ]),
    F('layout', 'Words'.tr, kind: K.choice, initial: 'left', choices: [('On the left'.tr, 'left'), ('In the middle'.tr, 'centre')]),
    F('logo', 'Show the logo'.tr, kind: K.flag, initial: true),
    F('sheet', 'Ten cards on an A4 sheet, to cut'.tr, kind: K.flag, initial: false),
  ], ok: 'Make the card'.tr, about: 'Cards are made in English letters.'.tr);
  if (v == null || !context.mounted) return;
  final font = pw.Font.ttf(await rootBundle.load('assets/fonts/Inter.ttf'));
  final logo = pw.MemoryImage((await rootBundle.load('assets/brand/logo.png')).buffer.asUint8List());
  final doc = pw.Document();
  final card = cardFace(v, font, logo);
  if (v['sheet'] == true) {
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 15 * PdfPageFormat.mm, vertical: 11 * PdfPageFormat.mm),
      build: (_) => pw.Wrap(children: [
        for (var i = 0; i < 10; i++) pw.Container(decoration: pw.BoxDecoration(border: pw.Border.all(color: PdfColors.grey300, width: 0.3)), child: cardFace(v, font, logo)),
      ]),
    ));
  } else {
    doc.addPage(pw.Page(pageFormat: const PdfPageFormat(_cardW, _cardH), margin: pw.EdgeInsets.zero, build: (_) => card));
  }
  await Printing.sharePdf(bytes: await doc.save(), filename: 'visiting-card-${'${v['name']}'.replaceAll(RegExp(r'\s+'), '-')}.pdf');
}
