// Import d'un PDF : copie dans l'appli, extraction du texte page par page,
// nettoyage et découpage en phrases.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import 'donnees.dart';
import 'mise_en_page.dart';
import 'nettoyage.dart';

class ErreurImport implements Exception {
  final String message;
  ErreurImport(this.message);
  @override
  String toString() => message;
}

String titreDepuisFichier(String nom) {
  var t = p.basenameWithoutExtension(nom).replaceAll(RegExp(r'[_]+'), ' ').trim();
  if (t.isEmpty) t = 'Sans titre';
  return t[0].toUpperCase() + t.substring(1);
}

Future<Livre> importerPdf(
  Donnees donnees,
  String cheminSource,
  String nomFichier, {
  required void Function(int page, int total) progression,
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
        progression);
    if (contenu.phrases.isEmpty) {
      throw ErreurImport(
          "Ce PDF ne contient pas de texte lisible : c'est sans doute un scan (des images de pages). "
          "La lecture des scans (OCR) n'est pas encore disponible.");
    }
    final livre = Livre(
      id: id,
      titre: titreDepuisFichier(nomFichier),
      fichierPdf: copie.path,
      ajoute: DateTime.now(),
      nbPages: total,
      nbPhrases: contenu.phrases.length,
    );
    await donnees.ajouterLivre(livre, contenu);
    return livre;
  } catch (e) {
    if (await copie.exists()) await copie.delete();
    rethrow;
  } finally {
    await doc?.dispose();
  }
}

/// Extrait le texte structuré (titres, paragraphes) de tout le document.
Future<ContenuLivre> _extraire(PdfDocument doc, bool filtrer,
    void Function(int page, int total) progression) async {
  final total = doc.pages.length;
  final pages = <PageLue>[];
  final brutes = <String>[];
  var avecPositions = true;
  for (var i = 0; i < total; i++) {
    final page = doc.pages[i];
    final texte = await page.loadText();
    final plein = texte?.fullText ?? '';
    brutes.add(plein);
    final rects = texte?.charRects ?? const <PdfRect>[];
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
  if (avecPositions) {
    final s = structurer(pages, filtrer: filtrer);
    if (s.phrases.isNotEmpty) return ContenuLivre(s.phrases, s.pages, s.roles);
  }
  // Secours : sans positions des lettres, ancien découpage.
  final n = nettoyerPages(brutes, filtrer: filtrer);
  return ContenuLivre(n.phrases, n.pages, List.filled(n.phrases.length, 0));
}

/// Refait l'extraction d'un livre déjà importé, en gardant à peu près
/// l'endroit où on s'était arrêté.
Future<void> reimporterPdf(Donnees donnees, Livre livre,
    {required void Function(int page, int total) progression}) async {
  await pdfrxFlutterInitialize();
  final doc = await PdfDocument.openFile(livre.fichierPdf);
  try {
    final ancienRatio = livre.progression;
    final contenu =
        await _extraire(doc, donnees.reglages.filtrerEntetes, progression);
    if (contenu.phrases.isEmpty) {
      throw ErreurImport("Aucun texte lisible dans ce PDF.");
    }
    livre.nbPages = doc.pages.length;
    livre.nbPhrases = contenu.phrases.length;
    livre.formatImport = 2;
    livre.position = (ancienRatio * contenu.phrases.length)
        .floor()
        .clamp(0, contenu.phrases.length - 1);
    await donnees.ajouterLivre(livre, contenu);
  } finally {
    await doc.dispose();
  }
}
