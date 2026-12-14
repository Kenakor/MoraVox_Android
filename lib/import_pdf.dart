// Import d'un PDF : copie dans l'appli, extraction du texte page par page,
// nettoyage et découpage en phrases.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import 'donnees.dart';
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
    final pagesBrutes = <String>[];
    for (var i = 0; i < total; i++) {
      final texte = await doc.pages[i].loadText();
      pagesBrutes.add(texte?.fullText ?? '');
      if (i % 5 == 0 || i == total - 1) progression(i + 1, total);
    }
    final nettoye =
        nettoyerPages(pagesBrutes, filtrer: donnees.reglages.filtrerEntetes);
    if (nettoye.phrases.isEmpty) {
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
      nbPhrases: nettoye.phrases.length,
    );
    await donnees.ajouterLivre(
        livre, ContenuLivre(nettoye.phrases, nettoye.pages));
    return livre;
  } catch (e) {
    if (await copie.exists()) await copie.delete();
    rethrow;
  } finally {
    await doc?.dispose();
  }
}
