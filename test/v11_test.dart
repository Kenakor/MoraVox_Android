import 'package:flutter_test/flutter_test.dart';
import 'package:moravox/donnees.dart';
import 'package:moravox/mise_en_page.dart';

void main() {
  test('titres courants', () {
    for (final t in ['xiv SOMMAIRE', 'SOMMAIRE xv', '12 LES 48 LOIS DU POUVOIR', 'PRÉFACE | 3']) {
      expect(estTitreCourant(t), isTrue, reason: t);
    }
    for (final t in ['il était une fois', 'comme il', 'Il y a 3', '1. Premier point', 'Fin du chapitre 3.', 'PRÉFACE']) {
      expect(estTitreCourant(t), isFalse, reason: t);
    }
  });
  test('titre courant répété', () => expect(estTitreCourant('Le Prince 57', repete: true), isTrue));
  test('nettoyer les titres', () {
    expect(nettoyerTitre('Power les 48 lois du pouvoir Robert Greene z-liborg'), 'Power les 48 lois du pouvoir Robert Greene');
    expect(nettoyerTitre('Le_Prince (z-lib.org)'), 'Le Prince');
    expect(nettoyerTitre('Sapiens -- Anna\'s Archive'), 'Sapiens');
    expect(nettoyerTitre('livre (1)'), 'Livre');
    expect(nettoyerTitre('Machiavel le prince'), 'Machiavel le prince');
  });
}
