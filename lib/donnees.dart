// Données de l'appli : bibliothèque, carnet et réglages, enregistrés en JSON
// dans le dossier privé de l'appli (rien ne sort du téléphone).

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'journal.dart';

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
  DateTime? termineLe;
  bool titreChoisi; // renommé à la main : ne plus jamais « nettoyer » ce titre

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
    this.termineLe,
    this.titreChoisi = false,
  });

  /// À montrer dans « En cours » : pas fini, ou fini puis recommencé.
  bool get enCours => termineLe == null || (position < nbPhrases - 1 && progression < 0.98);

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
        'termineLe': termineLe?.toIso8601String(),
        'titreChoisi': titreChoisi,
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
        termineLe: j['termineLe'] == null ? null : DateTime.parse(j['termineLe']),
        titreChoisi: j['titreChoisi'] ?? false,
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
  String? livreId; // rattaché au nouveau livre après une restauration
  final String? titreLivre;
  int? phrase; // recalculé quand le livre est réanalysé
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
  String theme; // 'auto', 'clair' ou 'sombre'
  bool modePage; // lecture : vraie page du PDF au lieu du texte remis en forme
  String voix; // 'siwis' ou 'tom'
  String tri; // bibliothèque : 'lecture', 'ajout', 'titre' ou 'progression'
  Reglages({this.vitesse = 1.0, this.taillePolice = 18, this.filtrerEntetes = true, this.theme = 'auto', this.modePage = false, this.voix = 'siwis', this.tri = 'lecture'});

  Map<String, dynamic> toJson() => {
        'vitesse': vitesse,
        'taillePolice': taillePolice,
        'filtrerEntetes': filtrerEntetes,
        'theme': theme,
        'modePage': modePage,
        'voix': voix,
        'tri': tri,
      };
  factory Reglages.fromJson(Map<String, dynamic> j) => Reglages(
        vitesse: (j['vitesse'] as num?)?.toDouble() ?? 1.0,
        taillePolice: (j['taillePolice'] as num?)?.toDouble() ?? 18,
        filtrerEntetes: j['filtrerEntetes'] ?? true,
        theme: j['theme'] ?? 'auto',
        modePage: j['modePage'] ?? false,
        voix: j['voix'] ?? 'siwis',
        tri: j['tri'] ?? 'lecture',
      );
}

/// Accès unique aux données, avec notification des écrans à chaque changement.
class Donnees extends ChangeNotifier {
  late Directory _dossier;
  List<Livre> livres = [];
  List<Note> carnet = [];
  Reglages reglages = Reglages();
  /// Secondes d'écoute par jour (« 2026-12-18 » → 1260).
  Map<String, int> ecoute = {};
  int objectifAnnuel = 12;
  int objectifJour = 15; // minutes
  /// Exploits ponctuels (oiseau de nuit, lève-tôt, vitesse…).
  Set<String> exploits = {};
  /// Trophées déjà annoncés à l'utilisateur.
  Set<String> trophesVus = {};
  /// Jour où le suivi a commencé (pour ne pas compter de retard avant).
  DateTime debutSuivi = DateTime.now();

  Directory get dossier => _dossier;
  Directory get dossierLivres => Directory(p.join(_dossier.path, 'livres'));

  Future<void> charger() async {
    await chargerDepuis(await getApplicationDocumentsDirectory());
  }

  @visibleForTesting
  Future<void> chargerDepuis(Directory dossierAppli) async {
    _dossier = dossierAppli;
    initJournal(_dossier.path);
    await dossierLivres.create(recursive: true);
    livres = await _lireListe('livres.json', Livre.fromJson);
    if (_illisibles.contains('livres.json')) await _retrouverLivres();
    carnet = await _lireListe('carnet.json', Note.fromJson);
    final st = await _lire('stats.json');
    if (st is Map) {
      ecoute = (st['ecoute'] as Map? ?? {}).map((k, v) => MapEntry('$k', (v as num).toInt()));
      objectifAnnuel = (st['objectifAnnuel'] as num?)?.toInt() ?? 12;
      objectifJour = (st['objectifJour'] as num?)?.toInt() ?? 15;
      exploits = ((st['exploits'] as List?) ?? []).cast<String>().toSet();
      trophesVus = ((st['trophesVus'] as List?) ?? []).cast<String>().toSet();
    }
    final debut = st is Map ? DateTime.tryParse('${st['debutSuivi'] ?? ''}') : null;
    if (debut != null) {
      debutSuivi = debut;
    } else {
      final jours = ecoute.keys.map(DateTime.tryParse).whereType<DateTime>().toList()..sort();
      final now = DateTime.now();
      debutSuivi = jours.isNotEmpty ? jours.first : DateTime(now.year, now.month, now.day);
      if (st is Map) await sauverStats();
    }
    // Titres importés avant le nettoyage des noms de fichiers.
    var titresChanges = false;
    for (final l in livres) {
      if (l.titreChoisi) continue;
      final propre = nettoyerTitre(l.titre);
      if (propre != l.titre) {
        l.titre = propre;
        titresChanges = true;
      }
    }
    if (titresChanges) await _ecrire('livres.json', livres.map((l) => l.toJson()).toList());
    final r = await _lire('reglages.json');
    if (r is Map<String, dynamic>) reglages = Reglages.fromJson(r);
    notifyListeners();
  }

  Future<dynamic> _lire(String nom) async {
    final f = File(p.join(_dossier.path, nom));
    final secours = File('${f.path}.bak');
    if (await f.exists()) {
      try {
        return jsonDecode(await f.readAsString());
      } catch (e) {
        // Mis de côté, jamais écrasé : il reste peut-être récupérable.
        journal('$nom illisible ($e) : copie de secours utilisée');
        _illisibles.add(nom);
        await f.rename('${f.path}.abime');
      }
    }
    if (!await secours.exists()) return null;
    try {
      final d = jsonDecode(await secours.readAsString());
      _illisibles.remove(nom); // la copie de secours suffit
      return d;
    } catch (e) {
      journal('copie de secours de $nom illisible : $e');
      _illisibles.add(nom);
      return null;
    }
  }

  /// Fichiers dont ni l'original ni la copie de secours n'ont pu être lus.
  final Set<String> _illisibles = {};

  /// Lit une liste ; une entrée abîmée est sautée au lieu d'empêcher
  /// l'appli de démarrer.
  Future<List<T>> _lireListe<T>(String nom, T Function(Map<String, dynamic>) lire) async {
    final brut = await _lire(nom);
    if (brut is! List) return [];
    final bons = <T>[];
    var sautees = 0;
    for (final e in brut) {
      try {
        bons.add(lire(e as Map<String, dynamic>));
      } catch (_) {
        sautees++;
      }
    }
    if (sautees > 0) {
      journal('$nom : $sautees entrée(s) abîmée(s) sautée(s)');
      await File(p.join(_dossier.path, '$nom.abime')).writeAsString(jsonEncode(brut), flush: true);
    }
    return bons;
  }

  /// La liste des livres est perdue, mais les livres sont encore là : on la
  /// refait depuis leurs fichiers (seuls titre et position sont perdus).
  Future<void> _retrouverLivres() async {
    for (final f in dossierLivres.listSync().whereType<File>()) {
      if (p.extension(f.path) != '.pdf') continue;
      final id = p.basenameWithoutExtension(f.path);
      try {
        final j = jsonDecode(await File(p.join(dossierLivres.path, '$id.json')).readAsString());
        final pages = (j['pages'] as List).cast<int>();
        if (pages.isEmpty) continue;
        livres.add(Livre(
          id: id,
          titre: 'Livre retrouvé ${livres.length + 1}',
          fichierPdf: f.path,
          ajoute: await f.lastModified(),
          nbPages: pages.reduce((a, b) => a > b ? a : b),
          nbPhrases: pages.length,
        ));
      } catch (_) {}
    }
    journal('liste des livres refaite : ${livres.length} livre(s)');
    if (livres.isNotEmpty) await _ecrire('livres.json', livres.map((l) => l.toJson()).toList());
  }

  /// Écritures en cours, par fichier : deux sauvegardes du même fichier
  /// ne doivent jamais se croiser (la 2e trouvait le .tmp déjà renommé).
  final Map<String, Future<void>> _ecritures = {};

  Future<void> _ecrire(String nom, Object donnees) {
    final texte = jsonEncode(donnees); // l'état à l'instant de l'appel
    final avant = _ecritures[nom] ?? Future<void>.value();
    final suite = avant.catchError((_) {}).then((_) async {
      final f = File(p.join(_dossier.path, nom));
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(texte, flush: true);
      // La version précédente devient la copie de secours.
      if (await f.exists()) await f.rename('${f.path}.bak');
      await tmp.rename(f.path);
    });
    _ecritures[nom] = suite;
    return suite;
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

  // ── Statistiques ──
  static String jour(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> sauverStats() async {
    await _ecrire('stats.json', {
      'ecoute': ecoute,
      'objectifAnnuel': objectifAnnuel,
      'objectifJour': objectifJour,
      'exploits': exploits.toList(),
      'trophesVus': trophesVus.toList(),
      'debutSuivi': Donnees.jour(debutSuivi),
    });
    notifyListeners();
  }

  DateTime _derniereSauvegardeStats = DateTime(2000);
  void ajouterEcoute(int secondes) {
    final maintenant = DateTime.now();
    if (maintenant.hour < 5) exploits.add('nuit');
    if (maintenant.hour >= 5 && maintenant.hour < 7) exploits.add('matin');
    if (reglages.vitesse >= 1.5) exploits.add('vitesse');
    if (reglages.vitesse <= 0.8) exploits.add('lent');
    if (maintenant.weekday == DateTime.sunday &&
        jourActif(_veille(maintenant))) {
      exploits.add('weekend');
    }
    final j = jour(DateTime.now());
    ecoute[j] = (ecoute[j] ?? 0) + secondes;
    if (DateTime.now().difference(_derniereSauvegardeStats).inSeconds >= 30) {
      _derniereSauvegardeStats = DateTime.now();
      sauverStats();
    } else {
      notifyListeners();
    }
  }

  /// Un jour compte dans la série à partir d'une minute d'écoute.
  bool jourActif(DateTime d) => (ecoute[jour(d)] ?? 0) >= 60;

  /// Le jour d'avant au calendrier (un jour de changement d'heure ne dure
  /// pas 24 h : retirer 24 h casserait la série).
  static DateTime _veille(DateTime d) => DateTime(d.year, d.month, d.day - 1);

  int get serie {
    var d = DateTime.now();
    if (!jourActif(d)) d = _veille(d);
    var n = 0;
    while (jourActif(d)) {
      n++;
      d = _veille(d);
    }
    return n;
  }

  int get record {
    final jours = ecoute.entries.where((e) => e.value >= 60).map((e) => DateTime.parse(e.key)).toList()..sort();
    var best = 0, cur = 0;
    DateTime? prec;
    for (final d in jours) {
      cur = (prec != null && _veille(d) == prec) ? cur + 1 : 1;
      if (cur > best) best = cur;
      prec = d;
    }
    return best;
  }

  int secondesDepuis(DateTime debut) => ecoute.entries
      .where((e) => !DateTime.parse(e.key).isBefore(DateTime(debut.year, debut.month, debut.day)))
      .fold(0, (a, e) => a + e.value);

  int get secondesTotal => ecoute.values.fold(0, (a, b) => a + b);

  int livresTerminesEn(int annee) =>
      livres.where((l) => l.termineLe?.year == annee).length;

  Future<void> marquerTermine(Livre l) async {
    if (l.termineLe != null) return;
    l.termineLe = DateTime.now();
    await sauverLivres();
  }

  // ── Livres ──
  Future<void> ajouterLivre(Livre livre, ContenuLivre contenu, {int? formatImport}) async {
    // Écrit à côté puis renomme : un arrêt brutal ne laisse jamais un
    // livre à moitié écrit.
    final f = File(p.join(dossierLivres.path, '${livre.id}.json'));
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
        jsonEncode({
          'phrases': contenu.phrases,
          'pages': contenu.pages,
          'roles': contenu.roles,
        }),
        flush: true);
    await tmp.rename(f.path);
    if (formatImport != null) livre.formatImport = formatImport;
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
      File(livre.fichierPdf),
      File('${p.withoutExtension(livre.fichierPdf)}.ocr.json'), // lecture des scans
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

  // ── Positions restaurées, en attente du PDF correspondant ──
  Future<List<Map<String, dynamic>>> lireAttente() =>
      _lireListe('attente.json', (m) => m);
  Future<void> ecrireAttente(List<Map<String, dynamic>> l) => _ecrire('attente.json', l);

  // ── Carnet ──
  Future<void> ajouterNote(Note n, {int place = 0}) async {
    carnet.insert(place.clamp(0, carnet.length), n);
    await sauverCarnet();
  }

  Future<void> supprimerNote(Note n) async {
    carnet.removeWhere((e) => e.id == n.id);
    await sauverCarnet();
  }
}

String nouvelId() =>
    DateTime.now().microsecondsSinceEpoch.toRadixString(36);

/// Retire du titre les restes de nom de fichier (sites de téléchargement,
/// numéros de copie, tirets bas…).
String nettoyerTitre(String brut) {
  var t = brut.replaceAll(RegExp(r'[_]+'), ' ');
  t = t.replaceAll(
      RegExp(
          r"[\(\[]?\b(z-?lib(rary)?(\.?org)?|z-?liborg|1lib|libgen(\.\w+)?|lib\.?rus\.?ec|oceanofpdf(\.com)?|pdfdrive(\.com)?|anna'?s archive|www\.[\w.-]+|ebook-?gratuit\w*)\b[\)\]]?",
          caseSensitive: false),
      ' ');
  t = t.replaceAll(RegExp(r'\s*[\(\[]\s*\d{1,2}\s*[\)\]]\s*$'), ' '); // « (1) »
  t = t.replaceAll(RegExp(r'\b[0-9a-f]{16,}\b', caseSensitive: false), ' ');
  t = t.replaceAll(RegExp(r'\s*(--|-|–|—|\.|,)\s*$'), '');
  t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  t = t.replaceAll(RegExp(r'^[\s\-–—.,]+|[\s\-–—.,]+$'), '').trim();
  if (t.isEmpty) return brut.trim().isEmpty ? 'Sans titre' : brut.trim();
  return t[0].toUpperCase() + t.substring(1);
}
