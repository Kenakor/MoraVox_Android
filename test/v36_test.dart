import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moravox/donnees.dart';
import 'package:moravox/ecrans/bibliotheque.dart';
import 'package:moravox/ecrans/commun.dart';
import 'package:moravox/ecrans/lecture.dart';
import 'package:moravox/import_pdf.dart';
import 'package:moravox/lecteur.dart';
import 'package:moravox/sauvegarde.dart';
import 'package:moravox/theme.dart';
import 'package:moravox/verif/verif_publication.dart' show passageVersTitre;

import 'choisir_passage_test.dart' show ouvrir, livreDeTest;

void main() {
  late Directory dossier;
  setUp(() => dossier = Directory.systemTemp.createTempSync('moravox'));
  tearDown(() => dossier.deleteSync(recursive: true));

  Future<Donnees> neuf([Directory? d]) async {
    final donnees = Donnees();
    await donnees.chargerDepuis(d ?? dossier);
    return donnees;
  }

  Future<Livre> livre(Donnees d, String id, {String contenuPdf = 'pdf', int phrases = 100}) async {
    final f = File('${d.dossierLivres.path}/$id.pdf')..writeAsStringSync(contenuPdf);
    final l = Livre(id: id, titre: 'Livre $id', fichierPdf: f.path, ajoute: DateTime(2026), nbPages: 9, nbPhrases: phrases);
    await d.ajouterLivre(l, ContenuLivre(List.filled(phrases, 'x'), List.filled(phrases, 9), List.filled(phrases, 0)));
    return l;
  }

  Note note(String id, {String? livreId, int? phrase}) => Note(
      id: id, type: TypeNote.citation, texte: 'texte $id', livreId: livreId, titreLivre: 'T', phrase: phrase, date: DateTime(2026));

  group('fichier abîmé', () {
    test('la copie de secours prend le relais', () async {
      final d = await neuf();
      await d.ajouterNote(note('a'));
      await d.ajouterNote(note('b'));
      File('${dossier.path}/carnet.json').writeAsStringSync('[{"id":');
      final d2 = await neuf();
      expect(d2.carnet.map((n) => n.id), ['a']); // l'avant-dernière version
      expect(File('${dossier.path}/carnet.json.abime').existsSync(), isTrue);
      await d2.ajouterNote(note('c'));
      expect((await neuf()).carnet.length, 2);
    });

    test('arrêt entre les deux renommages', () async {
      final d = await neuf();
      await d.ajouterNote(note('a'));
      File('${dossier.path}/carnet.json').renameSync('${dossier.path}/carnet.json.bak');
      expect((await neuf()).carnet.length, 1);
    });

    test('une entrée abîmée ne fait pas perdre les autres', () async {
      final d = await neuf();
      await d.ajouterNote(note('a'));
      final f = File('${dossier.path}/carnet.json');
      f.writeAsStringSync(jsonEncode([{'id': 1}, ...jsonDecode(f.readAsStringSync()) as List]));
      expect((await neuf()).carnet.single.id, 'a');
    });

    test('liste des livres perdue : refaite depuis les fichiers', () async {
      final d = await neuf();
      await livre(d, 'un');
      File('${dossier.path}/livres.json').writeAsStringSync('');
      final bak = File('${dossier.path}/livres.json.bak');
      if (bak.existsSync()) bak.deleteSync();
      final d2 = await neuf();
      expect(d2.livres.single.id, 'un');
      expect(d2.livres.single.nbPhrases, 100);
    });
  });

  test('un titre choisi à la main reste tel quel après redémarrage', () async {
    final d = await neuf();
    final l = await livre(d, 'un');
    l
      ..titre = 'Tome (2)'
      ..titreChoisi = true;
    await d.sauverLivres();
    expect((await neuf()).livres.single.titre, 'Tome (2)');
  });

  test('le record passe les changements d\'heure', () async {
    final d = await neuf();
    d.ecoute = {
      for (var j = 25; j <= 31; j++) '2026-03-$j': 100,
      for (var j = 24; j <= 28; j++) '2026-10-$j': 100,
    };
    expect(d.record, 7);
  });

  test('doublon : même contenu refusé, même taille mais autre contenu accepté', () async {
    final d = await neuf();
    final l = await livre(d, 'un', contenuPdf: 'abcdef');
    final a = File('${dossier.path}/a')..writeAsStringSync('abcdef');
    final b = File('${dossier.path}/b')..writeAsStringSync('abcdeX');
    expect((await chercherDoublon(d, a.path))?.id, l.id);
    expect(await chercherDoublon(d, b.path), isNull);
  });

  group('sauvegarde', () {
    test('appli neuve : notes et statistiques rendues, position au réimport', () async {
      final d = await neuf();
      final l = await livre(d, 'ancien', contenuPdf: 'le pdf');
      l
        ..position = 42
        ..titre = 'Mon titre'
        ..titreChoisi = true;
      await d.ajouterNote(note('n', livreId: 'ancien', phrase: 17));
      d.ecoute = {'2026-12-01': 600};
      final texte = jsonEncode(await creerSauvegarde(d));

      final autre = Directory('${dossier.path}/neuf')..createSync();
      final d2 = await neuf(autre);
      final r = await restaurer(d2, texte);
      expect((r.notes, r.positions, r.enAttente), (1, 0, 1));
      expect(d2.ecoute['2026-12-01'], 600);
      final l2 = await livre(d2, 'nouveau', contenuPdf: 'le pdf');
      await appliquerAttente(d2, l2);
      expect((l2.position, l2.titre), (42, 'Mon titre'));
      expect((d2.carnet.single.livreId, d2.carnet.single.phrase), ('nouveau', 17));
      expect(await d2.lireAttente(), isEmpty);
      // Restaurer deux fois ne double rien.
      expect((await restaurer(d2, texte)).notes, 0);
      expect(d2.carnet.length, 1);
    });

    test('ne recule jamais une lecture en cours', () async {
      final d = await neuf();
      final l = await livre(d, 'un')..position = 10;
      final texte = jsonEncode(await creerSauvegarde(d));
      l.position = 60;
      await restaurer(d, texte);
      expect(l.position, 60);
    });

    test('mauvais fichier : refusé, rien ne change', () async {
      final d = await neuf();
      await d.ajouterNote(note('a'));
      for (final t in ['bonjour', '[]', '{"format":"moravox-sauvegarde"}', '{"format":"moravox-sauvegarde","carnet":[{"id":3}]}']) {
        await expectLater(restaurer(d, t), throwsFormatException);
      }
      expect(d.carnet.length, 1);
    });
  });

  test('export du carnet : par livre, dans l\'ordre du texte', () {
    final t = carnetEnTexte([note('b', phrase: 9), note('a', phrase: 2)]);
    expect(t.indexOf('texte a'), lessThan(t.indexOf('texte b')));
  });

  test('tri et recherche sans accents', () {
    Livre l(String t, int pos) =>
        Livre(id: t, titre: t, fichierPdf: '', ajoute: DateTime(2026), nbPages: 1, nbPhrases: 10, position: pos);
    final livres = [l('Zadig', 1), l('Éthique', 9), l('Candide', 5)];
    expect(trierLivres(livres, 'titre').map((x) => x.titre), ['Candide', 'Éthique', 'Zadig']);
    expect(trierLivres(livres, 'progression').first.titre, 'Éthique');
    expect(sansAccents('Éthique'), 'ethique');
  });

  test('changement de chapitre', () {
    final c = ContenuLivre(List.filled(6, 'x'), List.filled(6, 1), [2, 2, 0, 1, 2, 0]);
    expect(Lecteur.changeDeChapitre(c, 0, 1), isFalse); // titre sur deux lignes
    expect(Lecteur.changeDeChapitre(c, 3, 4), isTrue);
    expect(Lecteur.changeDeChapitre(c, 4, 5), isFalse);
  });

  test('changement de chapitre par-dessus une note de bas de page', () {
    final c = ContenuLivre(List.filled(6, 'x'), List.filled(6, 1), [3, 2, 0, 1, 5, 2]);
    expect(passageVersTitre(c), (3, 5));
    expect(Lecteur.changeDeChapitre(c, 3, 5), isTrue);
  });

  testWidgets('minuterie : réglée, affichée, annulée', (t) async {
    final l = await ouvrir(t, livreDeTest());
    await t.tap(find.byKey(const Key('minuterie')));
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.tap(find.byKey(const Key('minuterie-15')));
    await t.pumpAndSettle();
    expect(find.textContaining('Arrêt à'), findsOneWidget);
    l.enLecture = true;
    await t.pump(const Duration(minutes: 15));
    expect(l.enLecture, isFalse);
    expect(l.minuterieActive, isFalse);
    await t.tap(find.byKey(const Key('minuterie')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('minuterie-chapitre')));
    await t.pumpAndSettle();
    expect(find.text('Arrêt au prochain titre'), findsOneWidget);
    l.annulerMinuterie();
    await t.pumpAndSettle();
    expect(find.text('Arrêt au prochain titre'), findsNothing);
  });

  testWidgets('petit écran, grand texte : barre de lecture sans débordement', (t) async {
    await ouvrir(t, livreDeTest());
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    await t.pumpAndSettle();
    expect(find.byType(EcranLecture), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('bibliothèque : tri au menu', (t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.6;
    final d = Donnees()
      ..livres = [
        for (final x in ['B', 'A'])
          Livre(id: x, titre: x, fichierPdf: '/absent/$x.pdf', ajoute: DateTime(2026), nbPages: 1, nbPhrases: 9)
      ];
    await t.pumpWidget(MaterialApp(
        theme: themeMoraVox(false),
        home: EcranBibliotheque(donnees: d, lecteur: Lecteur(d), allerALecture: () {})));
    await t.pump();
    expect(find.byKey(const Key('tri')), findsOneWidget);
  });
}
