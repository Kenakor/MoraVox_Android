// Import d'un PDF : copie dans l'appli, extraction du texte page par page,
// nettoyage et découpage en phrases.

import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import 'donnees.dart';
import 'mise_en_page.dart';
import 'nettoyage.dart';
import 'ocr.dart';

class ErreurImport implements Exception {
  final String message;
  ErreurImport(this.message);
  @override
  String toString() => message;
}

String titreDepuisFichier(String nom) {
  return nettoyerTitre(p.basenameWithoutExtension(nom));
}

/// Version de l'analyse des pages. L'augmenter fait réanalyser
/// automatiquement les livres déjà importés au démarrage suivant.
const versionAnalyse = 5;

Future<Livre> importerPdf(
  Donnees donnees,
  String cheminSource,
  String nomFichier, {
  required void Function(int page, int total) progression,
  void Function(int pagesScannees)? scans,
}) async {
  await pdfrxFlutterInitialize();
  final id = nouvelId();
  final copie = File(p.join(donnees.dossierLivres.path, '$id.pdf'));
  await File(cheminSource).copy(copie.path);

  PdfDocument? doc;
  try {
    try {
      doc = await PdfDocument.openFile(copie.path);
    } catch (_) {
      throw ErreurImport(
          "Ce fichier n'a pas pu être ouvert. Il est peut-être protégé par un mot de passe ou abîmé.");
    }
    final total = doc.pages.length;
    final contenu = await _extraire(doc, donnees.reglages.filtrerEntetes,
        progression, cacheOcr: fichierOcr(copie.path), scans: scans);
    if (contenu.phrases.isEmpty) {
      throw ErreurImport(
          "Aucun texte n'a pu être lu dans ce PDF, même en lisant les images des pages. "
          "Le scan est peut-être trop flou, penché ou en écriture manuscrite.");
    }
    final livre = Livre(
      id: id,
      titre: titreDepuisFichier(nomFichier),
      fichierPdf: copie.path,
      ajoute: DateTime.now(),
      nbPages: total,
      nbPhrases: contenu.phrases.length,
      formatImport: versionAnalyse,
    );
    await donnees.ajouterLivre(livre, contenu);
    return livre;
  } catch (e) {
    if (await copie.exists()) await copie.delete();
    final cache = File(fichierOcr(copie.path));
    if (await cache.exists()) await cache.delete();
    rethrow;
  } finally {
    await doc?.dispose();
  }
}

/// Extrait le texte structuré (titres, paragraphes) de tout le document.
Future<ContenuLivre> _extraire(PdfDocument doc, bool filtrer,
    void Function(int page, int total) progression, {String? cacheOcr, void Function(int pagesScannees)? scans}) async {
  final total = doc.pages.length;
  final pages = <PageLue>[];
  final brutes = <String>[];
  var avecPositions = true;
  LecteurDeScans? ocr;
  var nbScans = 0;
  Object? ocrEchoue;
  try {
    for (var i = 0; i < total; i++) {
      final page = doc.pages[i];
      final texte = await page.loadText();
      final plein = texte?.fullText ?? '';
      final rects = texte?.charRects ?? const <PdfRect>[];
      if (plein.trim().isEmpty) {
        // Page sans texte : c'est une image (scan). On la lit par OCR.
        // Une page que l'OCR n'arrive pas à lire est sautée : elle ne doit
        // jamais empêcher d'importer le reste du livre (ex. une couverture).
        var lignes = <Ligne>[];
        try {
          ocr ??= await LecteurDeScans.ouvrir(cacheOcr);
          lignes = await ocr.lignes(page, i + 1);
        } catch (e) {
          ocrEchoue = e;
          // ignore: avoid_print
          print('OCR impossible page ${i + 1} : $e');
        }
        if (lignes.isNotEmpty) nbScans++;
        scans?.call(nbScans);
        brutes.add(lignes.map((l) => l.texte).join('\n'));
        pages.add(PageLue(page.width, page.height, lignes));
        progression(i + 1, total);
        continue;
      }
      brutes.add(plein);
      if (plein.trim().isNotEmpty && rects.length < plein.length ~/ 2) {
        avecPositions = false;
      }
      pages.add(PageLue(
          page.width,
          page.height,
          lignesDepuisCaracteres(
              plein,
              [for (final r in rects) [r.left, r.top, r.right, r.bottom]],
              page.height)));
      if (i % 5 == 0 || i == total - 1) progression(i + 1, total);
    }
  } finally {
    try {
      await ocr?.fermer();
    } catch (_) {}
  }
  if (ocrEchoue != null && brutes.every((b) => b.trim().isEmpty)) {
    throw ErreurImport('Les pages de ce PDF sont des images et leur lecture '
        'automatique (OCR) a échoué : $ocrEchoue');
  }
  if (avecPositions) {
    // Analyse hors du fil de l'interface : un gros livre ne la fige pas.
    final s = await Isolate.run(() => structurer(pages, filtrer: filtrer));
    if (s.phrases.isNotEmpty) return ContenuLivre(s.phrases, s.pages, s.roles);
  }
  // Secours : sans positions des lettres, ancien découpage.
  final n = nettoyerPages(brutes, filtrer: filtrer);
  return ContenuLivre(n.phrases, n.pages, List.filled(n.phrases.length, 0));
}

/// Fichier où l'OCR d'un livre est gardé (à côté de sa copie du PDF).
String fichierOcr(String cheminPdf) => '${p.withoutExtension(cheminPdf)}.ocr.json';

/// Refait l'extraction d'un livre déjà importé, en gardant à peu près
/// l'endroit où on s'était arrêté.
Future<void> reimporterPdf(Donnees donnees, Livre livre,
    {required void Function(int page, int total) progression}) async {
  await pdfrxFlutterInitialize();
  ContenuLivre? ancien;
  try {
    ancien = await donnees.contenu(livre);
  } catch (_) {}
  final doc = await PdfDocument.openFile(livre.fichierPdf);
  try {
    final ancienRatio = livre.progression;
    final contenu = await _extraire(doc, donnees.reglages.filtrerEntetes, progression,
        cacheOcr: fichierOcr(livre.fichierPdf));
    if (contenu.phrases.isEmpty) {
      throw ErreurImport("Aucun texte lisible dans ce PDF.");
    }
    // Livre supprimé pendant la réanalyse : on ne le fait pas revenir.
    if (donnees.livreParId(livre.id) == null) {
      for (final f in [File(fichierOcr(livre.fichierPdf))]) {
        if (await f.exists()) await f.delete();
      }
      return;
    }
    livre.nbPages = doc.pages.length;
    livre.nbPhrases = contenu.phrases.length;
    livre.position = ancien != null && ancien.phrases.isNotEmpty
        ? correspondance(ancien, livre.position, contenu)
        : (ancienRatio * contenu.phrases.length).floor().clamp(0, contenu.phrases.length - 1);
    // Les notes du carnet pointent vers une phrase : on les recale aussi.
    if (ancien != null) {
      for (final n in donnees.carnet) {
        if (n.livreId == livre.id && n.phrase != null) {
          n.phrase = correspondance(ancien, n.phrase!, contenu);
        }
      }
      await donnees.sauverCarnet();
    }
    await donnees.ajouterLivre(livre, contenu, formatImport: versionAnalyse);
  } finally {
    await doc.dispose();
  }
}

/// Retrouve dans [nouveau] la phrase [i] de l'[ancien] découpage : même
/// texte sur la même page (ou une voisine), sinon même place dans la page.
int correspondance(ContenuLivre ancien, int i, ContenuLivre nouveau) {
  if (nouveau.phrases.isEmpty) return 0;
  i = i.clamp(0, ancien.phrases.length - 1);
  String norm(String t) => t.toLowerCase().replaceAll(RegExp(r'[^a-zà-ÿœ0-9]+'), '');
  final page = i < ancien.pages.length ? ancien.pages[i] : 1;
  final cle = norm(ancien.phrases[i]);
  final debut = cle.length > 24 ? cle.substring(0, 24) : cle;
  if (debut.length >= 8) {
    for (var k = 0; k < nouveau.phrases.length; k++) {
      if ((nouveau.pages[k] - page).abs() > 1) continue;
      final n = norm(nouveau.phrases[k]);
      if (n.contains(debut)) return k;
    }
  }
  // Même proportion dans la page.
  final dansAncienne = [for (var k = 0; k < ancien.pages.length; k++) if (ancien.pages[k] == page) k];
  final dansNouvelle = [for (var k = 0; k < nouveau.pages.length; k++) if (nouveau.pages[k] == page) k];
  if (dansNouvelle.isEmpty) {
    final k = nouveau.pages.indexWhere((p) => p >= page);
    return k < 0 ? nouveau.phrases.length - 1 : k;
  }
  final f = dansAncienne.length <= 1 ? 0.0 : dansAncienne.indexOf(i) / dansAncienne.length;
  return dansNouvelle[(f * dansNouvelle.length).floor().clamp(0, dansNouvelle.length - 1)];
}
