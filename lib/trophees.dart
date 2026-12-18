// Trophées, paliers et niveaux. Tout est calculé à partir des données
// (écoute, livres, carnet, exploits) : rien à enregistrer en plus.

import 'package:material_ui/material_ui.dart';

import 'donnees.dart';

class Palier {
  final String nom;
  final Color couleur;
  final int points;
  const Palier(this.nom, this.couleur, this.points);
}

const paliers = [
  Palier('Bronze', Color(0xFFCD7F32), 10),
  Palier('Argent', Color(0xFFB8C4D0), 25),
  Palier('Or', Color(0xFFFFC83D), 50),
  Palier('Platine', Color(0xFF7FE3E0), 100),
  Palier('Diamant', Color(0xFF8FB8FF), 200),
  Palier('Légende', Color(0xFFFF6BD6), 400),
  Palier('Mythe', Color(0xFFFF8A3D), 800),
];

/// Une famille de trophées : une mesure et des seuils successifs.
class Famille {
  final String id;
  final String nom;
  final IconData icone;
  final String unite; // pour l'affichage : « h », « jours »…
  final List<int> seuils;
  final int Function(Donnees d) mesure;
  final String Function(int seuil) libelle;
  const Famille(this.id, this.nom, this.icone, this.unite, this.seuils, this.mesure, this.libelle);

  int valeur(Donnees d) => mesure(d);

  /// Nombre de paliers atteints.
  int atteints(Donnees d) {
    final v = valeur(d);
    return seuils.where((s) => v >= s).length;
  }
}

/// Trophée unique (exploit).
class Exploit {
  final String id;
  final String nom;
  final String description;
  final IconData icone;
  final bool Function(Donnees d) obtenu;
  const Exploit(this.id, this.nom, this.description, this.icone, this.obtenu);
}

int _heures(Donnees d) => d.secondesTotal ~/ 3600;
int _finis(Donnees d) => d.livres.where((l) => l.termineLe != null).length;
int _notes(Donnees d, TypeNote t) => d.carnet.where((n) => n.type == t).length;
int _meilleurJour(Donnees d) =>
    d.ecoute.values.fold(0, (a, b) => a > b ? a : b) ~/ 60;
int _joursActifs(Donnees d) => d.ecoute.values.where((s) => s >= 60).length;

String _pl(int n, String mot) => '$n $mot${n > 1 ? 's' : ''}';

final familles = <Famille>[
  Famille('ecoute', 'Oreille d\'or', Icons.headphones, 'h',
      [1, 5, 10, 25, 50, 100, 250], _heures, (s) => '$s h d\'écoute au total'),
  Famille('serie', 'Flamme', Icons.local_fire_department, 'jours',
      [3, 7, 14, 30, 60, 100, 365], (d) => d.record, (s) => 'Série de $s jours d\'affilée'),
  Famille('finis', 'Dévoreur de livres', Icons.auto_stories, 'livres',
      [1, 3, 5, 10, 25, 50, 100], _finis, (s) => '${_pl(s, 'livre')} terminé${s > 1 ? 's' : ''}'),
  Famille('biblio', 'Bibliothécaire', Icons.local_library, 'livres',
      [1, 5, 10, 25, 50, 100, 200], (d) => d.livres.length, (s) => '${_pl(s, 'livre')} dans la bibliothèque'),
  Famille('citations', 'Collectionneur', Icons.format_quote, 'citations',
      [1, 10, 25, 50, 100, 250], (d) => _notes(d, TypeNote.citation), (s) => _pl(s, 'citation')),
  Famille('mots', 'Chercheur de mots', Icons.spellcheck, 'mots',
      [1, 10, 50, 100, 250], (d) => _notes(d, TypeNote.mot), (s) => '${_pl(s, 'mot')} noté${s > 1 ? 's' : ''}'),
  Famille('signets', 'Marque-page', Icons.bookmark, 'signets',
      [1, 10, 25, 50], (d) => _notes(d, TypeNote.signet), (s) => _pl(s, 'signet')),
  Famille('marathon', 'Marathonien', Icons.directions_run, 'min',
      [30, 60, 120, 180, 300], _meilleurJour, (s) => s < 60 ? '$s min en une journée' : '${s ~/ 60} h en une journée'),
  Famille('assidu', 'Assidu', Icons.event_available, 'jours',
      [7, 30, 100, 200, 365], _joursActifs, (s) => '$s jours d\'écoute au total'),
];

final exploits = <Exploit>[
  Exploit('nuit', 'Oiseau de nuit', 'Écouter entre minuit et 5 h', Icons.nightlight_round,
      (d) => d.exploits.contains('nuit')),
  Exploit('matin', 'Lève-tôt', 'Écouter entre 5 h et 7 h', Icons.wb_twilight,
      (d) => d.exploits.contains('matin')),
  Exploit('weekend', 'Week-end lecteur', 'Écouter le samedi et le dimanche', Icons.weekend,
      (d) => d.exploits.contains('weekend')),
  Exploit('vitesse', 'Lecture éclair', 'Écouter à vitesse ×1,5 ou plus', Icons.bolt,
      (d) => d.exploits.contains('vitesse')),
  Exploit('lent', 'Savourer', 'Écouter à vitesse ×0,8 ou moins', Icons.spa,
      (d) => d.exploits.contains('lent')),
  Exploit('objectifJour', 'Objectif du jour', 'Atteindre ton objectif quotidien', Icons.track_changes,
      (d) => d.ecoute.values.any((s) => s >= d.objectifJour * 60)),
  Exploit('objectifAn', 'Contrat rempli', 'Atteindre ton objectif de l\'année', Icons.flag,
      (d) => d.livresTerminesEn(DateTime.now().year) >= d.objectifAnnuel),
  Exploit('carnet', 'Plume complète', 'Utiliser les 4 types de notes du carnet', Icons.edit_note,
      (d) => TypeNote.values.every((t) => d.carnet.any((n) => n.type == t))),
  Exploit('mois', 'Mois parfait', 'Écouter chaque jour d\'un mois entier', Icons.calendar_month,
      _moisParfait),
  Exploit('deuxLivres', 'Double vie', 'Avoir deux livres commencés en même temps', Icons.library_books,
      (d) => d.livres.where((l) => l.termineLe == null && l.position > 0).length >= 2),
];

bool _moisParfait(Donnees d) {
  final mois = <String, int>{};
  for (final e in d.ecoute.entries) {
    if (e.value >= 60) mois[e.key.substring(0, 7)] = (mois[e.key.substring(0, 7)] ?? 0) + 1;
  }
  return mois.entries.any((e) {
    final p = e.key.split('-');
    return e.value >= DateTime(int.parse(p[0]), int.parse(p[1]) + 1, 0).day;
  });
}

/// Identifiants de tous les trophées obtenus (« serie:2 » = 2e palier).
Set<String> trophesObtenus(Donnees d) => {
      for (final f in familles)
        for (var k = 1; k <= f.atteints(d); k++) '${f.id}:$k',
      for (final e in exploits)
        if (e.obtenu(d)) e.id,
    };

int get nombreTotalTrophees =>
    familles.fold(0, (a, f) => a + f.seuils.length) + exploits.length;

/// Nom lisible d'un trophée à partir de son identifiant.
(String, String, IconData, Color) descriptionTrophee(String id) {
  if (id.contains(':')) {
    final p = id.split(':');
    final f = familles.firstWhere((f) => f.id == p[0]);
    final k = int.parse(p[1]);
    final pal = paliers[k - 1];
    return ('${f.nom} · ${pal.nom}', f.libelle(f.seuils[k - 1]), f.icone, pal.couleur);
  }
  final e = exploits.firstWhere((e) => e.id == id);
  return (e.nom, e.description, e.icone, const Color(0xFFFF8A3D));
}

// ── Points et niveaux ──

int points(Donnees d) {
  var p = 0;
  for (final f in familles) {
    for (var k = 0; k < f.atteints(d); k++) {
      p += paliers[k].points;
    }
  }
  p += exploits.where((e) => e.obtenu(d)).length * 40;
  p += d.secondesTotal ~/ 300; // 1 point par 5 minutes d'écoute
  return p;
}

const titresNiveaux = [
  'Curieux', 'Auditeur', 'Lecteur', 'Lecteur assidu', 'Passionné', 'Rat de bibliothèque',
  'Érudit', 'Lettré', 'Sage', 'Maître des mots', 'Grand maître', 'Légende vivante',
];

/// Points nécessaires pour atteindre le niveau n (n ≥ 1).
int seuilNiveau(int n) => n <= 1 ? 0 : 50 * (n - 1) * n ~/ 2 + 25 * (n - 1) * (n - 1);

({int niveau, String titre, int pts, int debut, int fin}) niveau(Donnees d) {
  final pts = points(d);
  var n = 1;
  while (pts >= seuilNiveau(n + 1)) {
    n++;
  }
  final titre = titresNiveaux[(n - 1).clamp(0, titresNiveaux.length - 1)];
  return (niveau: n, titre: titre, pts: pts, debut: seuilNiveau(n), fin: seuilNiveau(n + 1));
}
