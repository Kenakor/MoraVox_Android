// Lignes venues de l'OCR (pages scannées) : nettoyage et mise en page.
import 'package:flutter_test/flutter_test.dart';
import 'package:moravox/mise_en_page.dart';
import 'package:moravox/ocr_lignes.dart';

void main() {
  test('appels de note collés retirés, nombres séparés gardés', () {
    final l = lignesDepuisOcr([
      ('depuis le matin.2 Phrase 17, un', 100, 1500, 300, 340),
      ('le pouvoir12 est en 1789 et 12 cartons', 100, 1500, 350, 390),
    ], 2.5);
    expect(l[0].texte, 'depuis le matin. Phrase 17, un');
    expect(l[1].texte, 'le pouvoir est en 1789 et 12 cartons');
  });

  test('positions ramenées en points, lignes de haut en bas, tailles lissées', () {
    final l = lignesDepuisOcr([
      ('deuxième ligne du texte courant ici', 250, 1400, 400, 442),
      ('Grand titre', 500, 1000, 100, 180),
      ('première ligne du texte courant ici', 250, 1400, 340, 378),
      ('troisième ligne du texte courant ici', 250, 1400, 460, 500),
    ], 2.5);
    expect(l.map((x) => x.texte).toList(), [
      'Grand titre',
      'première ligne du texte courant ici',
      'deuxième ligne du texte courant ici',
      'troisième ligne du texte courant ici',
    ]);
    expect(l[1].gauche, 100);
    // Les trois lignes de texte ont la même taille ; le titre reste plus grand.
    expect({l[1].taille, l[2].taille, l[3].taille}.length, 1);
    expect(l[0].taille, greaterThan(l[1].taille * 1.5));
    final s = structurer([PageLue(595, 842, l)], filtrer: false);
    expect(s.roles.first, Role.titre);
  });
}
