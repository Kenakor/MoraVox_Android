// Nettoyage du texte extrait d'un PDF : en-têtes, pieds de page, numéros de
// page, mots coupés en fin de ligne. Puis découpage en phrases, chacune
// rattachée à sa page de départ.

import 'phrases.dart';

class TexteLivre {
  final List<String> phrases;
  final List<int> pages; // page (à partir de 1) de chaque phrase
  TexteLivre(this.phrases, this.pages);
}

String _signature(String ligne) => ligne
    .toLowerCase()
    .replaceAll(RegExp(r'\d+'), '#')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _numeroPage = RegExp(
    r'^[\s\-–—|]*(page|p\.)?\s*\d{1,4}(\s*(/|sur|of)\s*\d{1,4})?[\s\-–—|]*$',
    caseSensitive: false);

/// [pagesBrutes] : texte brut de chaque page, lignes séparées par \n.
TexteLivre nettoyerPages(List<String> pagesBrutes, {bool filtrer = true}) {
  final pagesLignes = pagesBrutes
      .map((t) => t
          .replaceAll('\r', '\n')
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty)
          .toList())
      .toList();

  // Lignes qui reviennent en haut ou en bas de nombreuses pages.
  final repetees = <String>{};
  if (filtrer && pagesLignes.length >= 3) {
    final compte = <String, int>{};
    for (final lignes in pagesLignes) {
      final bords = <String>{
        ...lignes.take(2).map(_signature),
        ...lignes.reversed.take(2).map(_signature),
      };
      for (final s in bords) {
        compte[s] = (compte[s] ?? 0) + 1;
      }
    }
    final seuil = (pagesLignes.length * 0.3).ceil().clamp(3, 1 << 30);
    compte.forEach((s, n) {
      if (n >= seuil && s.length < 120) repetees.add(s);
    });
  }

  final phrases = <String>[];
  final pages = <int>[];
  var report = ''; // fin de phrase commencée sur la page précédente
  var pageReport = 1;

  for (var i = 0; i < pagesLignes.length; i++) {
    var lignes = pagesLignes[i];
    if (filtrer) {
      final n = lignes.length;
      lignes = [
        for (var j = 0; j < n; j++)
          if (!((j < 2 || j >= n - 2) &&
              (repetees.contains(_signature(lignes[j])) ||
                  _numeroPage.hasMatch(lignes[j]))))
            lignes[j]
      ];
    }
    // Recoller les lignes, en réparant les mots coupés « exem-\nple ».
    final buf = StringBuffer();
    for (final l in lignes) {
      final s = buf.toString();
      if (s.isNotEmpty &&
          RegExp(r'[a-zà-ÿ]-$').hasMatch(s) &&
          RegExp(r'^[a-zà-ÿ]').hasMatch(l)) {
        final sansTiret = s.substring(0, s.length - 1);
        buf
          ..clear()
          ..write(sansTiret)
          ..write(l);
      } else {
        if (s.isNotEmpty) buf.write(' ');
        buf.write(l);
      }
    }
    final textePage = buf.toString().trim();
    if (textePage.isEmpty) continue;

    final debutPage = report.isEmpty ? i + 1 : pageReport;
    final morceaux = decouperPhrases(report.isEmpty ? textePage : '$report $textePage');
    report = '';
    if (morceaux.isEmpty) continue;

    // La dernière phrase de la page peut continuer sur la suivante.
    final derniere = morceaux.last;
    final finie = RegExp(r'[.!?…:;»"”)]\s*$').hasMatch(derniere);
    final aGarder = finie || i == pagesLignes.length - 1
        ? morceaux
        : morceaux.sublist(0, morceaux.length - 1);
    if (!finie && i < pagesLignes.length - 1) {
      report = derniere;
      pageReport = morceaux.length == 1 ? debutPage : i + 1;
    }
    for (var k = 0; k < aGarder.length; k++) {
      phrases.add(aGarder[k]);
      pages.add(k == 0 ? debutPage : i + 1);
    }
  }
  if (report.isNotEmpty) {
    phrases.add(report);
    pages.add(pageReport);
  }
  return TexteLivre(phrases, pages);
}
