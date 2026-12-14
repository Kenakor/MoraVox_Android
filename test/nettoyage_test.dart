import 'package:flutter_test/flutter_test.dart';
import 'package:moravox/nettoyage.dart';

void main() {
  test('retire en-têtes, pieds et numéros de page', () {
    final pages = [
      for (var i = 1; i <= 5; i++)
        'MON LIVRE — Chapitre 1\nVoici la page ${['un', 'deux', 'trois', 'quatre', 'cinq'][i - 1]}.\n'
            'Elle parle de ${['la mer', 'la terre', 'du ciel', 'du vent', 'du feu'][i - 1]}.\n$i',
    ];
    final r = nettoyerPages(pages);
    expect(r.phrases.where((p) => p.contains('MON LIVRE')), isEmpty);
    expect(r.phrases.first, 'Voici la page un.');
    expect(r.phrases.length, 10);
    expect(r.pages.first, 1);
    expect(r.pages.last, 5);
  });

  test('recolle une phrase coupée entre deux pages et les mots coupés', () {
    final r = nettoyerPages(['Il était une fois un exem-\nple de phrase qui', 'continue ici. Fin.'],
        filtrer: false);
    expect(r.phrases, ['Il était une fois un exemple de phrase qui continue ici.', 'Fin.']);
    expect(r.pages, [1, 2]);
  });

  test('sans filtre, rien n\'est retiré', () {
    final r = nettoyerPages(['Titre\nTexte un.', 'Titre\nTexte deux.', 'Titre\nTexte trois.'],
        filtrer: false);
    expect(r.phrases.first, startsWith('Titre'));
  });
}
