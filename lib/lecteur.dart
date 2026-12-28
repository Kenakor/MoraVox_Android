// Lecteur : enchaîne les phrases d'un livre, prépare les suivantes à
// l'avance et les place dans une file de lecture audio. La file continue
// écran éteint (service de lecture Android, commandes sur l'écran de
// verrouillage).

import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import 'donnees.dart';
import 'prononciation.dart' show decouperPourVoix;
import 'journal.dart';
import 'tts_engine.dart';

/// Journal du lecteur (visible seulement en mode test/débogage).
void _log(String m) {
  if (kDebugMode) debugPrint('MORAVOX-LECTEUR $m');
}

class Lecteur extends ChangeNotifier {
  final Donnees donnees;
  Lecteur(this.donnees);

  late TtsEngine moteur = TtsEngine(voixParId(donnees.reglages.voix));

  /// Temps de calcul et durée du son produits (pour mesurer la fluidité).
  double secondesCalcul = 0, secondesAudio = 0;

  /// Délai entre « lire » et le premier son de la dernière lecture lancée.
  Duration? delaiPremierSon;
  DateTime? _demandeLecture;
  final AudioPlayer _player = AudioPlayer();

  String etatMoteur = 'Chargement de la voix…';
  bool moteurPret = false;
  String? erreurMoteur;

  Livre? livre;
  ContenuLivre? contenu;
  int index = 0;
  bool enLecture = false;
  bool enPreparation = false;

  int _session = 0;
  int? _pompeSession;
  final List<int> _indices = []; // phrase de chaque élément de la file
  final List<String> _fichiers = [];
  int _prochaine = 0; // prochaine phrase à préparer
  int _nettoyeJusqua = 0;
  int? _reprendreA; // élément où reprendre après une attente de calcul
  bool _chargement = false;
  bool _exemple = false; // un exemple de voix joue (pas un livre)

  Timer? _compteur;

  Future<void> init() async {
    // Temps d'écoute : compté toutes les 10 s tant que la voix joue.
    _compteur = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!_exemple && _player.playing && _player.processingState == ProcessingState.ready) {
        donnees.ajouterEcoute(10);
      }
    });
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.speech());
    // Un appel ou une autre appli qui joue du son met la lecture en pause.
    session.interruptionEventStream.listen((e) {
      if (e.begin && enLecture) pause();
    });
    session.becomingNoisyEventStream.listen((_) {
      if (enLecture) pause(); // écouteurs débranchés
    });

    _player.currentIndexStream.listen(_surChangementElement);
    _player.playerStateStream.listen(_surEtatLecteur);

    await _demarrerMoteur();
  }

  int _generationMoteur = 0;

  Future<void> _demarrerMoteur() async {
    final gen = ++_generationMoteur;
    final m = moteur;
    try {
      await m.init((e) {
        if (gen != _generationMoteur) return;
        etatMoteur = e;
        notifyListeners();
      });
      // Une autre voix a été choisie pendant le chargement : celle-ci ne
      // sert plus, on la libère tout de suite.
      if (gen != _generationMoteur || !identical(m, moteur)) {
        m.fermer();
        return;
      }
      moteurPret = true;
      erreurMoteur = null;
      etatMoteur = 'Voix prête';
      // « Écouter » touché avant que la voix soit prête : on part maintenant.
      final attendue = _attendVoix;
      _attendVoix = null;
      if (attendue != null && contenu != null) {
        notifyListeners();
        lire(attendue);
        return;
      }
    } catch (e) {
      if (gen != _generationMoteur) return;
      erreurMoteur = '$e';
      etatMoteur = 'Erreur de la voix : $e';
    }
    notifyListeners();
  }

  /// Fait entendre la voix choisie (Réglages).
  Future<void> direExemple() async {
    if (!moteurPret) return;
    await arreter();
    final a = await moteur.synthetiser(
      'Bonjour, je suis ${moteur.voix.nom}. Voici comment je lirai vos livres, au quinzième siècle comme aujourd\'hui.',
      vitesse: donnees.reglages.vitesse,
    );
    if (a == null) return;
    _exemple = true;
    try {
      await _player.setAudioSource(
        AudioSource.file(
          a.cheminWav,
          tag: MediaItem(id: a.cheminWav, title: 'Exemple de voix', artist: 'MoraVox'),
        ),
      );
      await _player.play(); // se termine à la fin de l'exemple
      await _player.stop();
    } catch (_) {
      // exemple interrompu : rien à faire
    } finally {
      _exemple = false;
      _supprimer(a.cheminWav);
    }
  }

  /// Change de voix (Siwis, Tom…) ; si on lisait, on reprend à la même phrase.
  String? _voixVoulue;

  Future<void> changerVoix(String id) async {
    // Comparé à la dernière voix demandée (pas au moteur) : deux touchers
    // rapides Tom puis Siwis doivent finir sur Siwis.
    if (id == (_voixVoulue ?? moteur.voix.id)) return;
    _voixVoulue = id;
    final relancer = enLecture;
    final ici = index;
    final livreAvant = livre?.id;
    await arreter();
    if (_voixVoulue != id) return; // un autre choix est arrivé entre-temps
    donnees.reglages.voix = id;
    await donnees.sauverReglages();
    if (_voixVoulue != id) return;
    moteurPret = false;
    moteur.fermer();
    moteur = TtsEngine(voixParId(id));
    notifyListeners();
    await _demarrerMoteur();
    if (relancer && moteurPret && livre?.id == livreAvant && identical(moteur.voix, voixParId(id))) lire(ici);
  }

  int get nbPhrases => contenu?.phrases.length ?? 0;
  int get pageCourante =>
      (contenu == null || contenu!.pages.isEmpty) ? 1 : contenu!.pages[index.clamp(0, nbPhrases - 1)];

  /// Appelé avant d'ouvrir un livre (réanalyse s'il est d'un ancien format).
  Future<void> Function(Livre)? avantOuverture;
  bool enMiseAJour = false;

  Future<void> ouvrirLivre(Livre l) async {
    if (livre?.id == l.id && (contenu != null || enMiseAJour)) return;
    await arreter();
    livre = l;
    contenu = null;
    if (avantOuverture != null) {
      enMiseAJour = true;
      notifyListeners();
      try {
        await avantOuverture!(l);
      } finally {
        enMiseAJour = false;
      }
      if (livre?.id != l.id) return; // un autre livre a été choisi entre-temps
    }
    ContenuLivre lu;
    try {
      lu = await _lireContenu(l);
    } catch (e) {
      journal('ouverture de « ${l.titre} » impossible : $e');
      if (livre?.id == l.id) {
        livre = null; // sinon l'écran resterait bloqué sur ce livre
        notifyListeners();
      }
      rethrow;
    }
    if (livre?.id != l.id) return; // un autre livre a été ouvert entre-temps
    contenu = lu;
    index = l.position.clamp(0, contenu!.phrases.length - 1);
    notifyListeners();
  }

  /// Texte du livre ; s'il est absent ou abîmé, il est refait depuis le PDF.
  Future<ContenuLivre> _lireContenu(Livre l) async {
    try {
      final lu = await donnees.contenu(l);
      if (lu.phrases.isNotEmpty) return lu;
      throw const FormatException('livre vide');
    } catch (e) {
      if (avantOuverture == null) rethrow;
      journal('texte de « ${l.titre} » illisible ($e) : refait depuis le PDF');
      l.formatImport = 0;
      enMiseAJour = true;
      notifyListeners();
      try {
        await avantOuverture!(l);
      } finally {
        enMiseAJour = false;
      }
      return donnees.contenu(l);
    }
  }

  /// Le livre ouvert est réanalysé : la lecture est bloquée (écran « mise à
  /// jour ») pendant [travail], puis le nouveau texte est chargé.
  Future<void> pendantReanalyse(Future<void> Function() travail) async {
    await arreter();
    final avant = contenu;
    if (livre != null) {
      contenu = null;
      enMiseAJour = true;
      notifyListeners();
    }
    try {
      await travail();
    } finally {
      enMiseAJour = false;
      if (livre != null) {
        try {
          await recharger();
        } catch (_) {
          contenu ??= avant;
          notifyListeners();
        }
      }
    }
  }

  /// Recharge le contenu du livre ouvert (après un réimport).
  Future<void> recharger() async {
    final l = livre;
    if (l == null) return;
    await arreter(); // l'ancienne file audio suit l'ancienne numérotation
    final lu = await donnees.contenu(l);
    if (livre?.id != l.id) return;
    contenu = lu;
    index = l.position.clamp(0, contenu!.phrases.length - 1);
    notifyListeners();
  }

  void fermerLivreSiSupprime() {
    if (livre != null && donnees.livreParId(livre!.id) == null) {
      arreter();
      livre = null;
      contenu = null;
      index = 0;
      notifyListeners();
    }
  }

  /// Lit à partir de la phrase [depuis].
  Future<void> lire(int depuis) async {
    if (contenu == null) return;
    if (!moteurPret) {
      if (erreurMoteur != null) return;
      index = depuis.clamp(0, nbPhrases - 1);
      _attendVoix = index;
      notifyListeners();
      return;
    }
    final s = ++_session;
    final cible = depuis.clamp(0, nbPhrases - 1);
    _demandeLecture = DateTime.now();
    index = cible;
    enLecture = true;
    enPreparation = true;
    // On oublie l'ancienne file AVANT d'arrêter le lecteur audio : sinon ses
    // derniers événements ramènent la position sur l'ancien passage.
    final anciens = List<String>.of(_fichiers);
    _indices.clear();
    _fichiers.clear();
    _nettoyeJusqua = 0;
    _reprendreA = null;
    _prochaine = cible;
    notifyListeners();
    await _player.stop();
    await _player.clearAudioSources();
    for (final f in anciens) {
      _supprimer(f);
    }
    if (s != _session) return;
    index = cible;
    _pompeSession = null;
    _pomper(s);
  }

  /// Phrase à lire dès que la voix sera chargée.
  int? _attendVoix;
  bool get attendVoix => _attendVoix != null;

  // ── Minuterie de sommeil ──
  Timer? _minuterie;
  DateTime? finMinuterie;
  bool arretFinChapitre = false;
  bool get minuterieActive => finMinuterie != null || arretFinChapitre;

  /// Met la lecture en pause après [d].
  void programmerArret(Duration d) {
    annulerMinuterie();
    finMinuterie = DateTime.now().add(d);
    _minuterie = Timer(d, _finMinuterie);
    notifyListeners();
  }

  /// Met la lecture en pause au prochain titre de chapitre.
  void programmerFinChapitre() {
    annulerMinuterie();
    arretFinChapitre = true;
    notifyListeners();
  }

  void annulerMinuterie() {
    _minuterie?.cancel();
    _minuterie = null;
    finMinuterie = null;
    arretFinChapitre = false;
    notifyListeners();
  }

  void _finMinuterie() {
    _attendVoix = null;
    if (enLecture) pause(); // la phrase coupée sera relue depuis son début
    annulerMinuterie();
  }

  /// Vrai si passer de la phrase [avant] à [apres] change de chapitre.
  static bool changeDeChapitre(ContenuLivre c, int avant, int apres) {
    if (apres <= avant || apres >= c.roles.length || c.roles[apres] != 2) return false;
    // Un titre sur deux lignes (« CHAPITRE I » puis son nom) ne compte qu'une fois.
    for (var k = avant; k < apres; k++) {
      if (c.roles[k] < 2) return true;
    }
    return false;
  }

  /// Phrases réellement envoyées au lecteur audio (pour les tests).
  List<int> get fileAudio => List.unmodifiable(_indices);

  void pause() {
    // La préparation des phrases suivantes continue (sans jouer) : la
    // couper au milieu ferait perdre la phrase en cours de calcul.
    enLecture = false;
    enPreparation = false;
    _player.pause();
    if (livre != null) donnees.memoriserPosition(livre!, index, forcer: true);
    notifyListeners();
  }

  /// Reprend à la phrase en cours (relue depuis son début).
  void reprendre() => lire(index);

  void basculer() => enLecture ? pause() : reprendre();

  void suivante() {
    if (index + 1 < nbPhrases) {
      enLecture ? lire(index + 1) : placer(index + 1);
    }
  }

  void precedente() {
    if (index > 0) enLecture ? lire(index - 1) : placer(index - 1);
  }

  void placer(int i) {
    if (nbPhrases == 0) return;
    index = i.clamp(0, nbPhrases - 1);
    if (_attendVoix != null) _attendVoix = index;
    if (livre != null) donnees.memoriserPosition(livre!, index, forcer: true);
    notifyListeners();
  }

  Future<void> arreter() async {
    _session++;
    _attendVoix = null;
    enLecture = false;
    enPreparation = false;
    await _player.stop();
    if (livre != null) donnees.memoriserPosition(livre!, index, forcer: true);
    notifyListeners();
  }

  /// Change la vitesse ; si on lit, on repart de la phrase en cours.
  Future<void> changerVitesse(double v) async {
    donnees.reglages.vitesse = v;
    await donnees.sauverReglages();
    if (enLecture) lire(index);
  }

  // ── File de lecture ──

  Future<void> _pomper(int s) async {
    if (_pompeSession == s) return;
    _pompeSession = s;
    try {
      while (s == _session && contenu != null && _prochaine < contenu!.phrases.length) {
        final courant = _player.currentIndex ?? 0;
        if (_indices.length - 1 - courant >= 4) break; // 4 phrases d'avance
        final i = _prochaine++;
        final c = contenu!;
        final l = livre!;
        if (i < c.roles.length && c.roles[i] >= 3) continue; // sommaire : pas lu
        // Une longue phrase est calculée en plusieurs morceaux : le premier
        // se fait entendre sans attendre la fin du calcul des suivants.
        final morceaux = decouperPourVoix(c.phrases[i]);
        for (var m = 0; m < morceaux.length; m++) {
          final dernier = m == morceaux.length - 1;
          PhraseAudio? audio;
          try {
            audio = await moteur.synthetiser(
              morceaux[m],
              vitesse: donnees.reglages.vitesse,
              pauseApres: dernier ? _pause(c, i) : 0.05,
            );
          } catch (e) {
            _log('synthèse impossible phrase $i : $e');
            audio = null; // phrase impossible à dire : on passe
          }
          if (s != _session) {
            if (audio != null) _supprimer(audio.cheminWav);
            return;
          }
          if (audio == null) {
            _log('phrase $i sans audio');
            continue;
          }
          secondesCalcul += audio.dureeCalcul;
          secondesAudio += audio.dureeAudio;
          final source = AudioSource.file(
            audio.cheminWav,
            tag: MediaItem(
              id: audio.cheminWav,
              title: l.titre,
              album: 'Page ${c.pages[i]} sur ${l.nbPages}',
              artist: 'MoraVox',
            ),
          );
          _indices.add(i);
          _fichiers.add(audio.cheminWav);
          _log(
            'ajout phrase $i en position ${_indices.length - 1} (lecteur: ${_player.currentIndex}, ${_player.processingState.name})',
          );
          try {
            if (_indices.length == 1) {
              // Pendant le chargement, le lecteur audio signale « prêt, en
              // pause » : ce n'est pas une pause demandée par l'utilisateur.
              _chargement = true;
              await _player.setAudioSources([source]);
              if (s == _session && enLecture) _player.play();
            } else {
              await _player.addAudioSource(source);
              // La lecture attendait cette phrase : on repart exactement d'elle
              // (une seule fois, pour ne jamais sauter de phrase).
              final reprise = _reprendreA;
              if (reprise != null && reprise < _indices.length && s == _session && enLecture) {
                _reprendreA = null;
                _log('reprise à la position $reprise');
                _chargement = true;
                await _player.seek(Duration.zero, index: reprise);
                if (s == _session && enLecture) _player.play();
              }
            }
          } on PlayerInterruptedException {
            return; // un autre passage a été choisi pendant le chargement
          } finally {
            _chargement = false;
          }
        }
      }
    } finally {
      if (_pompeSession == s) _pompeSession = null;
    }
    // Fin du livre : rien à préparer et dernière phrase terminée.
    if (s == _session &&
        contenu != null &&
        _prochaine >= contenu!.phrases.length &&
        (_player.processingState == ProcessingState.completed || (_indices.isEmpty && enLecture))) {
      _finDuLivre(); // dernière phrase finie, ou plus rien à dire (sommaire final…)
    }
  }

  void _surChangementElement(int? i) {
    if (_exemple) return;
    _log('élément courant $i -> phrase ${i != null && i < _indices.length ? _indices[i] : '-'} (enLecture $enLecture)');
    if (i == null || i >= _indices.length || !enLecture) return;
    final avant = index;
    index = _indices[i];
    if (arretFinChapitre && changeDeChapitre(contenu!, avant, index)) {
      _finMinuterie();
      return;
    }
    if (_player.playing) enPreparation = false;
    if (_demandeLecture != null && _player.playing) {
      delaiPremierSon = DateTime.now().difference(_demandeLecture!);
      _demandeLecture = null;
    }
    if (livre != null) donnees.memoriserPosition(livre!, index);
    // Effacer les fichiers audio déjà lus.
    if (i - 2 > _nettoyeJusqua) {
      _supprimerFichiers(_nettoyeJusqua, i - 2);
      _nettoyeJusqua = i - 2;
    }
    notifyListeners();
    _pomper(_session);
  }

  void _surEtatLecteur(PlayerState etat) {
    if (_exemple) return;
    _log(
      'état ${etat.processingState.name} playing=${etat.playing} courant=${_player.currentIndex} file=${_indices.length}',
    );
    // Pause ou lecture demandée depuis l'écran de verrouillage. On compare
    // avec l'état RÉEL du lecteur audio, pas avec celui de l'événement :
    // un « prêt, pas encore en lecture » qui arrive juste après le
    // chargement d'une phrase n'est pas une pause de l'utilisateur.
    final joue = _player.playing;
    if (etat.processingState == ProcessingState.ready && joue && enLecture && enPreparation) {
      enPreparation = false; // la voix joue vraiment
      notifyListeners();
    }
    if (etat.processingState == ProcessingState.ready &&
        !_chargement &&
        etat.playing == joue &&
        joue != enLecture &&
        !enPreparation) {
      if (joue) {
        // Reprise depuis l'écran de verrouillage : on continue la même file,
        // sans relancer la préparation (cela ferait perdre une phrase).
        enLecture = true;
        _pomper(_session);
      } else {
        enLecture = false;
        if (livre != null) donnees.memoriserPosition(livre!, index, forcer: true);
      }
      notifyListeners();
    }
    // Arrêt depuis la notification : la lecture est finie, pas en attente.
    if (etat.processingState == ProcessingState.idle &&
        _player.processingState == ProcessingState.idle &&
        enLecture &&
        !enPreparation &&
        !_chargement) {
      _session++;
      _reprendreA = null;
      enLecture = false;
      if (livre != null) donnees.memoriserPosition(livre!, index, forcer: true);
      notifyListeners();
      return;
    }
    if (etat.processingState == ProcessingState.completed && enLecture) {
      // Fin du livre seulement si plus rien n'est en calcul : la dernière
      // phrase (ou son dernier morceau) peut encore être en préparation.
      if (contenu != null && _prochaine >= contenu!.phrases.length && _pompeSession == null) {
        _finDuLivre();
      } else {
        // Le lecteur audio s'est arrêté au bout de la file. On repart de
        // l'élément qui suit celui qu'il vient de finir : soit il a été
        // ajouté entre-temps (on le lance tout de suite), soit il est encore
        // en calcul (on le lancera dès qu'il sera prêt). Ne jamais viser
        // « la fin de la file » : la phrase ajoutée juste avant l'arrêt
        // serait sautée.
        final suivant = (_player.currentIndex ?? (_indices.length - 1)) + 1;
        if (suivant < _indices.length) {
          _reprendreA = null;
          _player.seek(Duration.zero, index: suivant).then((_) {
            if (enLecture) _player.play();
          }, onError: (_) {});
        } else {
          _reprendreA ??= suivant;
          enPreparation = true;
          notifyListeners();
          _pomper(_session);
        }
      }
    }
  }

  /// Silence après une phrase, pour respirer comme un lecteur humain.
  double _pause(ContenuLivre c, int i) {
    final role = i < c.roles.length ? c.roles[i] : 0;
    final suivantTitre = i + 1 < c.roles.length && c.roles[i + 1] == 2;
    var p = switch (role) {
      2 => 1.0,
      1 => 0.55,
      _ => 0.08,
    };
    if (suivantTitre) p = p < 1.0 ? 1.0 : p;
    return p / donnees.reglages.vitesse.clamp(0.5, 2.0);
  }

  void _finDuLivre() {
    if (livre != null) donnees.marquerTermine(livre!);
    enLecture = false;
    enPreparation = false;
    _session++;
    if (livre != null) {
      donnees.memoriserPosition(livre!, nbPhrases - 1, forcer: true);
    }
    notifyListeners();
  }

  void _supprimerFichiers(int de, int a) {
    for (var k = de; k < a && k < _fichiers.length; k++) {
      _supprimer(_fichiers[k]);
    }
  }

  void _supprimer(String chemin) {
    File(chemin).delete().catchError((_) => File(chemin));
  }

  @override
  void dispose() {
    _compteur?.cancel();
    _minuterie?.cancel();
    _player.dispose();
    moteur.fermer();
    super.dispose();
  }
}
