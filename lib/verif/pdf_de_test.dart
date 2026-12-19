// Fabrique un vrai petit livre PDF (sommaire, chapitres, paragraphes,
// numéros de page) pour tester l'appli de bout en bout sur un téléphone.
import 'dart:convert';
import 'dart:typed_data';

/// Phrase n° [n] du livre : chaque phrase est unique et facile à retrouver.
String phraseDeTest(int n) {
  const suites = [
    'le voyageur regarde la mer et pense longuement à sa maison',
    'la pluie tombe sur les toits du village depuis le matin',
    'un vieux marin raconte une histoire aux enfants du port',
    'les cloches de l\'église sonnent pour annoncer la fête',
    'le vent du nord pousse les nuages au-dessus des collines',
  ];
  return 'Phrase $n, ${suites[n % suites.length]}.';
}

/// Citation imprimée dans la marge de chaque chapitre (lue à part).
const citationDeMarge = ['Le sage', 'attend son', 'heure sans', 'impatience.'];

/// Note de bas de page du chapitre [c] (ne doit jamais être lue).
String noteDeBasDePage(int c) => '$c Note du chapitre $c : remarque en bas de page, à ne pas lire.';

const nbChapitres = 4, parasParChapitre = 3, phrasesParPara = 4;

/// [chapitres] : 4 pour le petit livre des tests, plusieurs centaines pour
/// vérifier un gros livre (comme un vrai essai de 450 pages).
Uint8List livrePdfDeTest({int chapitres = nbChapitres}) {
  final pages = <List<String>>[]; // flux de contenu par page
  String esc(String t) => t.replaceAll('\\', '\\\\').replaceAll('(', '\\(').replaceAll(')', '\\)');
  List<String> nouvellePage() => <String>[];
  void ligne(List<String> page, String texte, double x, double y, double taille) =>
      page.add('BT /F1 $taille Tf $x $y Td (${esc(texte)}) Tj ET');
  // Ligne terminée par un appel de note en exposant (« maison.¹ »).
  void ligneAvecAppel(List<String> page, String texte, double x, double y, double taille, String appel) =>
      page.add('BT /F1 $taille Tf $x $y Td (${esc(texte)}) Tj /F1 7 Tf 4 Ts (${esc(appel)}) Tj 0 Ts ET');
  void numero(List<String> page) => ligne(page, '${pages.length + 1}', 292, 40, 10);

  // Page 1 : sommaire.
  final som = nouvellePage();
  ligne(som, 'Table des matières', 200, 760, 18);
  for (var c = 1; c <= chapitres && c <= 25; c++) {
    ligne(som, 'Chapitre $c - Le voyage numéro $c ${'.' * 40} ${c + 1}', 72, 720 - c * 24.0, 12);
  }
  numero(som);
  pages.add(som);

  var n = 1;
  for (var c = 1; c <= chapitres; c++) {
    final page = nouvellePage();
    ligne(page, 'Chapitre $c - Le voyage numéro $c', 170, 760, 18);
    var y = 720.0;
    for (var p = 0; p < parasParChapitre; p++) {
      final mots = <String>[];
      for (var k = 0; k < phrasesParPara; k++) {
        mots.addAll(phraseDeTest(n++).split(' '));
      }
      // Lignes d'environ 78 caractères, alinéa en début de paragraphe.
      var courant = '';
      var premiere = true;
      void sortir({String? appel}) {
        if (appel != null) {
          ligneAvecAppel(page, courant, premiere ? 92 : 72, y, 12, appel);
        } else {
          ligne(page, courant, premiere ? 92 : 72, y, 12);
        }
        y -= 16;
        premiere = false;
        courant = '';
      }

      for (final m in mots) {
        if (courant.isNotEmpty && courant.length + m.length + 1 > 78) {
          // Césure comme dans un vrai livre : « longue- » / « ment ».
          final place = 78 - courant.length - 2;
          if (m.length >= 8 && place >= 4 && RegExp(r'^[a-zà-ÿ]+$').hasMatch(m)) {
            courant = '$courant ${m.substring(0, place)}-';
            sortir();
            courant = m.substring(place);
            continue;
          }
          sortir();
        }
        courant = courant.isEmpty ? m : '$courant $m';
      }
      // Le 1er paragraphe de chaque chapitre porte un appel de note.
      sortir(appel: p == 0 ? '$c' : null);
      y -= 10;
    }
    // Note de bas de page, en petit, séparée du texte : affichée, pas lue.
    ligne(page, noteDeBasDePage(c), 72, 80, 9);
    // Citation dans la marge gauche, comme dans certains essais.
    var ym = 700.0;
    for (final l in citationDeMarge) {
      ligne(page, l, 8, ym, 7);
      ym -= 9;
    }
    numero(page);
    pages.add(page);
  }

  // Assemblage du PDF (objets + table xref).
  final objets = <String>[];
  final nbPages = pages.length;
  final kids = [for (var i = 0; i < nbPages; i++) '${4 + 2 * i} 0 R'].join(' ');
  objets.add('<< /Type /Catalog /Pages 2 0 R >>');
  objets.add('<< /Type /Pages /Kids [$kids] /Count $nbPages >>');
  objets.add('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>');
  for (var i = 0; i < nbPages; i++) {
    final flux = latin1.encode(pages[i].join('\n'));
    objets.add('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] '
        '/Resources << /Font << /F1 3 0 R >> >> /Contents ${5 + 2 * i} 0 R >>');
    objets.add('<< /Length ${flux.length} >>\nstream\n${latin1.decode(flux)}\nendstream');
  }
  final sortie = BytesBuilder();
  final decalages = <int>[];
  sortie.add(latin1.encode('%PDF-1.4\n'));
  for (var i = 0; i < objets.length; i++) {
    decalages.add(sortie.length);
    sortie.add(latin1.encode('${i + 1} 0 obj\n${objets[i]}\nendobj\n'));
  }
  final xref = sortie.length;
  final t = StringBuffer('xref\n0 ${objets.length + 1}\n0000000000 65535 f \n');
  for (final d in decalages) {
    t.write('${d.toString().padLeft(10, '0')} 00000 n \n');
  }
  t.write('trailer\n<< /Size ${objets.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  sortie.add(latin1.encode(t.toString()));
  return sortie.toBytes();
}
