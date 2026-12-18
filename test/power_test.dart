// Cas tirés de « Power » (citations en marge, césures invisibles \u0002)
// et règles générales qui en découlent.
import 'package:flutter_test/flutter_test.dart';
import 'package:moravox/mise_en_page.dart';

/// Page d'essai : texte principal de x=108 à 414, interligne 12,35 ;
/// colonne de citations dans la marge gauche (x=20 à 96).
PageLue pageEssai(List<String> corps, {List<String> marge = const [], List<int> alineas = const []}) {
  final lignes = <Ligne>[];
  var y = 60.0;
  for (var i = 0; i < corps.length; i++) {
    final g = alineas.contains(i) ? 125.0 : 108.0;
    final fin = corps[i].length > 60 ? 414.0 : g + corps[i].length * 4.2;
    lignes.add(Ligne(corps[i], g, fin, y, y + 7.1, 7.1));
    y += 12.35;
  }
  var ym = 64.0;
  for (final m in marge) {
    lignes.add(Ligne(m, 96 - m.length * 3.2, 96, ym, ym + 5.4, 5.4));
    ym += 10;
  }
  return PageLue(450, 666, lignes);
}

void main() {
  testsSommaire();
  const corps = [
    'brutales : cupidité, envie, luxure, jalousie, haine. Le monde d’aujourd’hui',
    'se croit au faîte de la justice et pourtant les mêmes vices immondes sont',
    'tapis en chacun de nous, comme autrefois. Le jeu n’a pas changé.',
    'Extérieurement, on est censé y mettre les formes, mais à part soi, à moins',
    'd’être stupide, il faut apprendre à suivre le conseil de Napoléon : avoir une',
    'main de fer dans un gant de velours. Si, comme les courtisans de jadis,',
    'vous pratiquez l’art du louvoiement en apprenant à séduire, charmer, mani\u0002',
    'puler subtilement vos adversaires, vous atteindrez les sommets du pouvoir.',
    'Vous serez capable de plier les gens à votre volonté sans qu’ils s’en aper\u0002',
    'çoivent ; et si d’aventure ils le font, ils céderont et ne vous en voudront',
    'même pas.',
    'À entendre certains, le fait de jouer délibérément au jeu du pouvoir',
    '– même indirectement – est malfaisant et asocial, c’est une relique du',
    'passé. Ceux-là prétendent ne pas se compromettre à ce jeu, comme si le',
    'pouvoir ne les concernait en rien. Méfiez-vous d’eux ; car tandis qu’ils',
    'professent ouvertement cette opinion, ce sont souvent eux les plus féroces.',
  ];
  const marge = ['Les cours sont sans', 'contredit le séjour naturel', 'de la politesse.', 'Lord Chesterfield'];

  test('une citation dans la marge ne transforme pas chaque ligne en paragraphe', () {
    final s = structurer([pageEssai(corps, marge: marge, alineas: [3, 8, 11])]);
    final texte = s.phrases.join(' ');
    expect(texte, contains('manipuler subtilement'));
    expect(texte, contains('s’en aperçoivent ;'));
    expect(texte, contains('au jeu du pouvoir – même indirectement – est malfaisant'));
    expect(texte, isNot(contains('\u0002')));
    // 4 paragraphes dans le texte + la citation de marge à part.
    final fins = [for (var i = 0; i < s.phrases.length; i++) if (s.roles[i] == Role.finParagraphe) s.phrases[i]];
    expect(fins.length, lessThanOrEqualTo(6), reason: fins.join('\n'));
    expect(s.phrases.any((p) => p.startsWith('Les cours sont sans contredit')), isTrue);
    // La citation n'est pas glissée au milieu d'une phrase du texte.
    expect(s.phrases.where((p) => p.contains('Chesterfield') && p.contains('pouvoir')), isEmpty);
  });

  test('trait d’union de fin de ligne : mot coupé recollé, mot composé gardé', () {
    final s = structurer([
      pageEssai([
        'Il faut se méfier, répétait-il souvent à ceux qui l’écoutaient : « Méfiez\u0002',
        'vous des flatteurs, et des courtisans qui vous parlent extraordinaire\u0002',
        'ment bien, car ceux\u0002',
      ]),
      pageEssai([
        'là sont les plus dangereux ; c’est peut\u0002',
        'être la leçon la plus utile du livre », disait\u0002',
        'il.',
        'Une phrase pour finir la page et donner assez de lignes longues au test.',
        'Une phrase pour finir la page et donner assez de lignes longues au test.',
        'Une phrase pour finir la page et donner assez de lignes longues au test.',
      ]),
    ]);
    final texte = s.phrases.join(' ');
    expect(texte, contains('« Méfiez-vous des flatteurs'));
    expect(texte, contains('extraordinairement bien'));
    expect(texte, contains('ceux-là sont'));
    expect(texte, contains('peut-être la leçon'));
    expect(texte, contains('disait-il.'));
  });

  test('suite de phrase en haut de page : ni titre, ni nouveau paragraphe', () {
    final s = structurer([
      pageEssai([
        'Le premier paragraphe de cette page est assez long pour remplir toute la ligne.',
        'Il continue encore sur une ligne entière avant de passer à la page qui suit, du',
      ]),
      pageEssai([
        'passé.',
        'Un nouveau paragraphe commence ici avec un alinéa bien visible au début de',
        'la ligne et continue sur une seconde ligne complète pour faire bonne mesure.',
      ], alineas: [1]),
    ]);
    expect(s.roles.contains(Role.titre), isFalse);
    expect(s.phrases[1], endsWith('qui suit, du passé.'));
  });
}

/// Sommaire détaillé à la Power : « LOI n page p », titre en capitales,
/// résumé ; il continue sur la page suivante sans titre « SOMMAIRE ».
void testsSommaire() {
  Ligne ligne(String t, double x, double y, {double taille = 7.1}) =>
      Ligne(t, x, x + t.length * 4.2, y, y + taille, taille);
  PageLue pageSommaire(List<Ligne> l) => PageLue(450, 666, l);

  test('sommaire détaillé « LOI 1 page 1 » : entrées et résumés jamais lus', () {
    final p1 = pageSommaire([
      ligne('SOMMAIRE', 216, 43),
      ligne('PRÉFACE page xv', 201, 83),
      ligne('LOI 1 page 1', 216, 112, taille: 5.5),
      ligne('NE SURPASSEZ JAMAIS LE MAÎTRE', 175, 126, taille: 5.3),
      ligne('Ceux qui sont au-dessus de vous doivent toujours se sentir largement supérieurs.', 49, 139),
      ligne('Faites en sorte que vos maîtres apparaissent plus brillants qu’ils ne sont.', 49, 151),
      ligne('LOI 2 page 8', 216, 202, taille: 5.5),
      ligne('NE VOUS FIEZ PAS À VOS AMIS, UTILISEZ VOS ENNEMIS', 128, 216, taille: 5.4),
      ligne('Gardez-vous de vos amis : beaucoup vous trahiront par envie. D’autres se', 49, 229),
    ]);
    final p2 = pageSommaire([
      ligne('LOI 3 page 16', 185, 44, taille: 5.7),
      ligne('DISSIMULEZ VOS INTENTIONS', 182, 57, taille: 5.4),
      ligne('Maintenez votre entourage dans l’incertitude et le flou en ne révélant jamais', 21, 70),
      ligne('le but qui se cache derrière vos actions.', 20, 82),
    ]);
    final p3 = pageSommaire([
      ligne('PRÉFACE', 178, 41),
      for (var k = 0; k < 8; k++)
        ligne('Le sentiment de n’avoir aucun pouvoir sur les gens et les événements est très', 48, 178 + k * 12.35),
    ]);
    final s = structurer([p1, p2, p3]);
    final entrees = [for (var i = 0; i < s.phrases.length; i++) if (s.roles[i] == Role.sommaire) s.phrases[i]];
    expect(entrees, [
      'SOMMAIRE',
      'PRÉFACE',
      'LOI 1 NE SURPASSEZ JAMAIS LE MAÎTRE',
      'LOI 2 NE VOUS FIEZ PAS À VOS AMIS, UTILISEZ VOS ENNEMIS',
      'LOI 3 DISSIMULEZ VOS INTENTIONS',
    ]);
    final resumes = [for (var i = 0; i < s.phrases.length; i++) if (s.roles[i] == Role.detailSommaire) s.phrases[i]];
    expect(resumes.length, 3);
    expect(resumes[2], 'Maintenez votre entourage dans l’incertitude et le flou en ne révélant jamais le but qui se cache derrière vos actions.');
    // La préface, elle, est lue normalement.
    final iPreface = s.phrases.lastIndexOf('PRÉFACE');
    expect(s.roles[iPreface], Role.titre);
    expect(s.roles.sublist(iPreface + 1).every((r) => r < 3), isTrue);
  });
}
