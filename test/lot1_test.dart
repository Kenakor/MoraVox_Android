// Lot 1 : prononciation et intertitres en capitales.
import 'package:flutter_test/flutter_test.dart';
import 'package:moravox/mise_en_page.dart';
import 'package:moravox/prononciation.dart';

void main() {
  group('prononciation', () {
    const cas = {
      'LOI XV': 'LOI 15',
      'Louis XIV aimait la flatterie.': 'Louis quatorze aimait la flatterie.',
      'Au XVe siècle, l’Italie.': 'Au quinzième siècle, l’Italie.',
      'Au XVIIIe s. la France brillait.': 'Au dix-huitième siècle la France brillait.',
      'Le chapitre III montre.': 'Le chapitre 3 montre.',
      'François Ier rencontra Henri VIII.': 'François premier rencontra Henri huit.',
      'La IIIe et la Ve République.': 'La troisième et la cinquième République.',
      'M. Dupont et Mme Bovary parlent à Mlle Rose.':
          'Monsieur Dupont et Madame Bovary parlent à Mademoiselle Rose.',
      'M. de Talleyrand sourit.': 'Monsieur de Talleyrand sourit.',
      'Voir p. 12 et pp. 40-45.': 'Voir page 12 et pages 40 à 45.',
      'Le n° 4, le 2e étage, le 1er mai, la 1re fois, les 3es places.':
          'Le numéro 4, le deuxième étage, le premier mai, la première fois, les troisièmes places.',
      'Né en 52 av. J.-C.': 'Né en 52 avant Jésus-Christ',
      'puis 21e, 80e, 71e, 99e, 100e.':
          'puis vingt et unième, quatre-vingtième, soixante et onzième, quatre-vingt-dix-neuvième, centième.',
      'RESPECT DE LA LOI, EXEMPLE II': 'RESPECT DE LA LOI, EXEMPLE 2',
      'XV. LE POUVOIR DE L’ABSENCE': '15. LE POUVOIR DE L’ABSENCE',
      'Pierre & Marie, 1 200 €.': 'Pierre et Marie, 1 200 euros.',
      // Ce qui ne doit PAS changer.
      'Annexe C et vitamine C.': 'Annexe C et vitamine C.',
      'J’ai lu le CD et le DVD.': 'J’ai lu le CD et le DVD.',
      'DIX RÈGLES POUR VIVRE LIBRE': 'DIX RÈGLES POUR VIVRE LIBRE',
      'Ce livre, Le roi, De la ruse, Me voici.': 'Ce livre, Le roi, De la ruse, Me voici.',
      'Les rayons X et Charles Quint.': 'Les rayons X et Charles Quint.',
      'Les Mille et Une Nuits.': 'Les Mille et Une Nuits.',
    };
    cas.forEach((avant, apres) {
      test(avant, () => expect(pourLaVoix(avant), apres));
    });
    test('nombres en lettres', () {
      expect(nombreEnLettres(71), 'soixante et onze');
      expect(nombreEnLettres(80), 'quatre-vingts');
      expect(nombreEnLettres(200), 'deux cents');
      expect(nombreEnLettres(1515), 'mille cinq cent quinze');
      expect(ordinalEnLettres(9), 'neuvième');
      expect(valeurRomaine('MCMXCIV'), 1994);
      expect(valeurRomaine('IIII'), isNull);
    });
  });

  test('longues phrases coupées pour la voix, courtes intactes', () {
    expect(decouperPourVoix('Une phrase courte, avec une virgule.'), ['Une phrase courte, avec une virgule.']);
    const longue = 'Pendant la Seconde Guerre punique, le grand général carthaginois Hannibal causa des ravages '
        'en marchant sur Rome ; les Romains, terrifiés, levèrent armée sur armée, mais aucune ne put l’arrêter '
        'avant que Fabius, surnommé le Temporisateur, ne choisisse de l’user lentement.';
    final m = decouperPourVoix(longue);
    expect(m.length, greaterThan(1));
    expect(m.join(' '), longue);
    expect(m.every((x) => x.length <= 160 && x.length >= 40), isTrue);
    // Sans ponctuation où couper : on garde tout.
    final sans = 'mot ' * 60;
    expect(decouperPourVoix(sans), [sans.trim()]);
  });

  test('intertitre en capitales séparé du texte, sans avaler la suite', () {
    final lignes = <Ligne>[];
    var y = 43.0;
    void ligne(String t, {double taille = 7.1, double g = 108, double? d}) {
      lignes.add(Ligne(t, g, d ?? (t.length > 60 ? 414.0 : g + t.length * 4.2), y, y + taille, taille));
      y += 12.35;
    }
    ligne('Fin du paragraphe précédent, qui se termine bien ici.');
    ligne('RESPECT DE LA LOI, EXEMPLE I', taille: 5.3);
    ligne('Jules César commença son cursus honorum de la façon classique : tribun');
    ligne('militaire, questeur et enfin édile à Rome, chargé des jeux du cirque.');
    ligne('PRINCIPE', taille: 5.3);
    ligne('Économisez vos forces et votre énergie en les gardant concentrées');
    ligne('à leur niveau le plus élevé. On gagne plus en exploitant un filon');
    ligne('riche et profond.');
    final s = structurer([PageLue(450, 666, lignes)], filtrer: false);
    final titres = [for (var i = 0; i < s.phrases.length; i++) if (s.roles[i] == Role.titre) s.phrases[i]];
    expect(titres, ['RESPECT DE LA LOI, EXEMPLE I', 'PRINCIPE']);
    expect(s.phrases, contains(startsWith('Jules César commença')));
    expect(s.phrases, contains(startsWith('Économisez vos forces')));
  });
}
