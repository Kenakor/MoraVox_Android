// Données de l'appli : bibliothèque, carnet et réglages, enregistrés en JSON
// dans le dossier privé de l'appli (rien ne sort du téléphone).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class Livre {
  final String id;
  String titre;
  final String fichierPdf; // copie du PDF dans l'appli
  final DateTime ajoute;
  int nbPages;
  int nbPhrases;
  int formatImport; // 2 = titres et paragraphes reconnus
  int position; // index de la phrase où reprendre
  DateTime? derniereLecture;

  Livre({
    required this.id,
    required this.titre,
    required this.fichierPdf,
    required this.ajoute,
    required this.nbPages,
    required this.nbPhrases,
    this.position = 0,
    this.derniereLecture,
    this.formatImport = 2,
  });

  double get progression => nbPhrases == 0 ? 0 : position / nbPhrases;

  Map<String, dynamic> toJson() => {
        'id': id,
        'titre': titre,
        'fichierPdf': fichierPdf,
        'ajoute': ajoute.toIso8601String(),
        'nbPages': nbPages,
        'nbPhrases': nbPhrases,
        'position': position,
        'formatImport': formatImport,
        'derniereLecture': derniereLecture?.toIso8601String(),
      };

  factory Livre.fromJson(Map<String, dynamic> j) => Livre(
        id: j['id'],
        titre: j['titre'],
        fichierPdf: j['fichierPdf'],
        ajoute: DateTime.parse(j['ajoute']),
        nbPages: j['nbPages'],
        nbPhrases: j['nbPhrases'],
        position: j['position'] ?? 0,
        formatImport: j['formatImport'] ?? 1,
        derniereLecture: j['derniereLecture'] == null
            ? null
            : DateTime.parse(j['derniereLecture']),
      );
}

class ContenuLivre {
  final List<String> phrases;
  final List<int> pages;
  final List<int> roles; // 0 normal, 1 fin de paragraphe, 2 titre
  ContenuLivre(this.phrases, this.pages, this.roles);
}

enum TypeNote { citation, signet, mot, note }

const nomsTypes = {
  TypeNote.citation: 'Citation',
  TypeNote.signet: 'Signet',
  TypeNote.mot: 'Mot',
  TypeNote.note: 'Note',
};

class Note {
  final String id;
  final TypeNote type;
  String texte;
  final String? contexte; // phrase d'origine (pour un mot)
  final String? livreId;
  final String? titreLivre;
  final int? phrase;
  final int? page;
  final DateTime date;

  Note({
    required this.id,
    required this.type,
    required this.texte,
    this.contexte,
    this.livreId,
    this.titreLivre,
    this.phrase,
    this.page,
    required this.date,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type.name,
        'texte': texte,
        'contexte': contexte,
        'livreId': livreId,
        'titreLivre': titreLivre,
        'phrase': phrase,
        'page': page,
        'date': date.toIso8601String(),
      };

  factory Note.fromJson(Map<String, dynamic> j) => Note(
        id: j['id'],
        type: TypeNote.values.byName(j['type']),
        texte: j['texte'],
        contexte: j['contexte'],
        livreId: j['livreId'],
        titreLivre: j['titreLivre'],
        phrase: j['phrase'],
        page: j['page'],
        date: DateTime.parse(j['date']),
      );
}

class Reglages {
  double vitesse;
  double taillePolice;
  bool filtrerEntetes;
  Reglages({this.vitesse = 1.0, this.taillePolice = 18, this.filtrerEntetes = true});

  Map<String, dynamic> toJson() => {
        'vitesse': vitesse,
        'taillePolice': taillePolice,
        'filtrerEntetes': filtrerEntetes,
      };
  factory Reglages.fromJson(Map<String, dynamic> j) => Reglages(
        vitesse: (j['vitesse'] as num?)?.toDouble() ?? 1.0,
        taillePolice: (j['taillePolice'] as num?)?.toDouble() ?? 18,
        filtrerEntetes: j['filtrerEntetes'] ?? true,
      );
}

/// Accès unique aux données, avec notification des écrans à chaque changement.
class Donnees extends ChangeNotifier {
  late Directory _dossier;
  List<Livre> livres = [];
  List<Note> carnet = [];
  Reglages reglages = Reglages();

  Directory get dossierLivres => Directory(p.join(_dossier.path, 'livres'));

  Future<void> charger() async {
    _dossier = await getApplicationDocumentsDirectory();
    await dossierLivres.create(recursive: true);
    livres = (await _lire('livres.json') as List? ?? [])
        .map((e) => Livre.fromJson(e))
        .toList();
    carnet = (await _lire('carnet.json') as List? ?? [])
        .map((e) => Note.fromJson(e))
        .toList();
    final r = await _lire('reglages.json');
    if (r is Map<String, dynamic>) reglages = Reglages.fromJson(r);
    notifyListeners();
  }

  Future<dynamic> _lire(String nom) async {
    final f = File(p.join(_dossier.path, nom));
    if (!await f.exists()) return null;
    try {
      return jsonDecode(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  Future<void> _ecrire(String nom, Object donnees) async {
    final f = File(p.join(_dossier.path, nom));
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(donnees), flush: true);
    await tmp.rename(f.path);
  }

  Future<void> sauverLivres() async {
    await _ecrire('livres.json', livres.map((l) => l.toJson()).toList());
    notifyListeners();
  }

  Future<void> sauverCarnet() async {
    await _ecrire('carnet.json', carnet.map((n) => n.toJson()).toList());
    notifyListeners();
  }

  Future<void> sauverReglages() async {
    await _ecrire('reglages.json', reglages.toJson());
    notifyListeners();
  }

  void rafraichir() => notifyListeners();

  // ── Livres ──
  Future<void> ajouterLivre(Livre livre, ContenuLivre contenu) async {
    await File(p.join(dossierLivres.path, '${livre.id}.json')).writeAsString(
        jsonEncode({
      'phrases': contenu.phrases,
      'pages': contenu.pages,
      'roles': contenu.roles,
    }));
    if (!livres.any((l) => l.id == livre.id)) livres.insert(0, livre);
    await sauverLivres();
  }

  Future<ContenuLivre> contenu(Livre livre) async {
    final j = jsonDecode(await File(p.join(dossierLivres.path, '${livre.id}.json'))
        .readAsString());
    final phrases = (j['phrases'] as List).cast<String>();
    return ContenuLivre(
        phrases,
        (j['pages'] as List).cast<int>(),
        (j['roles'] as List?)?.cast<int>() ?? List.filled(phrases.length, 0));
  }

  Future<void> supprimerLivre(Livre livre) async {
    livres.removeWhere((l) => l.id == livre.id);
    for (final f in [
      File(p.join(dossierLivres.path, '${livre.id}.json')),
      File(livre.fichierPdf)
    ]) {
      if (await f.exists()) await f.delete();
    }
    await sauverLivres();
  }

  Livre? livreParId(String? id) {
    for (final l in livres) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// Enregistre la position de lecture (sans réécrire le fichier à chaque
  /// phrase : au plus une écriture toutes les 3 secondes).
  DateTime _derniereSauvegarde = DateTime(2000);
  void memoriserPosition(Livre livre, int index, {bool forcer = false}) {
    livre.position = index;
    livre.derniereLecture = DateTime.now();
    final maintenant = DateTime.now();
    if (forcer || maintenant.difference(_derniereSauvegarde).inSeconds >= 3) {
      _derniereSauvegarde = maintenant;
      sauverLivres();
    }
  }

  // ── Carnet ──
  Future<void> ajouterNote(Note n) async {
    carnet.insert(0, n);
    await sauverCarnet();
  }

  Future<void> supprimerNote(Note n) async {
    carnet.removeWhere((e) => e.id == n.id);
    await sauverCarnet();
  }
}

String nouvelId() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36);
