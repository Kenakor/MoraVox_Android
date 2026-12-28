// Moteur de synthèse vocale hors ligne : voix Piper via sherpa-onnx.
//
// La phonétisation (texte -> phonèmes, espeak-ng « fr ») se fait sur
// l'isolate principal avec piper_phonemize ; le calcul de l'audio, lourd,
// tourne dans un isolate séparé pour ne pas figer l'interface.

import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:piper_phonemize/piper_phonemize.dart' as piper;
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'prononciation.dart';

/// Une voix embarquée dans l'APK.
class Voix {
  final String id; // nom court enregistré dans les réglages
  final String nom;
  final String description;
  final String dossierAsset; // ex. assets/voix/siwis
  final String fichierModele; // ex. fr_FR-siwis-medium.onnx
  final String langueEspeak; // ex. fr
  /// Volume : certaines voix sortent nettement plus bas que d'autres.
  final double gain;
  const Voix(this.id, this.nom, this.description, this.dossierAsset, this.fichierModele,
      {this.langueEspeak = 'fr', this.gain = 1.0});
}

const voixSiwis = Voix('siwis', 'Siwis', 'Voix de femme, claire', 'assets/voix/siwis', 'fr_FR-siwis-medium.onnx');
// Tom sort environ 3 fois moins fort que Siwis (mesuré : 0,026 contre 0,080).
const voixTom = Voix('tom', 'Tom', 'Voix d\'homme, posée', 'assets/voix/tom', 'fr_FR-tom-medium.onnx', gain: 3.0);
const toutesLesVoix = [voixSiwis, voixTom];
Voix voixParId(String id) => toutesLesVoix.firstWhere((v) => v.id == id, orElse: () => voixSiwis);

/// Résultat d'une phrase synthétisée.
class PhraseAudio {
  final String cheminWav;
  final double dureeAudio; // secondes
  final double dureeCalcul; // secondes
  PhraseAudio(this.cheminWav, this.dureeAudio, this.dureeCalcul);
}

class TtsEngine {
  final Voix voix;
  TtsEngine(this.voix);

  SendPort? _versWorker;
  Isolate? _isolate;
  int _prochainId = 0;
  final Map<int, Completer<PhraseAudio?>> _enAttente = {};
  late String _dossierTemp;
  static bool _tempNettoye = false;
  final int _lancement = DateTime.now().millisecondsSinceEpoch;
  bool _ferme = false;

  /// Prépare la voix (copie du modèle au premier lancement) et démarre
  /// l'isolate de calcul. [etape] reçoit des messages d'avancement.
  Future<void> init(void Function(String) etape) async {
    sherpa.initBindings();

    etape('Préparation de la phonétisation…');
    await piper.initBindingsAsync();
    final dataDir = await piper.extractEspeakNgData();
    if (piper.PiperPhonemize.initialize(dataDir) < 0) {
      throw Exception('Phonétisation impossible à initialiser');
    }

    etape('Installation de la voix ${voix.nom} (une seule fois)…');
    final support = (await getApplicationSupportDirectory()).path;
    final dossierVoix = p.join(support, 'voix', p.basename(voix.dossierAsset));
    final modele = await _copier(
        '${voix.dossierAsset}/${voix.fichierModele}', dossierVoix);
    final tokens = await _copier('${voix.dossierAsset}/tokens.txt', dossierVoix);

    _dossierTemp = (await getTemporaryDirectory()).path;
    if (!_tempNettoye) {
      // Une fois par lancement de l'appli : jeter les sons restés d'une
      // session précédente (appli tuée en pleine lecture).
      _tempNettoye = true;
      try {
        for (final f in Directory(_dossierTemp).listSync()) {
          final nom = p.basename(f.path);
          if (f is File && nom.startsWith('phrase_') && nom.endsWith('.wav')) {
            f.deleteSync();
          }
        }
      } catch (_) {}
    }

    etape('Chargement de la voix ${voix.nom}…');
    final recu = ReceivePort();
    _isolate = await Isolate.spawn(_worker, recu.sendPort);
    if (_ferme) {
      // Fermé pendant le chargement (autre voix choisie) : on n'ira pas plus loin.
      _isolate?.kill(priority: Isolate.immediate);
      _isolate = null;
      recu.close();
      throw StateError('voix abandonnée');
    }
    final pret = Completer<void>();
    recu.listen((msg) {
      if (msg is SendPort) {
        _versWorker = msg;
        msg.send({'model': modele, 'tokens': tokens, 'gain': voix.gain});
      } else if (msg is String && msg == 'pret') {
        pret.complete();
      } else if (msg is Map && msg['erreur'] != null && !pret.isCompleted) {
        pret.completeError(Exception(msg['erreur']));
      } else if (msg is Map && msg['id'] != null) {
        _recevoir(msg);
      }
    });
    await pret.future;
  }

  Future<String> _copier(String asset, String dossier) async {
    final cible = File(p.join(dossier, p.basename(asset)));
    // Déjà copié par cette version de l'appli : inutile de recharger le
    // modèle (≈ 60 Mo) en mémoire à chaque démarrage pour le comparer.
    final marque = File('${cible.path}.ok');
    const version = String.fromEnvironment('VERSION', defaultValue: 'test');
    try {
      if (await cible.exists() &&
          await marque.exists() &&
          await marque.readAsString() == '$version ${await cible.length()}') {
        return cible.path;
      }
    } catch (_) {}
    final data = await rootBundle.load(asset);
    if (!await cible.exists() || await cible.length() != data.lengthInBytes) {
      final tmp = File('${cible.path}.tmp');
      await tmp.create(recursive: true);
      await tmp.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true);
      await tmp.rename(cible.path);
    }
    await marque.writeAsString('$version ${data.lengthInBytes}', flush: true);
    return cible.path;
  }

  /// Synthétise une phrase. Renvoie null si la phrase ne contient rien à dire.
  /// [pauseApres] : silence ajouté après la phrase, en secondes.
  Future<PhraseAudio?> synthetiser(String phrase,
      {double vitesse = 1.0, double pauseApres = 0}) {
    final phonemes = piper.PiperPhonemize.phonemize(pourLaVoix(phrase), voice: voix.langueEspeak)
        .where((s) => s.isNotEmpty)
        .toList();
    if (phonemes.isEmpty) return Future.value(null);
    final id = _prochainId++;
    final c = Completer<PhraseAudio?>();
    _enAttente[id] = c;
    _versWorker!.send(
        {'id': id, 'phonemes': phonemes, 'vitesse': vitesse, 'pause': pauseApres});
    return c.future;
  }

  void _recevoir(Map msg) {
    final c = _enAttente.remove(msg['id']);
    if (c == null) return;
    if (msg['erreur'] != null) {
      c.completeError(Exception(msg['erreur']));
      return;
    }
    final samples =
        (msg['samples'] as TransferableTypedData).materialize().asFloat32List();
    final sampleRate = msg['sampleRate'] as int;
    final chemin = p.join(
        _dossierTemp, 'phrase_${_lancement}_${msg['id']}.wav');
    sherpa.writeWave(filename: chemin, samples: samples, sampleRate: sampleRate);
    c.complete(PhraseAudio(
        chemin, samples.length / sampleRate, (msg['ms'] as int) / 1000.0));
  }

  void fermer() {
    _ferme = true;
    // Libère d'abord la voix (≈ 100 Mo de mémoire native), puis l'isolate.
    _versWorker?.send({'fermer': true});
    _versWorker = null;
    final iso = _isolate;
    _isolate = null;
    Future.delayed(const Duration(seconds: 3), () => iso?.kill(priority: Isolate.immediate));
    for (final c in _enAttente.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _enAttente.clear();
  }

  // ── Isolate de calcul ────────────────────────────────────────────────
  static void _worker(SendPort versPrincipal) {
    final recu = ReceivePort();
    versPrincipal.send(recu.sendPort);
    sherpa.OfflineTts? tts;
    var gain = 1.0;

    recu.listen((msg) {
      if (msg is! Map) return;
      if (msg['fermer'] == true) {
        tts?.free();
        tts = null;
        recu.close();
        return;
      }
      if (msg['model'] != null) {
        try {
          sherpa.initBindings();
          gain = (msg['gain'] as num?)?.toDouble() ?? 1.0;
          tts = sherpa.OfflineTts(sherpa.OfflineTtsConfig(
            model: sherpa.OfflineTtsModelConfig(
              vits: sherpa.OfflineTtsVitsModelConfig(
                model: msg['model'] as String,
                tokens: msg['tokens'] as String,
              ),
              numThreads: 4,
              debug: false,
            ),
            maxNumSentences: 1,
          ));
          versPrincipal.send('pret');
        } catch (e) {
          versPrincipal.send({'erreur': '$e'});
        }
        return;
      }
      final id = msg['id'];
      try {
        final chrono = Stopwatch()..start();
        final audio = tts!.generateWithConfig(
          text: '',
          config: sherpa.OfflineTtsGenerationConfig(
            sid: 0,
            speed: (msg['vitesse'] as num).toDouble(),
            silenceScale: 0.2,
            phonemeCodepoints: (msg['phonemes'] as List)
                .map((s) => (s as List).cast<int>())
                .toList(),
          ),
        );
        chrono.stop();
        // Silence ajouté à la fin (titres, fins de paragraphe).
        final pause = ((msg['pause'] as num?)?.toDouble() ?? 0) * audio.sampleRate;
        final samples = Float32List(audio.samples.length + pause.round())
          ..setRange(0, audio.samples.length, audio.samples);
        if (gain != 1.0) {
          for (var k = 0; k < audio.samples.length; k++) {
            samples[k] = (samples[k] * gain).clamp(-1.0, 1.0);
          }
        }
        versPrincipal.send({
          'id': id,
          'samples': TransferableTypedData.fromList([samples]),
          'sampleRate': audio.sampleRate,
          'ms': chrono.elapsedMilliseconds,
        });
      } catch (e) {
        versPrincipal.send({'id': id, 'erreur': '$e'});
      }
    });
  }
}
