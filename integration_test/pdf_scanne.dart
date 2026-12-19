// Fabrique la version « scannée » d'un PDF : chaque page devient une simple
// image (gris, léger bruit comme un vrai scan), sans aucun texte dedans.
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

Future<Uint8List> versionScannee(Uint8List pdf, {double echelle = 2.5}) async {
  final doc = await PdfDocument.openData(pdf);
  final hasard = Random(1);
  final objets = <List<int>>[];
  List<int> txt(String s) => s.codeUnits;
  final nb = doc.pages.length;
  objets.add(txt('<< /Type /Catalog /Pages 2 0 R >>'));
  final kids = [for (var i = 0; i < nb; i++) '${3 + 3 * i} 0 R'].join(' ');
  objets.add(txt('<< /Type /Pages /Kids [$kids] /Count $nb >>'));
  for (var i = 0; i < nb; i++) {
    final page = doc.pages[i];
    final w = (page.width * echelle).round(), h = (page.height * echelle).round();
    final img = await page.render(fullWidth: w.toDouble(), fullHeight: h.toDouble(), backgroundColor: 0xffffffff);
    final bgra = img!.pixels;
    final gris = Uint8List(w * h);
    for (var k = 0; k < w * h; k++) {
      var v = (bgra[k * 4 + 2] * 0.299 + bgra[k * 4 + 1] * 0.587 + bgra[k * 4] * 0.114).round();
      if (hasard.nextDouble() < 0.004) v = hasard.nextInt(256); // poussières
      gris[k] = v.clamp(0, 255);
    }
    img.dispose();
    final flux = ZLibCodec().encode(gris);
    final contenu = 'q ${page.width} 0 0 ${page.height} 0 0 cm /Im0 Do Q';
    objets.add(txt('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${page.width} ${page.height}] '
        '/Resources << /XObject << /Im0 ${5 + 3 * i} 0 R >> >> /Contents ${4 + 3 * i} 0 R >>'));
    objets.add([...txt('<< /Length ${contenu.length} >>\nstream\n$contenu\nendstream')]);
    objets.add([
      ...txt('<< /Type /XObject /Subtype /Image /Width $w /Height $h /ColorSpace /DeviceGray '
          '/BitsPerComponent 8 /Filter /FlateDecode /Length ${flux.length} >>\nstream\n'),
      ...flux,
      ...txt('\nendstream'),
    ]);
  }
  await doc.dispose();
  final sortie = BytesBuilder();
  final decalages = <int>[];
  sortie.add(txt('%PDF-1.4\n'));
  for (var i = 0; i < objets.length; i++) {
    decalages.add(sortie.length);
    sortie.add(txt('${i + 1} 0 obj\n'));
    sortie.add(objets[i]);
    sortie.add(txt('\nendobj\n'));
  }
  final xref = sortie.length;
  final t = StringBuffer('xref\n0 ${objets.length + 1}\n0000000000 65535 f \n');
  for (final d in decalages) {
    t.write('${d.toString().padLeft(10, '0')} 00000 n \n');
  }
  t.write('trailer\n<< /Size ${objets.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  sortie.add(txt(t.toString()));
  return sortie.toBytes();
}
