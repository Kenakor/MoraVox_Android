// Test de bout en bout sur un vrai Android (émulateur) : vraie voix Siwis,
// vrai lecteur audio. On choisit des passages au doigt et on vérifie que la
// voix part exactement de la phrase touchée, puis avance sans sauter.
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moravox/donnees.dart';
import 'package:moravox/import_pdf.dart';
import 'package:moravox/lecteur.dart';
import 'package:moravox/mise_a_jour.dart';
import 'package:moravox/main.dart';
import 'package:moravox/signalement.dart';
import 'package:path/path.dart' as p;

import 'package:moravox/verif/pdf_de_test.dart';
import 'package:moravox/verif/pdf_scanne.dart';

final rapport = <String, Object>{};
final journal = <String>[];
void note(String t) {
  journal.add(t);
  // ignore: avoid_print
  print('MORAVOX-TEST $t');
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  var surfaceConvertie = false;
  Future<void> capture(WidgetTester t, String nom) async {
    if (Platform.isAndroid && !surfaceConvertie) {
      await binding.convertFlutterSurfaceToImage();
      surfaceConvertie = true;
    }
    await t.pumpAndSettle();
    await binding.takeScreenshot(nom);
  }

  Future<void> attendre(WidgetTester t, bool Function() ok, String quoi,
      {int secondes = 90}) async {
    final fin = DateTime.now().add(Duration(seconds: secondes));
    while (!ok()) {
      if (DateTime.now().isAfter(fin)) fail('Délai dépassé : $quoi');
      await t.pump(const Duration(milliseconds: 200));
    }
  }

  /// Ferme l'annonce d'un trophée si elle s'est affichée.
  Future<void> fermerDialogues(WidgetTester t) async {
    await t.pump(const Duration(milliseconds: 100));
    while (find.text('Super !').evaluate().isNotEmpty) {
      await t.tap(find.text('Super !').first);
      await t.pumpAndSettle();
      note('Annonce de trophée fermée');
    }
  }

  Future<void> toucher(WidgetTester t, Finder f) async {
    await fermerDialogues(t);
    await t.tap(f);
    await t.pump(const Duration(milliseconds: 300));
  }

  /// Fait défiler jusqu'à voir la phrase [i] puis la touche.
  Future<void> toucherPhrase(WidgetTester t, ContenuLivre c, int i, {bool long = false}) async {
    await fermerDialogues(t);
    final cible = c.phrases[i];
    for (var essai = 0; essai < 40; essai++) {
      for (final e in find.byType(RichText).evaluate()) {
        final rendu = e.renderObject! as RenderParagraph;
        final texte = rendu.text.toPlainText();
        final debut = texte.indexOf(cible);
        if (debut < 0) continue;
        final boites = rendu.getBoxesForSelection(
            TextSelection(baseOffset: debut, extentOffset: debut + cible.length));
        final pos = rendu.localToGlobal(boites.first.toRect().center);
        final hauteur = t.view.physicalSize.height / t.view.devicePixelRatio;
        if (pos.dy > 110 && pos.dy < hauteur - 320) {
          if (long) {
            await t.longPressAt(pos);
          } else {
            await t.tapAt(pos);
          }
          await t.pumpAndSettle();
          return;
        }
        // Visible mais mal placée : on la ramène vers le haut de l'écran.
        await t.drag(find.byType(Scrollable).first, Offset(0, pos.dy < 110 ? 200 : -200));
        await t.pumpAndSettle();
        break;
      }
      final visibles = find.byType(RichText).evaluate().map((e) =>
          (e.renderObject! as RenderParagraph).text.toPlainText());
      if (!visibles.any((v) => v.contains(cible))) {
        // Pas encore affichée : défiler dans le bon sens.
        final premier = RegExp(r'Phrase (\d+),').firstMatch(visibles.join(' '));
        final mCible = RegExp(r'Phrase (\d+),').firstMatch(cible);
        // Titres et sommaire : on remonte vers le début du livre.
        final versLeBas = mCible != null &&
            (premier == null || int.parse(premier.group(1)!) < int.parse(mCible.group(1)!));
        await t.drag(find.byType(Scrollable).first, Offset(0, versLeBas ? -300 : 300));
        await t.pumpAndSettle();
      }
    }
    fail('Phrase $i introuvable à l\'écran');
  }

  int indexDe(ContenuLivre c, int n) =>
      c.phrases.indexWhere((s) => s.startsWith('Phrase $n,'));

  /// Suit la voix pendant [secondes] et vérifie qu'elle avance phrase par
  /// phrase à partir de [depart], sans retour en arrière ni saut.
  Future<List<int>> ecouter(WidgetTester t, Lecteur l, int depart, int secondes) async {
    final vues = <int>[l.index];
    void suivre() {
      if (vues.last != l.index) vues.add(l.index);
    }

    l.addListener(suivre);
    final fin = DateTime.now().add(Duration(seconds: secondes));
    while (DateTime.now().isBefore(fin)) {
      await t.pump(const Duration(milliseconds: 200));
    }
    l.removeListener(suivre);
    expect(vues.first, depart, reason: 'la voix doit partir de la phrase choisie');
    for (var k = 1; k < vues.length; k++) {
      expect(vues[k], vues[k - 1] + 1, reason: 'phrases lues : $vues');
    }
    return vues;
  }

  testWidgets('choisir un passage et lire depuis lui', (t) async {
    final (donnees, lecteur) = await demarrer();
    for (final l in [...donnees.livres]) {
      await donnees.supprimerLivre(l);
    }
    final pdf = File(p.join(Directory.systemTemp.path, 'Le voyage z-lib.org.pdf'));
    await pdf.writeAsBytes(livrePdfDeTest());
    final livre = await importerPdf(donnees, pdf.path, p.basename(pdf.path), progression: (_, _) {});
    note('Livre importé : « ${livre.titre} », ${livre.nbPhrases} phrases, ${livre.nbPages} pages');
    expect(livre.titre, 'Le voyage');
    await lecteur.ouvrirLivre(livre);
    final c = lecteur.contenu!;
    expect(c.roles.where((r) => r == 3).length, nbChapitres + 1, reason: 'sommaire');
    expect(c.roles.where((r) => r == 2).length, nbChapitres, reason: 'titres');
    // Chaque phrase intacte (mots coupés en fin de ligne recollés), et la
    // citation de la marge lue à part, jamais au milieu d'une phrase.
    final lues = [for (final s in c.phrases) if (s.startsWith('Phrase ')) s];
    expect(lues.length, nbChapitres * parasParChapitre * phrasesParPara);
    for (var n = 1; n <= lues.length; n++) {
      expect(lues[n - 1], phraseDeTest(n));
    }
    expect(c.phrases.where((s) => s == 'Le sage attend son heure sans impatience.').length, nbChapitres);
    // Notes de bas de page : à part (rôle 5, jamais lues), appels ¹ retirés.
    final notes = [for (var i = 0; i < c.phrases.length; i++) if (c.roles[i] == 5) c.phrases[i]];
    expect(notes, [for (var k = 1; k <= nbChapitres; k++) noteDeBasDePage(k)]);
    note('Mise en page : ${lues.length} phrases intactes, citations de marge à part, '
        '${notes.length} notes de bas de page à part (non lues), appels de note retirés');

    await t.pumpWidget(MoraVoxApp(donnees: donnees, lecteur: lecteur));
    await t.pumpAndSettle();
    await fermerDialogues(t);
    await t.tap(find.byIcon(Icons.headphones_outlined).first);
    await t.pumpAndSettle();
    await attendre(t, () => lecteur.moteurPret, 'chargement de la voix', secondes: 180);
    note('Voix prête');
    await capture(t, '1-lecture-ouverte');

    // 1. Toucher la phrase 18 (milieu du chapitre 2) puis « Lire d'ici ».
    final i18 = indexDe(c, 18);
    await toucherPhrase(t, c, i18);
    expect(find.byKey(const Key('barre-selection')), findsOneWidget);
    expect(lecteur.enLecture, isFalse, reason: 'toucher ne lance pas la voix tout seul');
    await capture(t, '2-phrase-18-choisie');
    await toucher(t, find.byKey(const Key('lire-ici')));
    await attendre(t, () => lecteur.enLecture && !lecteur.enPreparation, 'début de la voix');
    expect(lecteur.fileAudio.first, i18, reason: 'première phrase envoyée au haut-parleur');
    final lues1 = await ecouter(t, lecteur, i18, 12);
    note('Toucher phrase 18 → lues : ${lues1.map((i) => c.phrases[i].split(',').first).toList()}');
    note('Voix Siwis : premier son ${(lecteur.delaiPremierSon?.inMilliseconds ?? -1) / 1000} s après « Lire d\'ici », '
        'calcul ${(lecteur.secondesAudio / lecteur.secondesCalcul).toStringAsFixed(1)} fois plus rapide que la lecture');
    rapport['passage1'] = lues1;
    await capture(t, '3-lecture-depuis-18');

    // 2. Pendant la lecture, choisir la phrase 5 (plus haut) : la voix
    //    continue jusqu'à « Lire d'ici », puis repart de la 5.
    final i5 = indexDe(c, 5);
    await toucherPhrase(t, c, i5);
    final avant = lecteur.index;
    await t.pump(const Duration(seconds: 2));
    expect(lecteur.index, greaterThanOrEqualTo(avant), reason: 'un toucher ne coupe pas la voix');
    expect(lecteur.index > i18 - 1, isTrue);
    await capture(t, '4-phrase-5-choisie-pendant-lecture');
    await toucher(t, find.byKey(const Key('lire-ici')));
    await attendre(t, () => lecteur.index == i5 && lecteur.enLecture && !lecteur.enPreparation,
        'reprise à la phrase 5');
    expect(lecteur.fileAudio.first, i5);
    final lues2 = await ecouter(t, lecteur, i5, 10);
    note('Toucher phrase 5 pendant la lecture → lues : ${lues2.map((i) => c.phrases[i].split(',').first).toList()}');
    rapport['passage2'] = lues2;

    // 3. Changements rapides : trois choix en une seconde, seul le dernier compte.
    for (final n in [30, 9, 41]) {
      lecteur.lire(indexDe(c, n));
      await t.pump(const Duration(milliseconds: 300));
    }
    final i41 = indexDe(c, 41);
    await attendre(t, () => lecteur.enLecture && !lecteur.enPreparation && lecteur.fileAudio.isNotEmpty,
        'lecture après choix rapides');
    expect(lecteur.fileAudio.first, i41, reason: 'file : ${lecteur.fileAudio}');
    final lues3 = await ecouter(t, lecteur, i41, 8);
    note('Choix rapides 30 → 9 → 41 → lues : ${lues3.map((i) => c.phrases[i].split(',').first).toList()}');
    rapport['rapides'] = lues3;

    // 4. Pause puis ▶ : reprend à la même phrase.
    await toucher(t, find.byKey(const Key('bouton-lecture')));
    await t.pumpAndSettle();
    final enPause = lecteur.index;
    expect(lecteur.enLecture, isFalse);
    await t.pump(const Duration(seconds: 2));
    await toucher(t, find.byKey(const Key('bouton-lecture')));
    await attendre(t, () => lecteur.enLecture && !lecteur.enPreparation, 'reprise après pause');
    expect(lecteur.fileAudio.first, enPause);
    note('Pause sur ${c.phrases[enPause].split(',').first} → reprise au même endroit');

    // 5. Sommaire : toucher « Chapitre 3 » choisit le titre du chapitre 3.
    await toucher(t, find.byKey(const Key('bouton-lecture')));
    await t.pumpAndSettle();
    final entree = c.phrases.indexWhere((s) => s.startsWith('Chapitre 3'));
    expect(c.roles[entree], 3);
    // Remonter tout en haut pour toucher l'entrée du sommaire (pas le titre).
    for (var k = 0; k < 15; k++) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, 400));
      await t.pumpAndSettle();
    }
    await toucherPhrase(t, c, entree);
    await capture(t, '5-sommaire-chapitre-3');
    await toucher(t, find.byKey(const Key('lire-ici')));
    await attendre(t, () => lecteur.enLecture && !lecteur.enPreparation, 'lecture du chapitre 3');
    final titre3 = lecteur.fileAudio.first;
    expect(c.roles[titre3], 2, reason: 'doit lire le titre du chapitre, pas le sommaire');
    expect(c.phrases[titre3], startsWith('Chapitre 3'));
    final lues5 = await ecouter(t, lecteur, titre3, 8);
    note('Sommaire « Chapitre 3 » → lues : ${lues5.map((i) => c.phrases[i].split(',').first).toList()}');
    await capture(t, '6-lecture-chapitre-3');
    await lecteur.arreter();
    await t.pumpAndSettle();

    // 6. Mode « page d'origine » : la vraie page du PDF suit la voix, et
    //    « Lire cette page » part du haut de la page affichée.
    await toucher(t, find.byKey(const Key('mode-page')));
    for (var k = 0; k < 20; k++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.byKey(const Key('pages-pdf')), findsOneWidget);
    lecteur.lire(indexDe(c, 12)); // dernière phrase de la page 2
    await attendre(t, () => lecteur.pageCourante == 3 && lecteur.enLecture, 'passage à la page 3', secondes: 60);
    for (var k = 0; k < 10; k++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Page 3 · lue en ce moment'), findsOneWidget, reason: 'la page suit la voix');
    await capture(t, '9-page-origine-suit-la-voix');
    await t.fling(find.byKey(const Key('pages-pdf')), const Offset(-400, 0), 1500);
    for (var k = 0; k < 10; k++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    final affichee = int.parse(RegExp(r'Page (\d+) sur').firstMatch(
        (find.textContaining(' sur ').evaluate().first.widget as Text).data!)!.group(1)!);
    expect(affichee, greaterThan(3));
    await capture(t, '10-page-origine-feuilletee');
    await toucher(t, find.byKey(const Key('lire-cette-page')));
    await attendre(t, () => lecteur.enLecture && !lecteur.enPreparation && lecteur.fileAudio.isNotEmpty,
        'lecture de la page feuilletée');
    expect(c.pages[lecteur.fileAudio.first], affichee);
    note('Mode page d\'origine : la page suit la voix (page 3), « Lire cette page » sur la page $affichee '
        '→ lit « ${c.phrases[lecteur.fileAudio.first].split(',').first} »');
    await lecteur.arreter();
    await toucher(t, find.byKey(const Key('mode-page')));
    await t.pumpAndSettle();

    // 7. Livre importé avec une ancienne version de l'analyse : l'appli le
    //    réanalyse toute seule à l'ouverture, en gardant la position et le
    //    carnet sur la même phrase.
    final pdf2 = File(p.join(Directory.systemTemp.path, 'Ancien format.pdf'));
    await pdf2.writeAsBytes(livrePdfDeTest());
    final ancien = await importerPdf(donnees, pdf2.path, p.basename(pdf2.path), progression: (_, _) {});
    final bon = await donnees.contenu(ancien);
    // Contenu « ancienne version » : une ligne par paragraphe, comme le bug.
    final morceaux = <String>[], pagesM = <int>[], rolesM = <int>[];
    for (var k = 0; k < bon.phrases.length; k++) {
      final mots = bon.phrases[k].split(' ');
      final m = mots.length ~/ 2;
      for (final bout in [mots.sublist(0, m).join(' '), mots.sublist(m).join(' ')]) {
        if (bout.isEmpty) continue;
        morceaux.add(bout);
        pagesM.add(bon.pages[k]);
        rolesM.add(1);
      }
    }
    final i30 = morceaux.indexWhere((x) => x.startsWith('Phrase 30,'));
    ancien
      ..formatImport = 2
      ..position = i30
      ..nbPhrases = morceaux.length;
    await donnees.ajouterLivre(ancien, ContenuLivre(morceaux, pagesM, rolesM));
    await donnees.ajouterNote(Note(
        id: 'note-test', type: TypeNote.citation, texte: morceaux[i30], livreId: ancien.id,
        titreLivre: ancien.titre, phrase: i30, page: pagesM[i30], date: DateTime.now()));
    expect(miseAJourLivres!.aJour(ancien), isFalse);
    final ouverture = lecteur.ouvrirLivre(ancien);
    await t.pump(const Duration(milliseconds: 300));
    if (find.byKey(const Key('mise-a-jour')).evaluate().isNotEmpty) {
      await capture(t, '7-mise-a-jour-automatique');
    }
    await ouverture;
    await t.pumpAndSettle();
    final c2 = lecteur.contenu!;
    expect(ancien.formatImport, greaterThanOrEqualTo(3));
    expect(c2.phrases.where((x) => x.startsWith('Phrase ')).length, nbChapitres * parasParChapitre * phrasesParPara);
    expect(c2.phrases[lecteur.index], startsWith('Phrase 30,'), reason: 'position gardée');
    final noteApres = donnees.carnet.firstWhere((n) => n.id == 'note-test');
    expect(c2.phrases[noteApres.phrase!], startsWith('Phrase 30,'), reason: 'carnet recalé');
    note('Ancien format réanalysé tout seul : ${morceaux.length} morceaux → ${c2.phrases.length} phrases, '
        'position et carnet toujours sur « Phrase 30 »');
    await capture(t, '8-apres-mise-a-jour');

    // 8. Signaler un passage mal lu : appui long → « Signaler » → type →
    //    enregistré avec les lignes brutes de la page (pour le corriger).
    await lecteur.ouvrirLivre(livre);
    await t.pumpAndSettle();
    final i9 = indexDe(c, 9);
    await toucherPhrase(t, c, i9, long: true);
    await toucher(t, find.byKey(const Key('signaler')));
    await t.pumpAndSettle();
    await toucher(t, find.byKey(const Key('type-prononciation')));
    await capture(t, '11-signaler-un-passage');
    await toucher(t, find.byKey(const Key('signaler-ok')));
    await attendre(t, () => File(p.join(donnees.dossier.path, 'signalements.json')).existsSync(),
        'enregistrement du signalement', secondes: 30);
    final sig = await lireSignalements(donnees);
    expect(sig.length, 1);
    expect(sig.first['type'], 'prononciation');
    expect((sig.first['phrase'] as Map)['texte'], phraseDeTest(9));
    final lignesBrutes = [for (final pg in sig.first['pages'] as List) ...(pg['lignes'] as List)];
    expect(lignesBrutes.length, greaterThan(10));
    note('Signalement enregistré : phrase « ${phraseDeTest(9).split(',').first} », type prononciation, '
        '${(sig.first['pages'] as List).length} pages brutes (${lignesBrutes.length} lignes) jointes');
    await effacerSignalements(donnees);

    // 9. Voix d'homme (Tom) choisie dans Réglages : elle se charge et lit.
    await lecteur.arreter();
    await toucher(t, find.byIcon(Icons.tune_outlined).first);
    await t.pumpAndSettle();
    await toucher(t, find.byKey(const Key('voix-tom')));
    await attendre(t, () => lecteur.moteurPret && lecteur.moteur.voix.id == 'tom', 'chargement de Tom', secondes: 180);
    expect(donnees.reglages.voix, 'tom');
    await capture(t, '12-voix-tom-choisie');
    lecteur.secondesAudio = 0;
    lecteur.secondesCalcul = 0;
    await lecteur.ouvrirLivre(livre);
    final i20 = indexDe(c, 20);
    lecteur.lire(i20);
    await t.pump(const Duration(milliseconds: 300));
    final vuesTom = await ecouter(t, lecteur, i20, 10);
    expect(vuesTom.length, greaterThanOrEqualTo(2), reason: 'Tom doit lire plusieurs phrases');
    note('Voix Tom : lues ${vuesTom.map((i) => c.phrases[i].split(',').first).toList()}, premier son '
        '${(lecteur.delaiPremierSon?.inMilliseconds ?? -1) / 1000} s, calcul '
        '${(lecteur.secondesAudio / lecteur.secondesCalcul).toStringAsFixed(1)} fois plus rapide que la lecture');
    await lecteur.arreter();
    await lecteur.changerVoix('siwis');

    // 10. PDF scanné (pages en images, sans texte) : lu par OCR hors ligne.
    final scan = File(p.join(Directory.systemTemp.path, 'Le voyage scanné.pdf'));
    await scan.writeAsBytes(await versionScannee(livrePdfDeTest()));
    final chrono = Stopwatch()..start();
    final livreScan = await importerPdf(donnees, scan.path, p.basename(scan.path), progression: (_, _) {});
    chrono.stop();
    final cs = await donnees.contenu(livreScan);
    final attendues = [for (var n = 1; n <= nbChapitres * parasParChapitre * phrasesParPara; n++) phraseDeTest(n)];
    final exactes = attendues.where(cs.phrases.contains).length;
    final motsAttendus = attendues.join(' ').split(' ');
    final motsLus = cs.phrases.where((x) => x.startsWith('Phrase')).join(' ').split(' ').toSet();
    final motsBons = motsAttendus.where(motsLus.contains).length;
    final titresScan = [for (var i = 0; i < cs.phrases.length; i++) if (cs.roles[i] == 2) cs.phrases[i]];
    note('PDF scanné lu par OCR en ${(chrono.elapsedMilliseconds / 1000).toStringAsFixed(1)} s '
        '(${livreScan.nbPages} pages) : $exactes/${attendues.length} phrases exactes, '
        '${(100 * motsBons / motsAttendus.length).toStringAsFixed(1)} % des mots, ${titresScan.length} titres');
    expect(motsBons / motsAttendus.length, greaterThan(0.9), reason: 'OCR : phrases lues ${cs.phrases}');
    for (var k = 1; k <= nbChapitres; k++) {
      expect(titresScan.any((x) => x.startsWith('Chapitre $k')), isTrue, reason: 'titre du chapitre $k sur le scan');
    }
    await lecteur.ouvrirLivre(livreScan);
    await t.pumpAndSettle();
    await toucher(t, find.byIcon(Icons.headphones_outlined).first);
    await t.pumpAndSettle();
    await capture(t, '13-pdf-scanne-lu');
    final dejaLu = File(fichierOcr(livreScan.fichierPdf));
    expect(dejaLu.existsSync(), isTrue, reason: 'OCR gardé pour les réanalyses');

    // 11. « Réanalyser tous les livres » marche aussi pour un livre déjà
    //     mis à jour pendant la session (bug trouvé à l'inspection).
    ancien.formatImport = 0;
    await donnees.sauverLivres();
    await miseAJourLivres!.tout();
    expect(ancien.formatImport, versionAnalyse, reason: 'le livre déjà mis à jour doit être réanalysé à nouveau');
    note('Réanalyser tous les livres : relance bien un livre déjà mis à jour dans la session');

    // 12. Changements de voix très rapides : la dernière choisie gagne.
    final r1 = lecteur.changerVoix('tom');
    final r2 = lecteur.changerVoix('siwis');
    final r3 = lecteur.changerVoix('tom');
    await Future.wait([r1, r2, r3]);
    await attendre(t, () => lecteur.moteurPret, 'voix après changements rapides', secondes: 180);
    expect(lecteur.moteur.voix.id, 'tom', reason: 'la dernière voix touchée doit gagner');
    expect(donnees.reglages.voix, 'tom');
    lecteur.lire(0);
    await attendre(t, () => lecteur.enLecture && !lecteur.enPreparation, 'lecture après changements rapides', secondes: 60);
    await lecteur.arreter();
    await lecteur.changerVoix('siwis');
    note('Trois changements de voix en rafale : la dernière (Tom) est bien celle qui parle');

    rapport['journal'] = journal;
    // Garder les captures déjà rangées dans reportData par takeScreenshot.
    binding.reportData = {...?binding.reportData, ...rapport};
  });
}
