// Reconstruction de la mise en page d'un PDF à partir de la position des
// lettres : lignes, paragraphes, titres. Retire en-têtes, pieds de page et
// numéros de page en se fiant à leur POSITION (bandes haute et basse), pour
// ne jamais toucher au corps du texte.
//
// Code en Dart pur (sans Flutter) : testable sur ordinateur.

import 'dart:math';

import 'phrases.dart';

/// Une ligne telle qu'elle apparaît sur la page. Coordonnées en points,
/// mesurées depuis le HAUT de la page.
class Ligne {
  String texte;
  double gauche, droite, haut, bas;
  double taille; // hauteur typique des lettres
  Ligne(this.texte, this.gauche, this.droite, this.haut, this.bas, this.taille);
  double get milieu => (haut + bas) / 2;
  @override
  String toString() => '[$haut-$bas $gauche-$droite t$taille] $texte';
}

class PageLue {
  final double largeur, hauteur;
  final List<Ligne> lignes;
  PageLue(this.largeur, this.hauteur, this.lignes);
}

/// Rôle d'une phrase dans le texte.
class Role {
  static const normal = 0;
  static const finParagraphe = 1;
  static const titre = 2;
  static const sommaire = 3; // table des matières : affichée, pas lue
  static const detailSommaire = 4; // résumé d'une entrée du sommaire : affiché, pas lu
}

/// Entrée de sommaire « libellé page N » (« LOI 1 page 1 », « PRÉFACE p. xv »).
final _entreePage = RegExp(r'^(.{1,80}?)\s+(page|p\.)\s*([0-9]{1,4}|[ivxlcIVXLC]{1,6})\s*$', caseSensitive: false);
final _titreSommaire = RegExp(r'^(table des matières|table|sommaire|index|contents|table of contents)\s*:?$',
    caseSensitive: false);
bool estEntreeSommaire(String t) => estLigneSommaire(t) || _entreePage.hasMatch(t);

/// Ligne de table des matières : points de conduite et/ou numéro de page
/// en fin de ligne.
final pointsDeConduite = RegExp(r'(\.\s?){4,}|…{2,}|_{4,}');
final _entreeSommaire = RegExp(r'((\.\s?){3,}|…+|\t|\s{3,})\s*[0-9IVXLC]{1,4}\s*$');
bool estLigneSommaire(String t) =>
    pointsDeConduite.hasMatch(t) || _entreeSommaire.hasMatch(t);

/// Texte affiché pour une entrée de sommaire : sans les points ni le numéro.
String nettoyerEntreeSommaire(String t) {
  final points = RegExp(r'((\.\s?){3,}|…+|_{3,})\s*[0-9IVXLC]{0,4}');
  // Sans points de conduite, le numéro de page suit directement le titre.
  // Avec, le nombre restant appartient au titre (« numéro 1 ..... 2 »).
  final r = points.hasMatch(t)
      ? t.replaceAll(points, ' ')
      : t.replaceAll(RegExp(r'(?<=[a-zà-ÿ)»])\s+[0-9]{1,4}\s*$'), '');
  return r.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
}

class TexteStructure {
  final List<String> phrases;
  final List<int> pages; // page (à partir de 1) de chaque phrase
  final List<int> roles; // Role.*
  TexteStructure(this.phrases, this.pages, this.roles);
}

/// Construit les lignes d'une page à partir du texte brut et de la boîte de
/// chaque caractère (repère PDF : origine en bas à gauche).
List<Ligne> lignesDepuisCaracteres(String texte, List<List<double>> boites,
    double hauteurPage) {
  final lignes = <Ligne>[];
  final buf = StringBuffer();
  final hauteurs = <double>[];
  double g = double.infinity, d = -double.infinity, h = double.infinity, b = -double.infinity;
  double? ligneBas, dernierG;

  void fermer() {
    final t = buf.toString().replaceAll(RegExp(r'[ \t ]+'), ' ').trim();
    if (t.isNotEmpty && g.isFinite) {
      hauteurs.sort();
      final taille = hauteurs.isEmpty
          ? (b - h)
          : hauteurs[hauteurs.length ~/ 2];
      lignes.add(Ligne(t, g, d, h, b, taille));
    }
    buf.clear();
    hauteurs.clear();
    g = double.infinity;
    d = -double.infinity;
    h = double.infinity;
    b = -double.infinity;
    ligneBas = null;
    dernierG = null;
  }

  for (var i = 0; i < texte.length; i++) {
    final c = texte[i];
    if (c == '\n' || c == '\r') {
      fermer();
      continue;
    }
    if (i < boites.length && c.trim().isNotEmpty) {
      final r = boites[i]; // left, top, right, bottom (repère PDF)
      final haut = hauteurPage - r[1], bas = hauteurPage - r[3];
      final hc = bas - haut;
      if (hc > 0 && hc < hauteurPage / 3) {
        // Passage à la ligne sans retour explicite : la lettre est nettement
        // plus bas, ou revient loin à gauche.
        final ref = hauteurs.isEmpty ? hc : max(hc, hauteurs[hauteurs.length ~/ 2]);
        if (ligneBas != null &&
            (bas - ligneBas! > ref * 0.6 ||
                (dernierG != null && r[0] < dernierG! - ref * 4 && bas - ligneBas! > ref * 0.3))) {
          fermer();
        }
        g = min(g, r[0]);
        d = max(d, r[2]);
        h = min(h, haut);
        b = max(b, bas);
        ligneBas = ligneBas == null ? bas : max(ligneBas!, bas);
        dernierG = r[0];
        // Taille de police estimée sur les lettres hautes sans accent
        // (capitales, b d f h k l t, chiffres) : hauteur stable.
        if (RegExp(r'[A-Zbdfhklt0-9]').hasMatch(c)) {
          hauteurs.add(hc);
          hauteurs.sort();
        }
      }
    }
    buf.write(c);
  }
  fermer();
  return _fusionnerMemeLigne(lignes);
}

/// pdfium coupe parfois une même ligne visuelle en plusieurs morceaux.
List<Ligne> _fusionnerMemeLigne(List<Ligne> lignes) {
  final res = <Ligne>[];
  for (final l in lignes) {
    if (res.isNotEmpty) {
      final p = res.last;
      final tol = max(p.taille, l.taille) * 0.35;
      if ((p.bas - l.bas).abs() < tol && l.gauche >= p.droite - tol) {
        p.texte = '${p.texte} ${l.texte}';
        p.droite = max(p.droite, l.droite);
        p.haut = min(p.haut, l.haut);
        p.bas = max(p.bas, l.bas);
        p.taille = max(p.taille, l.taille);
        continue;
      }
    }
    res.add(l);
  }
  return res;
}

String _signature(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'\d+'), '#')
    .replaceAll(RegExp(r'\b[ivxlc]+\b'), '#')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final numeroDePage = RegExp(
    r'^[\s\-–—|•·]*(page|p\.)?\s*[0-9ivxlcIVXLC]{1,6}(\s*(/|sur|of)\s*\d{1,4})?[\s\-–—|•·]*$',
    caseSensitive: false);

/// En-tête « folio + titre courant » : « xiv SOMMAIRE », « 12 LES 48 LOIS »,
/// « Chapitre 3 · 57 ». Appliqué seulement dans les bandes haute et basse.
bool estTitreCourant(String t, {bool repete = false}) {
  final s = t.trim();
  if (s.length > 70 || RegExp(r'[.!?;,]$').hasMatch(s)) return false;
  final avant = RegExp(r'^(\d{1,4}|[ivxlc]{1,7})\s+[|·•—–-]?\s*(\D.*)$').firstMatch(s);
  final apres = RegExp(r'^(.*\D)\s+[|·•—–-]?\s*(\d{1,4}|[ivxlc]{1,7})$').firstMatch(s);
  for (final (m, iFolio, iTexte) in [(avant, 1, 2), (apres, 2, 1)]) {
    if (m == null) continue;
    final folio = m.group(iFolio)!, texte = m.group(iTexte)!;
    if (!RegExp(r'[A-Za-zÀ-ÿ]').hasMatch(texte)) continue;
    // Un folio romain doit être suivi d'un titre en capitales (« il », « ci »… sont des mots).
    // Texte en minuscules : seulement s'il se répète sur plusieurs pages.
    if (texte != texte.toUpperCase() && (!repete || RegExp(r'^\D').hasMatch(folio))) continue;
    if (iFolio == 1 && RegExp(r'^\d{1,3}[.)]').hasMatch(s)) continue; // liste numérotée
    return true;
  }
  return false;
}

final _motTitre = RegExp(
    r'^(chapitre|chap\.|partie|livre|tome|prologue|épilogue|epilogue|introduction|conclusion|préface|preface|avant-propos|postface|annexe|interlude|acte|scène)\b',
    caseSensitive: false);

final _finDePhrase = RegExp(r'[.!?…:;»"”)\]]\s*$');

double _mediane(List<double> v) {
  if (v.isEmpty) return 0;
  final s = [...v]..sort();
  return s[s.length ~/ 2];
}

class _Bloc {
  final bool titre;
  final bool sommaire;
  bool detail = false; // résumé d'entrée de sommaire
  final StringBuffer texte = StringBuffer();
  final int page;
  _Bloc(this.titre, this.page, {this.sommaire = false});
}

/// Analyse le livre entier.
TexteStructure structurer(List<PageLue> pages, {bool filtrer = true}) {
  // 1. En-têtes et pieds : seulement dans les bandes haute et basse.
  final candidats = <String, int>{};
  bool dansBande(Ligne l, PageLue p) =>
      l.milieu < p.hauteur * 0.09 || l.milieu > p.hauteur * 0.91;
  for (final p in pages) {
    final vues = <String>{};
    for (final l in p.lignes) {
      if (dansBande(l, p)) vues.add(_signature(l.texte));
    }
    for (final s in vues) {
      candidats[s] = (candidats[s] ?? 0) + 1;
    }
  }
  final seuil = max(2, (pages.length * 0.2).ceil());
  bool aRetirer(Ligne l, PageLue p) {
    if (!filtrer || !dansBande(l, p)) return false;
    if (numeroDePage.hasMatch(l.texte)) return true;
    if (!_entreePage.hasMatch(l.texte) && estTitreCourant(l.texte, repete: (candidats[_signature(l.texte)] ?? 0) >= 2)) return true;
    return pages.length >= 3 && (candidats[_signature(l.texte)] ?? 0) >= seuil;
  }

  final corps = [
    for (final p in pages)
      [for (final l in p.lignes) if (!aRetirer(l, p)) l]
  ];

  // 2. Mesures typiques du corps du texte.
  final tailles = <double>[], interlignes = <double>[];
  for (final lignes in corps) {
    for (var i = 0; i < lignes.length; i++) {
      if (lignes[i].texte.length > 30) tailles.add(lignes[i].taille);
      if (i > 0) {
        final ecart = lignes[i].milieu - lignes[i - 1].milieu;
        if (ecart > 0) interlignes.add(ecart);
      }
    }
  }
  if (tailles.isEmpty) {
    for (final lignes in corps) {
      tailles.addAll(lignes.map((l) => l.taille));
    }
  }
  final tailleCorps = max(_mediane(tailles), 1.0);
  // Quartile bas : l'écart le plus courant entre deux lignes d'un paragraphe.
  interlignes.sort();
  final interligne = max(
      interlignes.isEmpty ? 0.0 : interlignes[interlignes.length ~/ 4],
      tailleCorps * 1.1);
  // Marges typiques du corps, par parité de page (médiane des pages pleines).
  final margesTypiques = <int, (double, double)>{};
  for (final parite in [0, 1]) {
    final gs = <double>[], ds = <double>[];
    for (var ip = parite; ip < corps.length; ip += 2) {
      final g = corps[ip].where((l) => l.texte.length > 15).map((l) => l.gauche).toList();
      final d = corps[ip].where((l) => l.texte.length > 30).map((l) => l.droite).toList()..sort();
      if (g.length >= 6 && d.length >= 4) {
        gs.add(g.reduce(min));
        ds.add(d[(d.length * 0.9).floor().clamp(0, d.length - 1)]);
      }
    }
    if (gs.isNotEmpty) margesTypiques[parite] = (_mediane(gs), _mediane(ds));
  }

  // 3. Blocs : titres et paragraphes.
  final blocs = <_Bloc>[];
  _Bloc? dernierCorps; // dernier bloc du texte principal (hors marge)
  _Bloc? dernierMarge; // dernier bloc de la colonne de marge
  var dansSommaire = false;
  for (var ip = 0; ip < corps.length; ip++) {
    var lignes = corps[ip];
    if (lignes.isEmpty) continue;

    // Pages de table des matières : affichées, jamais lues. Une page en est
    // une si elle commence par « Sommaire » / « Table des matières » ou si
    // ses lignes sont surtout des entrées ; les pages suivantes en sont
    // tant qu'elles contiennent encore des entrées (« LOI 7 page 56 »).
    final pg = pages[ip];
    final nbEntrees = lignes.where((l) => estEntreeSommaire(l.texte)).length;
    final titreEnHaut = lignes.take(3).any((l) => _titreSommaire.hasMatch(l.texte));
    final estSommaire = (titreEnHaut && nbEntrees >= 1) ||
        (nbEntrees >= 3 && nbEntrees >= lignes.length * 0.3) ||
        (dansSommaire && nbEntrees >= 1);
    dansSommaire = estSommaire;
    if (estSommaire) {
      var entree = StringBuffer();
      // Un résumé peut continuer depuis la page précédente.
      _Bloc? detail = blocs.isNotEmpty && blocs.last.detail ? blocs.last : null;
      var titreEnCours = false; // lignes en capitales qui suivent « … page N »
      // Résumés seulement dans un sommaire « libellé page N » (style Power) ;
      // ailleurs, une ligne de texte est le début d'une entrée sur 2 lignes.
      var avecResumes = blocs.isNotEmpty && blocs.last.detail;
      void finirEntree() {
        final t = nettoyerEntreeSommaire(entree.toString());
        if (t.isNotEmpty) blocs.add(_Bloc(false, ip + 1, sommaire: true)..texte.write(t));
        entree = StringBuffer();
        titreEnCours = false;
      }

      for (final l in lignes) {
        final t = l.texte;
        if (_titreSommaire.hasMatch(t)) {
          if (entree.isNotEmpty) finirEntree();
          blocs.add(_Bloc(false, ip + 1, sommaire: true)..texte.write(t));
          detail = null;
          continue;
        }
        final capitales = RegExp(r'[A-ZÀ-Þ]').hasMatch(t) && !RegExp(r'[a-zà-ÿ]').hasMatch(t);
        // Titre de l'entrée juste au-dessus (même s'il touche le haut de page).
        if (titreEnCours && capitales && !numeroDePage.hasMatch(t)) {
          entree.write(' $t');
          continue;
        }
        if (!estEntreeSommaire(t) && dansBande(l, pg)) continue; // en-tête, folio
        final parPage = _entreePage.firstMatch(t);
        if (parPage != null) {
          if (entree.isNotEmpty) finirEntree();
          entree.write(parPage.group(1));
          titreEnCours = true;
          avecResumes = true;
          detail = null;
          continue;
        }
        if (titreEnCours) finirEntree();
        // Texte courant entre deux entrées : résumé de l'entrée précédente.
        final prose = RegExp(r'[a-zà-ÿ]{3,}').hasMatch(t) && !estLigneSommaire(t) &&
            !RegExp(r'[a-zà-ÿ)»]\s+[0-9]{1,4}$').hasMatch(t);
        if (prose && avecResumes && entree.isEmpty && blocs.isNotEmpty && blocs.last.sommaire) {
          if (detail == null) {
            detail = _Bloc(false, ip + 1, sommaire: true)..detail = true;
            blocs.add(detail);
            detail.texte.write(t);
          } else {
            _ajouterLigne(detail.texte, t);
          }
          continue;
        }
        detail = null;
        if (entree.isNotEmpty) entree.write(' ');
        entree.write(t);
        if (estLigneSommaire(t) || RegExp(r'[a-zà-ÿ)»]\s+[0-9]{1,4}$').hasMatch(t) || l == lignes.last) {
          finirEntree();
        }
      }
      if (entree.isNotEmpty) finirEntree();
      continue;
    }
    // Marges du texte principal, mesurées sur les lignes longues : une note
    // ou une citation dans la marge ne doit pas les fausser.
    final longues = lignes.where((l) => l.texte.length > 30).toList();
    final gauches = (longues.length >= 6 ? longues : lignes.where((l) => l.texte.length > 15))
        .map((l) => l.gauche)
        .toList()
      ..sort();
    final droites = longues.map((l) => l.droite).toList()..sort();
    // Marges : celles de la page si elle a assez de lignes de texte, sinon
    // celles des pages ordinaires de même parité (page de titre, signature…).
    final double margeG, margeD;
    if (gauches.length >= 6 && droites.length >= 4) {
      margeG = gauches[(gauches.length * 0.15).floor()];
      margeD = droites[(droites.length * 0.9).floor().clamp(0, droites.length - 1)];
    } else {
      final m = margesTypiques[ip % 2] ?? margesTypiques[(ip + 1) % 2];
      margeG = m?.$1 ??
          (gauches.isEmpty ? lignes.map((l) => l.gauche).reduce(min) : gauches.reduce(min));
      margeD = m?.$2 ?? lignes.map((l) => l.droite).reduce(max);
    }

    // Colonne de marge (citations, notes en marge) : entièrement à gauche
    // ou à droite du texte principal. Lue à part, après le texte de la page.
    final enMarge = longues.length >= 6
        ? lignes
            .where((l) => l.droite < margeG - tailleCorps * 0.5 || l.gauche > margeD + tailleCorps * 0.5)
            .toList()
        : <Ligne>[];
    if (enMarge.isNotEmpty) {
      lignes = lignes.where((l) => !enMarge.contains(l)).toList();
      enMarge.sort((a, b) => a.milieu.compareTo(b.milieu));
    }
    for (var i = 0; i < lignes.length; i++) {
      final l = lignes[i];
      final prec = i > 0 ? lignes[i - 1] : null;
      final suiv = i + 1 < lignes.length ? lignes[i + 1] : null;
      final ecartAvant = prec == null ? interligne * 3 : l.milieu - prec.milieu;
      final ecartApres = suiv == null ? interligne * 3 : suiv.milieu - l.milieu;
      final court = l.texte.length <= 90;
      final sansPoint = !RegExp(r'[.,;:!?…]\s*$').hasMatch(l.texte) ||
          RegExp(r'^[IVXLC0-9]+\.?$').hasMatch(l.texte);

      final centree = l.gauche > margeG + tailleCorps * 3 &&
          ((l.gauche - margeG) - (margeD - l.droite)).abs() < tailleCorps * 3;
      // Ligne qui continue la précédente (pas de ponctuation finale, écart
      // normal) : jamais un titre.
      // Suite évidente de la phrase d'avant (même par-dessus un saut de
      // page) : ligne qui commence par une ponctuation, ou en minuscule
      // après une phrase inachevée.
      final texteAvant = prec?.texte ?? dernierCorps?.texte.toString();
      final blocAvant = prec == null ? dernierCorps : (blocs.isEmpty ? null : blocs.last);
      final continuation = texteAvant != null &&
          !(blocAvant != null && (blocAvant.titre || blocAvant.sommaire)) &&
          (RegExp(r'^[,;:.)\]…]').hasMatch(l.texte) ||
              (RegExp(r'^[a-zà-ÿœ]').hasMatch(l.texte) && !_finDePhrase.hasMatch(texteAvant))) &&
          (prec == null || ecartAvant < interligne * 2.2);
      final suite = continuation || prec != null &&
          ecartAvant < interligne * 1.3 &&
          !RegExp(r'[.!?…:;»"”)\]]\s*$').hasMatch(prec.texte) &&
          !(blocs.isNotEmpty && blocs.last.titre && blocs.last.page == ip + 1);
      // Sous-titre : juste après un titre, isolé du texte qui suit.
      final sousTitre = prec != null &&
          blocs.isNotEmpty &&
          blocs.last.titre &&
          blocs.last.page == ip + 1 &&
          ecartAvant < interligne * 2.5 &&
          ecartApres > interligne * 1.4 &&
          sansPoint &&
          l.texte.length < 160;
      // Aligné à droite (signature, date, lieu) : jamais un titre.
      final aDroite = l.gauche > margeG + tailleCorps * 4 &&
          l.droite > margeD - tailleCorps * 1.2 &&
          ((l.gauche - margeG) - (margeD - l.droite)) > tailleCorps * 3;
      final estTitre = !suite && !aDroite && (sousTitre || (centree &&
              sansPoint &&
              l.texte.length < 120 &&
              !l.texte.startsWith(RegExp(r'[—–-]'))) ||
          court &&
          !l.texte.startsWith(RegExp(r'[—–-]')) &&
          (l.taille > tailleCorps * 1.18 ||
              (_motTitre.hasMatch(l.texte) && l.texte.length < 60) ||
              (sansPoint &&
                  ecartAvant > interligne * 1.6 &&
                  ecartApres > interligne * 1.6 &&
                  l.texte.length < 70)));

      if (estTitre) {
        // Plusieurs lignes d'un même titre (même taille, rapprochées).
        if (blocs.isNotEmpty &&
            blocs.last.titre &&
            blocs.last.page == ip + 1 &&
            prec != null &&
            // Titre sur plusieurs lignes (« LOI » / « 1 » / « NE SURPASSEZ… ») :
            // l'écart se compare à la taille des lettres du titre.
            ecartAvant < max(interligne * 1.5, max(l.taille, prec.taille) * 2.8) &&
            !_motTitre.hasMatch(l.texte)) {
          blocs.last.texte.write(' ${l.texte}');
        } else {
          blocs.add(_Bloc(true, ip + 1)..texte.write(l.texte));
        }
        dernierCorps = blocs.last;
        continue;
      }

      final reference = prec == null ? (dernierCorps ?? (blocs.isEmpty ? null : blocs.last)) : blocs.last;
      var nouveau = reference == null || reference.titre || reference.sommaire;
      if (!nouveau && prec != null) {
        final ecartFort = ecartAvant > interligne * 1.45;
        final alinea = l.gauche > margeG + tailleCorps * 0.8 &&
            l.gauche < margeG + tailleCorps * 6;
        final precCourte = prec.droite < margeD - tailleCorps * 2.5 &&
            _finDePhrase.hasMatch(prec.texte);
        final dialogue = RegExp(r'^[—–«]').hasMatch(l.texte) &&
            _finDePhrase.hasMatch(prec.texte);
        // Puces et numéros : toujours un nouvel élément. Tiret : seulement
        // après une phrase finie (sinon c'est une incise « – même… – »).
        final liste = RegExp(r'^([0-9]{1,3}[.)]\s|[•·▪■●◦☐✓✔])').hasMatch(l.texte) ||
            (RegExp(r'^[-–] ').hasMatch(l.texte) && _finDePhrase.hasMatch(prec.texte));
        // Phrase visiblement inachevée (mot coupé, pas de ponctuation finale,
        // la ligne suivante commence en minuscule) : c'est la même phrase.
        final inachevee = !_finDePhrase.hasMatch(prec.texte) &&
            RegExp(r'^[a-zà-ÿœ]').hasMatch(l.texte) &&
            ecartAvant < interligne * 2.2;
        // Une ligne longue n'est jamais « alignée à droite » (signature).
        final aDroiteVrai = aDroite && (l.droite - l.gauche) < (margeD - margeG) * 0.6;
        nouveau = liste ||
            !inachevee && !continuation &&
            (ecartFort || alinea || precCourte || dialogue || liste || aDroiteVrai);
      } else if (!nouveau && prec == null) {
        // Début de page : on continue le paragraphe de la page précédente,
        // sauf s'il était fini et que cette ligne commence un alinéa ou un
        // dialogue.
        final dernier = (dernierCorps ?? blocs.last).texte.toString();
        final alinea = l.gauche > margeG + tailleCorps * 0.8 &&
            l.gauche < margeG + tailleCorps * 6;
        nouveau = !continuation &&
            _finDePhrase.hasMatch(dernier) &&
            (alinea || RegExp(r'^[—–«]').hasMatch(l.texte));
      }
      if (nouveau) {
        blocs.add(_Bloc(false, ip + 1)..texte.write(l.texte));
      } else {
        // En début de page, la suite va au texte principal, pas à la note
        // de marge de la page précédente.
        final cible = dernierCorps ?? blocs.last;
        _ajouterLigne(cible.texte, l.texte);
        dernierCorps = cible;
        continue;
      }
      dernierCorps = blocs.last;
    }
    // Texte de la marge, regroupé en paragraphes.
    Ligne? precM;
    for (final l in enMarge) {
      // Citation de marge commencée à la page précédente.
      if (precM == null &&
          dernierMarge != null &&
          !_finDePhrase.hasMatch(dernierMarge.texte.toString()) &&
          RegExp(r'^[a-zà-ÿœ]').hasMatch(l.texte)) {
        _ajouterLigne(dernierMarge.texte, l.texte);
        precM = l;
        continue;
      }
      if (precM == null || l.milieu - precM.milieu > interligne * 1.8 ||
          (_finDePhrase.hasMatch(precM.texte) && RegExp(r'^[A-ZÀ-Þ«—–]').hasMatch(l.texte) &&
              l.milieu - precM.milieu > interligne * 1.3)) {
        blocs.add(_Bloc(false, ip + 1)..texte.write(l.texte));
      } else {
        _ajouterLigne(blocs.last.texte, l.texte);
      }
      dernierMarge = blocs.last;
      precM = l;
    }
  }

  // 4. Phrases.
  final phrases = <String>[], numPages = <int>[], roles = <int>[];
  for (final b in blocs) {
    // Caractères de contrôle laissés par le PDF (césure invisible…).
    final t = b.texte.toString().replaceAll(RegExp(r'[\u0000-\u0008\u000B-\u001F\uFFFE\u00AD]'), '').trim();
    if (t.isEmpty) continue;
    if (b.sommaire) {
      phrases.add(t);
      numPages.add(b.page);
      roles.add(b.detail ? Role.detailSommaire : Role.sommaire);
      continue;
    }
    if (b.titre) {
      phrases.add(t);
      numPages.add(b.page);
      roles.add(Role.titre);
      continue;
    }
    final morceaux = decouperPhrases(t);
    for (var k = 0; k < morceaux.length; k++) {
      phrases.add(morceaux[k]);
      numPages.add(b.page);
      roles.add(k == morceaux.length - 1 ? Role.finParagraphe : Role.normal);
    }
  }
  return TexteStructure(phrases, numPages, roles);
}

/// Ajoute une ligne à un paragraphe en réparant les mots coupés en fin de
/// ligne (« exem- » + « ple » → « exemple »). Un vrai trait d'union de mot
/// composé est gardé (« Méfiez- » + « vous » → « Méfiez-vous »).
void _ajouterLigne(StringBuffer buf, String ligne) {
  final s = buf.toString();
  // pdfium note \u0002 tout trait d'union de fin de ligne, césure ou non.
  final coupe = RegExp(r"([\wà-ÿœ’']+)[-\u2010\u2011\u00AD\u0002\uFFFE]$").firstMatch(s);
  final suite = RegExp(r'^[a-zà-ÿœ]+').firstMatch(ligne);
  if (coupe != null && suite != null) {
    final compose = !s.endsWith('\u00AD') &&
        (_secondsComposes.contains(suite.group(0)) ||
            (_pronomsCourts.contains(suite.group(0)) && RegExp(r'[eztsx]$').hasMatch(coupe.group(1)!)) ||
            _premiersComposes.contains(coupe.group(1)!.toLowerCase().replaceAll(RegExp(r"^.*['’]"), '')));
    buf
      ..clear()
      ..write(s.substring(0, s.length - 1))
      ..write(compose ? '-' : '')
      ..write(ligne);
  } else {
    buf.write(' $ligne');
  }
}

const _secondsComposes = {
  'ils', 'elle', 'elles', 'nous', 'vous', 'moi', 'toi', 'lui', 'leur', 'leurs', 'là', 'ci',
  'même', 'mêmes', 'dessus', 'dessous', 'delà', 'deçà', 'dedans', 'dehors', 'uns', 'unes',
};
// Pronoms courts qui sont aussi des fins de mots coupés (« par-le ») :
// gardés seulement après une forme verbale (« dit-il », « méfiez-en »).
const _pronomsCourts = {'je', 'tu', 'il', 'on', 'le', 'la', 'les', 'y', 'en', 'ce', 't'};
// Premiers éléments qui ne sont presque jamais un début de mot coupé.
const _premiersComposes = {
  'arrière', 'après', 'demi', 'peut', 'soi', 'sous', 'vingt', 'trente', 'quarante',
  'cinquante', 'soixante', 'quatre', 'celle', 'celui', 'ceux', 'celles', 'jusque', 'est-à',
};
