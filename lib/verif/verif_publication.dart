// Contrôle de l'APK de publication, lancé sur l'émulateur avant toute mise
// en ligne (adb shell am start ... --es verif <numéro de version>).
// Il passe par le vrai code de l'appli publiée (R8, signature, plugins) :
// import d'un PDF texte et d'un PDF scanné, lecture à voix haute, changement
// de voix, numéro de version. Chaque étape écrit « MORAVOX-VERIF » dans le
// journal Android ; la dernière ligne dit OK ou ÉCHEC.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../donnees.dart';
import '../import_pdf.dart';
import '../lecteur.dart';
import '../mise_a_jour.dart';
import '../sauvegarde.dart';
import 'pdf_de_test.dart';
import 'pdf_scanne.dart';

const _canal = MethodChannel('moravox/verif');

Future<String?> verificationDemandee() async {
  try {
    return await _canal.invokeMethod<String>('demande');
  } catch (_) {
    return null;
  }
}

void _dire(String s) => print('MORAVOX-VERIF $s');

Future<void> _attendre(bool Function() ok, String quoi, {int secondes = 120}) async {
  final fin = DateTime.now().add(Duration(seconds: secondes));
  while (!ok()) {
    if (DateTime.now().isAfter(fin)) throw 'délai dépassé : $quoi';
    await Future.delayed(const Duration(milliseconds: 200));
  }
}

/// Première phrase lue suivie (notes non lues à part) d'un titre.
(int, int) passageVersTitre(ContenuLivre c) {
  for (var i = 0; i < c.phrases.length; i++) {
    if (c.roles[i] >= 2) continue;
    var k = i + 1;
    while (k < c.phrases.length && c.roles[k] >= 3) {
      k++;
    }
    if (k < c.phrases.length && c.roles[k] == 2) return (i, k);
  }
  throw 'aucun titre après du texte';
}

Future<void> verifierPublication(String versionAttendue, Donnees donnees, Lecteur lecteur) async {
  var etape = 'départ';
  try {
    etape = 'numéro de version';
    const version = String.fromEnvironment('VERSION', defaultValue: 'test');
    if (version != versionAttendue) throw 'version $version au lieu de $versionAttendue';
    _dire('Version affichée dans Réglages : $version');

    etape = 'voix Siwis';
    await _attendre(() => lecteur.moteurPret, 'chargement de la voix', secondes: 240);
    _dire('Voix ${lecteur.moteur.voix.nom} prête');

    final dossier = Directory.systemTemp.path;
    etape = 'import PDF texte';
    final pdf = File(p.join(dossier, 'Verification texte.pdf'))..writeAsBytesSync(livrePdfDeTest());
    var livre = await importerPdf(donnees, pdf.path, 'Verification texte.pdf', progression: (_, _) {});
    final c = await donnees.contenu(livre);
    final intactes = List.generate(48, (i) => phraseDeTest(i + 1)).where(c.phrases.contains).length;
    if (intactes < 45) throw 'seulement $intactes phrases sur 48 retrouvées';
    _dire('Import PDF texte : ${c.phrases.length} phrases, $intactes/48 intactes');

    etape = 'refus des doublons';
    try {
      await importerPdf(donnees, pdf.path, 'Copie.pdf', refuserDoublon: true, progression: (_, _) {});
      throw 'le même PDF a été importé deux fois';
    } on LivreDejaPresent catch (e) {
      if (e.livre.id != livre.id) throw 'mauvais livre signalé';
    }
    _dire('Même PDF importé une 2e fois : refusé');

    etape = 'import PDF scanné (OCR)';
    final scan = File(p.join(dossier, 'Verification scan.pdf'))
      ..writeAsBytesSync(await versionScannee(livrePdfDeTest()));
    final t0 = DateTime.now();
    final livreScan = await importerPdf(donnees, scan.path, 'Verification scan.pdf', progression: (_, _) {});
    final cs = await donnees.contenu(livreScan);
    final mots = cs.phrases.join(' ').split(RegExp(r'\s+')).toSet();
    final attendus = List.generate(48, (i) => phraseDeTest(i + 1)).join(' ').split(RegExp(r'\s+'));
    final reconnus = attendus.where(mots.contains).length / attendus.length;
    if (reconnus < 0.9) throw 'OCR : ${(reconnus * 100).toStringAsFixed(1)} % des mots seulement';
    _dire('Import PDF scanné : ${(reconnus * 100).toStringAsFixed(1)} % des mots, '
        '${DateTime.now().difference(t0).inSeconds} s');

    etape = 'gros livre pendant une réanalyse';
    // Comme chez Kena : un livre de 460 pages importé pendant qu'un autre
    // (avec pages-images) est réanalysé en arrière-plan.
    final reanalyse = miseAJourLivres!.forcer(livreScan);
    final gros = File(p.join(dossier, 'Verification gros livre.pdf'))
      ..writeAsBytesSync(livrePdfDeTest(chapitres: 460));
    final t1 = DateTime.now();
    final livreGros = await importerPdf(donnees, gros.path, 'Verification gros livre.pdf', progression: (_, _) {})
        .timeout(const Duration(minutes: 8));
    await reanalyse.timeout(const Duration(minutes: 3));
    final cg = await donnees.contenu(livreGros);
    if (livreGros.nbPages != 461 || cg.phrases.length < 460 * 12) {
      throw 'gros livre incomplet : ${livreGros.nbPages} pages, ${cg.phrases.length} phrases';
    }
    if (livreScan.formatImport != versionAnalyse) throw 'la réanalyse en parallèle n\'a pas abouti';
    _dire('Gros livre (461 pages) importé en ${DateTime.now().difference(t1).inSeconds} s '
        'pendant la réanalyse d\'un livre scanné : ${cg.phrases.length} phrases');

    Future<void> lireUnPeu(String voix) async {
      await lecteur.ouvrirLivre(livre);
      await _attendre(() => lecteur.contenu != null, 'ouverture du livre');
      final depart = c.phrases.indexWhere((s) => s.startsWith('Phrase 10,'));
      lecteur.lire(depart);
      await _attendre(() => lecteur.enLecture && !lecteur.enPreparation, 'début de la voix $voix', secondes: 60);
      await _attendre(() => lecteur.index > depart, 'passage à la phrase suivante ($voix)', secondes: 60);
      await lecteur.arreter();
      _dire('Lecture avec $voix : la voix avance de phrase en phrase');
    }

    etape = 'lecture Siwis';
    await lireUnPeu('Siwis');
    etape = 'minuterie de sommeil';
    lecteur.lire(c.phrases.indexWhere((s) => s.startsWith('Phrase 10,')));
    await _attendre(() => lecteur.enLecture && !lecteur.enPreparation, 'voix avant minuterie', secondes: 60);
    lecteur.programmerArret(const Duration(seconds: 3));
    await _attendre(() => !lecteur.enLecture && !lecteur.minuterieActive, 'arrêt par la minuterie', secondes: 20);
    _dire('Minuterie : la lecture s\'arrête toute seule');
    // Un titre, et la dernière phrase lue avant lui (une note de bas de page,
    // jamais lue, peut les séparer).
    final (avantTitre, finChapitre) = passageVersTitre(c);
    lecteur.lire(avantTitre);
    lecteur.programmerFinChapitre();
    await _attendre(() => !lecteur.enLecture && lecteur.index == finChapitre, 'arrêt au titre suivant', secondes: 60);
    _dire('Minuterie : arrêt au titre suivant');

    etape = 'sauvegarde et restauration';
    final placeAvant = lecteur.index;
    final copie = jsonEncode(await creerSauvegarde(donnees));
    await lecteur.arreter();
    await donnees.supprimerLivre(livre);
    lecteur.fermerLivreSiSupprime();
    await restaurer(donnees, copie);
    livre = await importerPdf(donnees, pdf.path, 'Verification texte.pdf', progression: (_, _) {});
    if (livre.position != placeAvant) throw 'position ${livre.position} au lieu de $placeAvant';
    _dire('Livre supprimé, sauvegarde restaurée, PDF réimporté : position retrouvée');

    etape = 'changement de voix';
    await lecteur.changerVoix('tom');
    await _attendre(() => lecteur.moteurPret && lecteur.moteur.voix.id == 'tom', 'chargement de Tom', secondes: 240);
    etape = 'lecture Tom';
    await lireUnPeu('Tom');
    await lecteur.changerVoix('siwis');
    await _attendre(() => lecteur.moteurPret, 'retour à Siwis', secondes: 240);

    etape = 'nettoyage';
    await donnees.supprimerLivre(livre);
    await donnees.supprimerLivre(livreScan);
    await donnees.supprimerLivre(livreGros);
    _dire('OK toutes les étapes');
  } catch (e, pile) {
    _dire('ÉCHEC à l\'étape « $etape » : $e');
    print(pile);
  }
}
