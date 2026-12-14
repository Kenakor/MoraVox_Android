// MoraVox Android — étape 1 : test de la voix Siwis hors ligne.
//
// Lit un texte phrase par phrase, surligne la phrase en cours et prépare la
// suivante pendant la lecture. Affiche le temps de calcul pour vérifier que
// le téléphone suit le rythme.

import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

import 'phrases.dart';
import 'tts_engine.dart';

const violet = Color(0xFF8B5CF6);
const cyan = Color(0xFF22D3EE);
const fond = Color(0xFF0F0B1E);
const carte = Color(0xFF1C1633);

const texteExemple =
    "Bienvenue dans MoraVox pour Android. Cette voix fonctionne entièrement "
    "sur votre téléphone, sans connexion internet. Chaque phrase est préparée "
    "pendant que la précédente est lue, afin que la lecture reste fluide. "
    "Le chapitre premier commence ainsi : il était une fois, dans une petite "
    "ville au bord de la mer, une bibliothèque où les livres parlaient à voix "
    "haute. Les lecteurs y venaient le soir, fermaient les yeux, et se "
    "laissaient porter par les histoires. Fin du test.";

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MoraVoxApp());
}

class MoraVoxApp extends StatelessWidget {
  const MoraVoxApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MoraVox',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: fond,
        colorScheme: ColorScheme.fromSeed(
          seedColor: violet,
          brightness: Brightness.dark,
          primary: violet,
          secondary: cyan,
          surface: carte,
        ),
      ),
      home: const EcranTest(),
    );
  }
}

class EcranTest extends StatefulWidget {
  const EcranTest({super.key});

  @override
  State<EcranTest> createState() => _EcranTestState();
}

class _EcranTestState extends State<EcranTest> {
  final _moteur = TtsEngine(voixSiwis);
  final _lecteur = AudioPlayer();
  final _controleur = TextEditingController(text: texteExemple);
  final _defilement = ScrollController();

  String _etat = 'Démarrage…';
  bool _pret = false;
  bool _enLecture = false;
  double _vitesse = 1.0;
  List<String> _phrases = decouperPhrases(texteExemple);
  int _index = -1;
  final Map<int, Future<PhraseAudio?>> _cache = {};
  StreamSubscription<void>? _finLecture;

  // Mesures pour le diagnostic.
  double _totalAudio = 0, _totalCalcul = 0;
  int _attentes = 0;

  @override
  void initState() {
    super.initState();
    _demarrer();
  }

  Future<void> _demarrer() async {
    try {
      await _moteur.init((e) => setState(() => _etat = e));
      setState(() {
        _pret = true;
        _etat = 'Prêt. Appuie sur Lire.';
      });
    } catch (e) {
      setState(() => _etat = 'Erreur au chargement : $e');
    }
    _finLecture = _lecteur.onPlayerComplete.listen((_) => _suivante());
  }

  Future<PhraseAudio?> _preparer(int i) {
    return _cache.putIfAbsent(
        i, () => _moteur.synthetiser(_phrases[i], vitesse: _vitesse));
  }

  Future<void> _lire(int i) async {
    if (!_enLecture) return;
    if (i >= _phrases.length) {
      setState(() {
        _enLecture = false;
        _index = -1;
        _etat = _bilan('Lecture terminée.');
      });
      return;
    }
    setState(() => _index = i);
    final futur = _preparer(i);
    var attendu = false;
    // Si l'audio n'est pas prêt quand on en a besoin, c'est une « attente ».
    final audio = await futur.timeout(const Duration(milliseconds: 50),
        onTimeout: () async {
      attendu = true;
      return futur;
    });
    if (!_enLecture || _index != i) return;
    if (attendu && i > 0) _attentes++;
    // Préparer la phrase suivante pendant la lecture de celle-ci.
    if (i + 1 < _phrases.length) _preparer(i + 1);
    if (audio == null) {
      _suivante();
      return;
    }
    _totalAudio += audio.dureeAudio;
    _totalCalcul += audio.dureeCalcul;
    setState(() => _etat = _bilan('Lecture…'));
    await _lecteur.play(DeviceFileSource(audio.cheminWav));
  }

  void _suivante() {
    if (_enLecture) _lire(_index + 1);
  }

  String _bilan(String prefixe) {
    if (_totalAudio == 0) return prefixe;
    final ratio = _totalCalcul / _totalAudio;
    final verdict = ratio < 0.7
        ? 'ton téléphone suit sans problème'
        : ratio < 1.0
            ? 'ton téléphone suit, mais juste'
            : 'ton téléphone est trop lent pour cette voix';
    return '$prefixe\nCalcul : ${_totalCalcul.toStringAsFixed(1)} s pour '
        '${_totalAudio.toStringAsFixed(1)} s de voix '
        '(ratio ${ratio.toStringAsFixed(2)}, $verdict). '
        'Coupures : $_attentes.';
  }

  void _basculer() {
    if (_enLecture) {
      _lecteur.stop();
      setState(() {
        _enLecture = false;
        _etat = _bilan('En pause.');
      });
    } else {
      setState(() => _enLecture = true);
      _lire(_index < 0 ? 0 : _index);
    }
  }

  void _arreter() {
    _lecteur.stop();
    setState(() {
      _enLecture = false;
      _index = -1;
      _etat = _bilan('Arrêté.');
    });
  }

  void _modifierTexte() async {
    final nouveau = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Texte à lire'),
        content: TextField(
          controller: _controleur,
          maxLines: 10,
          decoration: const InputDecoration(
              hintText: 'Colle ici un passage de ton choix'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, _controleur.text),
              child: const Text('Valider')),
        ],
      ),
    );
    if (nouveau == null) return;
    _arreter();
    setState(() {
      _phrases = decouperPhrases(nouveau);
      _cache.clear();
      _totalAudio = _totalCalcul = 0;
      _attentes = 0;
      _etat = 'Prêt. Appuie sur Lire.';
    });
  }

  @override
  void dispose() {
    _finLecture?.cancel();
    _lecteur.dispose();
    _moteur.fermer();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: fond,
        title: const Text('MoraVox',
            style: TextStyle(fontWeight: FontWeight.bold, color: cyan)),
        actions: [
          IconButton(
            tooltip: 'Changer le texte',
            icon: const Icon(Icons.edit_note),
            onPressed: _pret ? _modifierTexte : null,
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: _defilement,
                padding: const EdgeInsets.all(16),
                itemCount: _phrases.length,
                itemBuilder: (ctx, i) {
                  final active = i == _index;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(vertical: 3),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: active
                          ? violet.withValues(alpha: 0.35)
                          : Colors.transparent,
                      border: Border(
                          left: BorderSide(
                              color: active ? cyan : Colors.transparent,
                              width: 3)),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(_phrases[i],
                        style: TextStyle(
                            fontSize: 18,
                            height: 1.4,
                            color: active ? Colors.white : Colors.white70)),
                  );
                },
              ),
            ),
            Container(
              color: carte,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_etat,
                      style: const TextStyle(fontSize: 13, color: Colors.white70)),
                  Row(
                    children: [
                      const Text('Vitesse'),
                      Expanded(
                        child: Slider(
                          value: _vitesse,
                          min: 0.6,
                          max: 1.8,
                          divisions: 12,
                          label: '×${_vitesse.toStringAsFixed(1)}',
                          onChanged: (v) => setState(() {
                            _vitesse = v;
                            _cache.removeWhere((k, _) => k > _index);
                          }),
                        ),
                      ),
                      Text('×${_vitesse.toStringAsFixed(1)}'),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filledTonal(
                        iconSize: 32,
                        onPressed: _pret ? _arreter : null,
                        icon: const Icon(Icons.stop),
                      ),
                      const SizedBox(width: 24),
                      IconButton.filled(
                        iconSize: 44,
                        onPressed: _pret ? _basculer : null,
                        icon: Icon(_enLecture ? Icons.pause : Icons.play_arrow),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
