// « Signaler ce passage » : l'utilisateur marque une phrase mal lue
// (mal coupée, mal prononcée, lue alors qu'elle ne devrait pas…).
//
// On garde tout ce qu'il faut pour reproduire le problème sans le PDF :
// la phrase, ses voisines, ce que la voix a reçu, et les lignes brutes
// (texte + position) de la page et de ses deux voisines. Le fichier
// s'envoie ensuite d'un geste (WhatsApp, mail, Drive…).
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';

import 'donnees.dart';
import 'import_pdf.dart' show versionAnalyse;
import 'mise_en_page.dart';
import 'prononciation.dart';

const typesSignalement = {
  'coupe': 'Phrase mal coupée ou mélangée',
  'prononciation': 'Mot mal prononcé',
  'pas-lu': 'Ne devrait pas être lu (note, en-tête, numéro…)',
  'oublie': 'Un passage est sauté',
  'titre': 'Titre mal reconnu',
  'autre': 'Autre chose',
};

double _r(double v) => (v * 10).roundToDouble() / 10;

/// Lignes brutes d'une page du PDF, telles que l'analyse les voit.
Future<Map<String, dynamic>?> _pageBrute(PdfDocument doc, int numero) async {
  if (numero < 1 || numero > doc.pages.length) return null;
  final page = doc.pages[numero - 1];
  final texte = await page.loadText();
  final lignes = lignesDepuisCaracteres(texte?.fullText ?? '', [
    for (final r in texte?.charRects ?? const <PdfRect>[]) [r.left, r.top, r.right, r.bottom],
  ], page.height);
  return {
    'numero': numero,
    'largeur': _r(page.width),
    'hauteur': _r(page.height),
    'lignes': [
      for (final l in lignes) [l.texte, _r(l.gauche), _r(l.droite), _r(l.haut), _r(l.bas), _r(l.taille)],
    ],
  };
}

File _fichier(Donnees d) => File(p.join(d.dossier.path, 'signalements.json'));

Future<List<Map<String, dynamic>>> lireSignalements(Donnees d) async {
  final f = _fichier(d);
  if (!await f.exists()) return [];
  try {
    return (jsonDecode(await f.readAsString()) as List).cast<Map<String, dynamic>>();
  } catch (_) {
    return [];
  }
}

/// Enregistre un signalement pour la phrase [i] du livre.
Future<int> signaler(
  Donnees d,
  Livre livre,
  ContenuLivre c,
  int i, {
  required String type,
  String commentaire = '',
}) async {
  final page = c.pages[i];
  final pagesBrutes = <Map<String, dynamic>>[];
  try {
    final doc = await PdfDocument.openFile(livre.fichierPdf);
    try {
      for (final n in [page - 1, page, page + 1]) {
        final b = await _pageBrute(doc, n);
        if (b != null) pagesBrutes.add(b);
      }
    } finally {
      await doc.dispose();
    }
  } catch (_) {
    // PDF introuvable : on garde au moins le texte.
  }
  List<Map<String, dynamic>> voisines(int de, int a) => [
    for (var k = de; k <= a; k++)
      if (k >= 0 && k < c.phrases.length)
        {'i': k, 'page': c.pages[k], 'role': k < c.roles.length ? c.roles[k] : 0, 'texte': c.phrases[k]},
  ];
  final s = {
    'date': DateTime.now().toIso8601String(),
    'version': const String.fromEnvironment('VERSION', defaultValue: 'dev'),
    'analyse': versionAnalyse,
    'livre': livre.titre,
    'nbPages': livre.nbPages,
    'page': page,
    'type': type,
    'commentaire': commentaire,
    'phrase': {'i': i, 'role': i < c.roles.length ? c.roles[i] : 0, 'texte': c.phrases[i]},
    'voix': pourLaVoix(c.phrases[i]),
    'avant': voisines(i - 3, i - 1),
    'apres': voisines(i + 1, i + 3),
    'pages': pagesBrutes,
  };
  final liste = await lireSignalements(d)
    ..add(s);
  await _fichier(d).writeAsString(jsonEncode(liste), flush: true);
  return liste.length;
}

/// Ouvre le menu de partage du téléphone avec tous les signalements.
Future<void> envoyerSignalements(Donnees d) async {
  final liste = await lireSignalements(d);
  if (liste.isEmpty) return;
  final date = DateTime.now().toIso8601String().substring(0, 10);
  final f = File(p.join(d.dossier.path, 'moravox-signalements-$date.json'));
  await f.writeAsString(const JsonEncoder.withIndent(' ').convert(liste), flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile(f.path, mimeType: 'application/json')],
      subject: 'MoraVox : ${liste.length} passage(s) signalé(s)',
      text: 'MoraVox : ${liste.length} passage(s) mal lu(s), à corriger.',
    ),
  );
}

Future<void> effacerSignalements(Donnees d) async {
  final f = _fichier(d);
  if (await f.exists()) await f.delete();
}
