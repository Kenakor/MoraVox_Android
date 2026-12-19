// Lignes reconnues par l'OCR → lignes de page (sans dépendance à Flutter).
import 'dart:math';

import 'mise_en_page.dart';

/// Convertit les lignes reconnues (texte, gauche, droite, haut, bas, en
/// pixels de l'image) en lignes de page (en points du PDF), de haut en bas.
List<Ligne> lignesDepuisOcr(List<(String, double, double, double, double)> brutes, double echelle) {
  final lignes = <Ligne>[
    for (final (t, g, d, h, b) in brutes)
      if (t.trim().isNotEmpty)
        // La boîte d'une ligne va des jambages hauts aux jambages bas :
        // la hauteur des capitales en fait environ les 7/10.
        Ligne(_sansAppelDeNote(t.trim()), g / echelle, d / echelle, h / echelle, b / echelle,
            max(1.0, (b - h) / echelle * 0.7)),
  ];
  // La hauteur des boîtes varie d'une ligne à l'autre (jambages, bruit) :
  // une ligne proche de la hauteur médiane de la page prend la taille
  // médiane, pour qu'elle ne passe pas pour un titre. Un vrai titre, nettement
  // plus grand, garde sa taille.
  if (lignes.length >= 3) {
    final tailles = lignes.map((l) => l.taille).toList()..sort();
    final mediane = tailles[tailles.length ~/ 2];
    for (final l in lignes) {
      if (l.taille > mediane * 0.8 && l.taille < mediane * 1.3) l.taille = mediane;
    }
  }
  lignes.sort((a, b) {
    // Même ligne visuelle (deux colonnes, citation en marge) : de gauche à droite.
    if ((a.milieu - b.milieu).abs() < min(a.taille, b.taille) * 0.5) return a.gauche.compareTo(b.gauche);
    return a.milieu.compareTo(b.milieu);
  });
  return lignes;
}

/// L'OCR colle les petits chiffres d'appel de note au mot (« matin.2 »,
/// « pouvoir12 ») : on les retire. Un nombre séparé par une espace reste.
String _sansAppelDeNote(String t) => t
    .replaceAll(RegExp(r'(?<=[a-zà-ÿ][.,;:!?»”)])[0-9]{1,3}(?=\s|$)'), '')
    .replaceAll(RegExp(r'(?<=[a-zà-ÿ]{3})[0-9]{1,3}(?=[\s.,;:!?]|$)'), '');
