import 'dart:convert';
import 'dart:typed_data';

/// A long, mixed-size PDF with real text and non-white page content.
Uint8List mixedSizePdf({int pageCount = 120}) {
  final objects = <String>[
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [${List.generate(pageCount, (i) => '${4 + i * 2} 0 R').join(' ')}] /Count $pageCount >>',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
  ];
  for (var i = 0; i < pageCount; i++) {
    final width = i.isEven ? 400 : 600;
    final height = i.isEven ? 600 : 400;
    final content = '0.8 0.9 1 rg 0 0 $width $height re f\n'
        '0 0 0 rg BT /F1 20 Tf 30 100 Td (Page ${i + 1} selection text) Tj ET\n';
    objects.add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $width $height] '
        '/Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + i * 2} 0 R >>');
    objects.add('<< /Length ${content.length} >>\nstream\n${content}endstream');
  }
  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[0];
  for (var i = 0; i < objects.length; i++) {
    offsets.add(pdf.length);
    pdf.write('${i + 1} 0 obj\n${objects[i]}\nendobj\n');
  }
  final xref = pdf.length;
  pdf.write('xref\n0 ${offsets.length}\n0000000000 65535 f \n');
  for (final offset in offsets.skip(1)) {
    pdf.write('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  pdf.write('trailer\n<< /Size ${offsets.length} /Root 1 0 R >>\n'
      'startxref\n$xref\n%%EOF');
  return Uint8List.fromList(ascii.encode(pdf.toString()));
}
