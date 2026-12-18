// Toucher une phrase doit lancer la lecture exactement depuis elle.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moravox/donnees.dart';
import 'package:moravox/ecrans/lecture.dart';
import 'package:moravox/lecteur.dart';
import 'package:moravox/theme.dart';

class FauxLecteur extends Lecteur {
  FauxLecteur(super.donnees);
  final lectures = <int>[];
  @override
  Future<void> lire(int depuis) async {
    lectures.add(depuis);
    index = depuis;
    enLecture = true;
    notifyListeners();
  }

  @override
  void pause() {
    enLecture = false;
    notifyListeners();
  }
}

/// Un faux livre : sommaire, titres et paragraphes de 3 à 5 phrases.
ContenuLivre livreDeTest() {
  final phrases = <String>[], pages = <int>[], roles = <int>[];
  void ajoute(String t, int role, int page) {
    phrases.add(t);
    roles.add(role);
    pages.add(page);
  }

  ajoute('Table des matières', 3, 1);
  for (var ch = 1; ch <= 6; ch++) {
    ajoute('Chapitre $ch. Le voyage numéro $ch', 3, 1);
  }
  for (var ch = 1; ch <= 6; ch++) {
    ajoute('Chapitre $ch. Le voyage numéro $ch', 2, ch + 1);
    for (var para = 1; para <= 3; para++) {
      final n = 3 + (ch + para) % 3;
      for (var k = 1; k <= n; k++) {
        ajoute('Phrase $k du paragraphe $para au chapitre $ch, avec assez de mots pour remplir une ligne entière.',
            k == n ? 1 : 0, ch + 1);
      }
    }
  }
  return ContenuLivre(phrases, pages, roles);
}

/// Position à l'écran du milieu de la phrase [i].
Offset centreDePhrase(WidgetTester t, ContenuLivre c, int i) {
  final cible = c.phrases[i];
  for (final e in find.byType(RichText).evaluate()) {
    final rendu = e.renderObject! as RenderParagraph;
    final texte = rendu.text.toPlainText();
    // Le titre et son entrée de sommaire ont le même texte : on prend le bon bloc.
    final debut = texte.indexOf(cible);
    if (debut < 0) continue;
    final rect = rendu
        .getBoxesForSelection(TextSelection(baseOffset: debut, extentOffset: debut + cible.length))
        .first
        .toRect();
    return rendu.localToGlobal(rect.center);
  }
  throw StateError('Phrase $i non affichée');
}

Future<FauxLecteur> ouvrir(WidgetTester t, ContenuLivre c) async {
  t.view.physicalSize = const Size(1080, 2340);
  t.view.devicePixelRatio = 2.6;
  final d = Donnees();
  final l = FauxLecteur(d)
    ..moteurPret = true
    ..livre = Livre(id: 'x', titre: 'Livre test', fichierPdf: 'x.pdf', ajoute: DateTime(2026), nbPages: 7, nbPhrases: c.phrases.length)
    ..contenu = c
    ..index = 0;
  await t.pumpWidget(MaterialApp(
      theme: themeMoraVox(false),
      home: EcranLecture(donnees: d, lecteur: l, allerABibliotheque: () {})));
  await t.pumpAndSettle();
  return l;
}

void main() {
  testWidgets('chaque phrase du livre, en faisant défiler', (t) async {
    final c = livreDeTest();
    final l = await ouvrir(t, c);
    var testees = 0;
    for (var i = 0; i < c.phrases.length; i++) {
      if (c.roles[i] == 3) continue;
      Offset? pos;
      for (var essai = 0; essai < 12 && pos == null; essai++) {
        try {
          final p = centreDePhrase(t, c, i);
          if (p.dy >= 90 && p.dy <= 650) pos = p;
        } catch (_) {}
        if (pos == null) {
          await t.drag(find.byType(Scrollable).first, const Offset(0, -250));
          await t.pumpAndSettle();
        }
      }
      expect(pos, isNotNull, reason: 'phrase $i introuvable');
      await t.tapAt(pos!);
      await t.pumpAndSettle();
      expect(find.byKey(const Key('barre-selection')), findsOneWidget, reason: 'phrase $i');
      await t.tap(find.byKey(const Key('lire-ici')));
      await t.pumpAndSettle();
      expect(l.lectures.last, i, reason: 'toucher la phrase $i');
      l.pause();
      testees++;
    }
    expect(testees, c.roles.where((r) => r != 3).length);
  });

  testWidgets('pendant la lecture, toucher ne coupe pas la voix', (t) async {
    final c = livreDeTest();
    final l = await ouvrir(t, c);
    l.lire(10);
    await t.pumpAndSettle();
    final avant = l.lectures.length;
    final i = 9;
    await t.tapAt(centreDePhrase(t, c, i));
    await t.pumpAndSettle();
    expect(l.lectures.length, avant, reason: 'un simple toucher ne relance pas');
    // ▶ part du passage choisi.
    await t.tap(find.byKey(const Key('bouton-lecture')));
    await t.pumpAndSettle();
    expect(l.lectures.last, i);
  });

  testWidgets('toucher une entrée du sommaire choisit le chapitre', (t) async {
    final c = livreDeTest();
    final l = await ouvrir(t, c);
    final entree = 3; // « Chapitre 3 » dans le sommaire
    await t.tapAt(centreDePhrase(t, c, entree));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('lire-ici')));
    await t.pumpAndSettle();
    final cible = l.lectures.last;
    expect(c.roles[cible], 2);
    expect(c.phrases[cible], c.phrases[entree]);
  });
}
