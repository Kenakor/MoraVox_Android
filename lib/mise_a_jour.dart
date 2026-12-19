// Réanalyse automatique des livres déjà importés quand la façon de lire
// les pages s'améliore : plus besoin de « Réimporter » à la main.

import 'dart:io';

import 'package:flutter/foundation.dart';

import 'donnees.dart';
import 'import_pdf.dart';

/// Instance partagée (créée au démarrage).
MiseAJourLivres? miseAJourLivres;

class MiseAJourLivres extends ChangeNotifier {
  final Donnees donnees;
  MiseAJourLivres(this.donnees);

  final Map<String, Future<void>> _enCours = {};
  int faits = 0, total = 0;
  String? titreEnCours;
  int page = 0, pages = 0;

  bool get active => titreEnCours != null;

  bool aJour(Livre l) =>
      l.formatImport >= versionAnalyse || !File(l.fichierPdf).existsSync();

  /// Met à jour un livre (une seule fois, même si on le demande deux fois).
  Future<void> livre(Livre l) {
    if (aJour(l)) return Future.value();
    return _enCours.putIfAbsent(l.id, () async {
      titreEnCours = l.titre;
      page = 0;
      pages = l.nbPages;
      notifyListeners();
      try {
        await reimporterPdf(donnees, l, progression: (p, t) {
          page = p;
          pages = t;
          notifyListeners();
        });
      } catch (e) {
        debugPrint('Mise à jour de « ${l.titre} » impossible : $e');
      }
      faits++;
      titreEnCours = null;
      // Oublier la tâche finie : « Réanalyser tous les livres » doit pouvoir
      // relancer ce livre plus tard dans la même session.
      _enCours.remove(l.id);
      notifyListeners();
    });
  }

  /// Réanalyse un livre même à jour (« Réimporter » de la Bibliothèque).
  Future<void> forcer(Livre l) async {
    await _enCours[l.id]; // attendre une réanalyse déjà lancée
    l.formatImport = 0;
    await livre(l);
  }

  /// Tous les livres en retard, l'un après l'autre.
  Future<void> tout() async {
    final aFaire = donnees.livres.where((l) => !aJour(l)).toList();
    total = aFaire.length;
    faits = 0;
    for (final l in aFaire) {
      await livre(l);
    }
    total = 0;
    notifyListeners();
  }
}
