// Lecture des pages scannées (images sans texte) : reconnaissance de texte
// hors ligne avec ML Kit (modèle « latin » embarqué dans l'appli, aucun
// envoi sur Internet). Chaque ligne reconnue garde sa position, pour que
// la mise en page (titres, paragraphes, notes) marche comme sur un PDF texte.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'mise_en_page.dart';
import 'ocr_lignes.dart';

class LecteurDeScans {
  final TextRecognizer _ml = TextRecognizer(script: TextRecognitionScript.latin);
  final String? fichierCache;
  final Map<String, dynamic> _cache;

  LecteurDeScans._(this.fichierCache, this._cache);

  /// [fichierCache] garde le résultat : une réanalyse ne refait pas l'OCR.
  static Future<LecteurDeScans> ouvrir(String? fichierCache) async {
    var cache = <String, dynamic>{};
    if (fichierCache != null && await File(fichierCache).exists()) {
      try {
        cache = jsonDecode(await File(fichierCache).readAsString()) as Map<String, dynamic>;
      } catch (_) {}
    }
    return LecteurDeScans._(fichierCache, cache);
  }

  bool get aDuTravailEnCache => _cache.isNotEmpty;

  /// Lignes de la page [numero] (1 = première), lues sur l'image de la page.
  Future<List<Ligne>> lignes(PdfPage page, int numero) async {
    final enCache = _cache['$numero'];
    if (enCache is List) {
      return [
        for (final l in enCache)
          Ligne(l[0] as String, (l[1] as num).toDouble(), (l[2] as num).toDouble(), (l[3] as num).toDouble(),
              (l[4] as num).toDouble(), (l[5] as num).toDouble())
      ];
    }
    // Rendu de la page à ~1700 pixels de large : les lettres font alors
    // 20 à 30 pixels de haut, la taille où la reconnaissance est la meilleure.
    final echelle = (1700 / page.width).clamp(1.0, 4.0);
    final largeur = (page.width * echelle).round(), hauteur = (page.height * echelle).round();
    final rendu = await page.render(
        fullWidth: largeur.toDouble(), fullHeight: hauteur.toDouble(), backgroundColor: 0xffffffff);
    if (rendu == null) return [];
    final List<Ligne> resultat;
    final tmp = File(p.join((await getTemporaryDirectory()).path, 'ocr_${DateTime.now().microsecondsSinceEpoch}.png'));
    try {
      final image = await rendu.createImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (png == null) return [];
      await tmp.writeAsBytes(png.buffer.asUint8List(), flush: true);
      final texte = await _ml.processImage(InputImage.fromFilePath(tmp.path));
      resultat = lignesDepuisOcr([
        for (final b in texte.blocks)
          for (final l in b.lines)
            (l.text, l.boundingBox.left, l.boundingBox.right, l.boundingBox.top, l.boundingBox.bottom)
      ], echelle);
    } finally {
      rendu.dispose();
      if (await tmp.exists()) await tmp.delete();
    }
    _cache['$numero'] = [
      for (final l in resultat) [l.texte, l.gauche, l.droite, l.haut, l.bas, l.taille]
    ];
    return resultat;
  }

  Future<void> fermer() async {
    await _ml.close();
    if (fichierCache != null && _cache.isNotEmpty) {
      await File(fichierCache!).writeAsString(jsonEncode(_cache), flush: true);
    }
  }
}
