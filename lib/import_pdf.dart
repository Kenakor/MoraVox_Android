// Import d'un PDF : copie dans l'appli, extraction du texte page par page,
// nettoyage et découpage en phrases.

import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show compute, listEquals;

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import 'donnees.dart';
import 'journal.dart';
import 'mise_en_page.dart';
import 'nettoyage.dart';
import 'ocr.dart';
import 'sauvegarde.dart' show appliquerAttente;

class ErreurImport implements Exception {
  final String message;
  ErreurImport(this.message);
  @override
  String toString() => message;
}

/// Le même PDF est déjà dans la bibliothèque.
class LivreDejaPresent extends ErreurImport {
  final Livre livre;
  LivreDejaPresent(this.livre) : super('« ${livre.titre} » est déjà dans ta bibliothèque.');
}

/// Livre dont le PDF est identique, octet pour octet, à [chemin].
Future<Livre?> chercherDoublon(Donnees donnees, String chemin) async {
  final source = File(chemin);
  final taille = await source.length();
  for (final l in [...donnees.livres]) {
    final f = File(l.fichierPdf);
    if (!await f.exists() || await f.length() != taille) continue;
    final a = await source.open(), b = await f.open();
    try {
      var pareil = true;
      while (pareil) {
        final x = await a.read(1 << 18), y = await b.read(1 << 18);
        if (x.isEmpty && y.isEmpty) break;
        pareil = listEquals(x, y);
      }
      if (pareil) return l;
    } finally {
      await a.close();
      await b.close();
    }
  }
  return null;
}

String titreDepuisFichier(String nom) {
  return nettoyerTitre(p.basenameWithoutExtension(nom));
}

/// Version de l'analyse des pages. L'augmenter fait réanalyser
/// automatiquement les livres déjà importés au démarrage suivant.
const versionAnalyse = 5;

/// Un seul travail sur les PDF à la fois (import ou réanalyse) : pdfium et
/// la reconnaissance de texte ne sont pas faits pour travailler en parallèle.
Future<void> _travailPdf = Future.value();
Future<T> _unAlaFois<T>(Future<T> Function() travail, void Function()? enAttente) {
  final avant = _travailPdf;
  final fini = Completer<void>();
  _travailPdf = fini.future;
  return () async {
    var attendu = false;
    await avant.timeout(const Duration(milliseconds: 50), onTimeout: () {
      attendu = true;
      enAttente?.call();
      return avant;
    }).catchError((_) {});
    if (attendu) journal('travail PDF : attente terminée');
    try {
      return await travail();
    } finally {
      fini.complete();
    }
  }();
}

Future<Livre> importerPdf(
  Donnees donnees,
  String cheminSource,
  String nomFichier, {
  required void Function(int page, int total) progression,
  void Function(int pagesScannees)? scans,
  void Function(String etape)? etape,
  bool refuserDoublon = false,
}) =>
    _unAlaFois(
        () => _importer(donnees, cheminSource, nomFichier, progression, scans, etape, refuserDoublon),
        () => etape?.call('Patiente : un autre livre est en cours de mise à jour…'));

Future<Livre> _importer(Donnees donnees, String cheminSource, String nomFichier,
    void Function(int page, int total) progression, void Function(int)? scans,
    void Function(String)? etape, bool refuserDoublon) async {
  final chrono = Stopwatch()..start();
  if (refuserDoublon) {
    final deja = await chercherDoublon(donnees, cheminSource);
    if (deja != null) throw LivreDejaPresent(deja);
  }
  journal('import « $nomFichier » : début');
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
        progression, cacheOcr: fichierOcr(copie.path), scans: scans, etape: etape);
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
    etape?.call('Enregistrement du livre…');
    await donnees.ajouterLivre(livre, contenu);
    try {
      await appliquerAttente(donnees, livre); // position d'une sauvegarde restaurée
    } catch (e) {
      journal('position restaurée ignorée : $e');
    }
    journal('import « $nomFichier » : fini en ${chrono.elapsed.inSeconds} s, '
        '$total pages, ${contenu.phrases.length} phrases');
    return livre;
  } catch (e) {
    journal('import « $nomFichier » : ÉCHEC après ${chrono.elapsed.inSeconds} s : $e');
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
    void Function(int page, int total) progression,
    {String? cacheOcr, void Function(int pagesScannees)? scans, void Function(String)? etape}) async {
  final chrono = Stopwatch()..start();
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
          final t0 = chrono.elapsedMilliseconds;
          // Délai maximal par page : une image que la reconnaissance n'arrive
          // pas à finir est sautée au lieu de bloquer tout le livre.
          lignes = await ocr.lignes(page, i + 1).timeout(const Duration(seconds: 45));
          journal('OCR page ${i + 1} : ${lignes.length} lignes en ${chrono.elapsedMilliseconds - t0} ms');
        } catch (e) {
          journal('OCR page ${i + 1} sautée : $e');
          if (e is TimeoutException) {
            // Le lecteur est peut-être coincé : on en prendra un neuf.
            final vieux = ocr;
            ocr = null;
            vieux?.fermer().timeout(const Duration(seconds: 5)).catchError((_) {});
          }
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
      await ocr?.fermer().timeout(const Duration(seconds: 10));
    } catch (e) {
      journal('fermeture OCR : $e');
    }
  }
  journal('lecture des ${pages.length} pages : ${chrono.elapsed.inSeconds} s ($nbScans pages-images)');
  if (ocrEchoue != null && brutes.every((b) => b.trim().isEmpty)) {
    throw ErreurImport('Les pages de ce PDF sont des images et leur lecture '
        'automatique (OCR) a échoué : $ocrEchoue');
  }
  if (avecPositions) {
    etape?.call('Mise en page du livre (titres, paragraphes)…');
    final t0 = chrono.elapsedMilliseconds;
    try {
      // Analyse hors du fil de l'interface (un gros livre ne la fige pas),
      // avec un délai maximal : au-delà, découpage simple de secours.
      final s = await compute(_structurerTache, (pages, filtrer))
          .timeout(const Duration(seconds: 90));
      journal('mise en page : ${chrono.elapsedMilliseconds - t0} ms, ${s.phrases.length} phrases');
      if (s.phrases.isNotEmpty) return ContenuLivre(s.phrases, s.pages, s.roles);
    } catch (e) {
      journal('mise en page abandonnée après ${chrono.elapsedMilliseconds - t0} ms : $e');
    }
  }
  // Secours : sans positions des lettres, ancien découpage.
  final n = nettoyerPages(brutes, filtrer: filtrer);
  return ContenuLivre(n.phrases, n.pages, List.filled(n.phrases.length, 0));
}

/// Tâche de fond : ne reçoit que les pages (rien d'autre n'est copié).
TexteStructure _structurerTache((List<PageLue>, bool) m) => structurer(m.$1, filtrer: m.$2);

/// Fichier où l'OCR d'un livre est gardé (à côté de sa copie du PDF).
String fichierOcr(String cheminPdf) => '${p.withoutExtension(cheminPdf)}.ocr.json';

/// Refait l'extraction d'un livre déjà importé, en gardant à peu près
/// l'endroit où on s'était arrêté.
Future<void> reimporterPdf(Donnees donnees, Livre livre,
        {required void Function(int page, int total) progression}) =>
    _unAlaFois(() => _reimporter(donnees, livre, progression), null);

Future<void> _reimporter(Donnees donnees, Livre livre,
    void Function(int page, int total) progression) async {
  journal('réanalyse « ${livre.titre} » : début');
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
    journal('réanalyse « ${livre.titre} » : finie, ${contenu.phrases.length} phrases');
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
