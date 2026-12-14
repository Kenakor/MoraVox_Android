import 'package:flutter_test/flutter_test.dart';
import 'package:moravox/mise_en_page.dart';

/// Page A5 simulée : marge gauche 48, droite 371, interligne 14,5.
PageLue page(List<(String, double)> lignes, {int numero = 1, String entete = 'Mon roman'}) {
  var y = 80.0;
  final res = <Ligne>[
    Ligne(entete, 160, 260, 22, 30, 4),
    Ligne('$numero', 208, 211, 567, 573, 6),
  ];
  for (final (t, indent) in lignes) {
    if (t.isEmpty) {
      y += 14.5;
      continue;
    }
    final largeur = t.length * 5.4;
    res.add(Ligne(t, 48 + indent, (48 + indent + largeur).clamp(0, 371), y, y + 8, 7.5));
    y += 14.5;
  }
  return PageLue(420, 595, res);
}

void main() {
  test('retire en-têtes et numéros, garde tout le corps', () {
    final pages = [
      for (var n = 1; n <= 4; n++)
        page([
          ('Premier paragraphe de la page $n qui est assez long pour remplir la ligne entière', 14),
          ('et qui se termine ici.', 0),
          ('Deuxième paragraphe, page $n.', 14),
        ], numero: n)
    ];
    final s = structurer(pages);
    expect(s.phrases.any((p) => p.contains('Mon roman')), isFalse);
    expect(s.phrases.length, 8);
    expect(s.roles.where((r) => r == Role.finParagraphe).length, 8);
  });

  test('mots coupés et paragraphe qui continue sur la page suivante', () {
    final pages = [
      page([('Un très long paragraphe qui parle d\'un exem-', 14), ('ple de phrase et qui ne se termine pas en bas de', 0)], numero: 1),
      page([('cette page mais sur la suivante.', 0), ('Nouveau paragraphe ici.', 14)], numero: 2),
      page([('Encore un paragraphe.', 14)], numero: 3),
    ];
    final s = structurer(pages);
    expect(s.phrases.first,
        "Un très long paragraphe qui parle d'un exemple de phrase et qui ne se termine pas en bas de cette page mais sur la suivante.");
    expect(s.pages.first, 1);
    expect(s.roles.first, Role.finParagraphe);
  });

  test('titre de chapitre détecté (taille ou mot « Chapitre »)', () {
    final p = page([('', 0), ('', 0), ('Chapitre 3', 120), ('', 0), ('', 0), ('Le texte commence ici et il est assez long pour une vraie ligne.', 14)]);
    final s = structurer([p, p, p]);
    expect(s.phrases.first, 'Chapitre 3');
    expect(s.roles.first, Role.titre);
    expect(s.roles[1], Role.finParagraphe);
  });

  test('liste numérotée non coupée après le numéro', () {
    final p = page([('Sommaire du livre', 100), ('', 0), ('1. Vue d\'ensemble', 0), ('2. Le matériel', 0)]);
    final s = structurer([p]);
    expect(s.phrases, contains("1. Vue d'ensemble"));
    expect(s.phrases, contains('2. Le matériel'));
  });

  test('table des matières : une entrée par ligne, sans points ni numéros', () {
    final p = page([
      ('Table des matières', 0),
      ('Préface ........................................ 4', 0),
      ('CHAPITRE I Combien il y a de sortes de principautés, et par', 0),
      ('quels moyens on peut les acquérir................ 5', 0),
      ('CHAPITRE II Des principautés héréditaires ........ 6', 0),
    ]);
    final s = structurer([p]);
    final sommaire = [for (var i = 0; i < s.phrases.length; i++) if (s.roles[i] == Role.sommaire) s.phrases[i]];
    expect(sommaire, [
      'Table des matières',
      'Préface',
      'CHAPITRE I Combien il y a de sortes de principautés, et par quels moyens on peut les acquérir',
      'CHAPITRE II Des principautés héréditaires',
    ]);
  });
}
