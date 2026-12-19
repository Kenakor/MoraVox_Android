// MoraVox pour Android : lecteur vocal de PDF, entièrement hors ligne.

import 'package:just_audio_background/just_audio_background.dart';
import 'package:material_ui/material_ui.dart';

import 'donnees.dart';
import 'ecrans/accueil.dart';
import 'ecrans/bibliotheque.dart';
import 'ecrans/carnet.dart';
import 'ecrans/lecture.dart';
import 'ecrans/reglages.dart';
import 'lecteur.dart';
import 'mise_a_jour.dart';
import 'theme.dart';
import 'trophees.dart';
import 'verif/verif_publication.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final (donnees, lecteur) = await demarrer();
  runApp(MoraVoxApp(donnees: donnees, lecteur: lecteur));
  // Contrôle avant publication (seulement si l'émulateur le demande).
  final verif = await verificationDemandee();
  if (verif != null) verifierPublication(verif, donnees, lecteur);
}

/// Prépare les données et la voix (utilisé aussi par les tests sur téléphone).
Future<(Donnees, Lecteur)> demarrer() async {
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.moravox.pdf.lecture',
    androidNotificationChannelName: 'Lecture MoraVox',
    androidNotificationOngoing: true,
    androidNotificationIcon: 'mipmap/ic_launcher',
  );
  final donnees = Donnees();
  await donnees.charger();
  final lecteur = Lecteur(donnees);
  lecteur.init(); // la voix se charge en arrière-plan
  final maj = miseAJourLivres = MiseAJourLivres(donnees);
  lecteur.avantOuverture = maj.livre;
  // Rouvrir le dernier livre lu, à la phrase près.
  final dernier = [...donnees.livres.where((l) => l.derniereLecture != null)]
    ..sort((a, b) => b.derniereLecture!.compareTo(a.derniereLecture!));
  // Le dernier livre lu d'abord (réanalysé s'il le faut), puis les autres,
  // sans bloquer l'ouverture de l'appli.
  Future<void> suite() async {
    if (dernier.isNotEmpty) {
      try {
        await lecteur.ouvrirLivre(dernier.first);
      } catch (_) {}
    }
    await maj.tout();
  }

  suite();
  return (donnees, lecteur);
}

class MoraVoxApp extends StatefulWidget {
  final Donnees donnees;
  final Lecteur lecteur;
  const MoraVoxApp({super.key, required this.donnees, required this.lecteur});

  @override
  State<MoraVoxApp> createState() => _MoraVoxAppState();
}

class _MoraVoxAppState extends State<MoraVoxApp> with WidgetsBindingObserver {
  String _themeAffiche = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.donnees.addListener(_surDonnees);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.donnees.removeListener(_surDonnees);
    super.dispose();
  }

  // Thème « automatique » : suit le réglage clair/sombre du téléphone.
  @override
  void didChangePlatformBrightness() => setState(() {});

  void _surDonnees() {
    if (widget.donnees.reglages.theme != _themeAffiche) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.donnees.reglages.theme;
    _themeAffiche = r;
    final systemeClair =
        WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.light;
    final clair = r == 'clair' || (r == 'auto' && systemeClair);
    return MaterialApp(
      title: 'MoraVox',
      debugShowCheckedModeBanner: false,
      theme: themeMoraVox(clair),
      // Reconstruit tous les écrans avec la nouvelle palette.
      home: Accueil(key: ValueKey(clair), donnees: widget.donnees, lecteur: widget.lecteur),
    );
  }
}

class Accueil extends StatefulWidget {
  final Donnees donnees;
  final Lecteur lecteur;
  const Accueil({super.key, required this.donnees, required this.lecteur});

  @override
  State<Accueil> createState() => _AccueilState();
}

class _AccueilState extends State<Accueil> {
  static int _ongletMemorise = 0;
  int _onglet = _ongletMemorise;
  Set<String>? _connus;

  @override
  void initState() {
    super.initState();
    widget.donnees.addListener(_verifierTrophees);
    WidgetsBinding.instance.addPostFrameCallback((_) => _verifierTrophees());
  }

  @override
  void dispose() {
    widget.donnees.removeListener(_verifierTrophees);
    super.dispose();
  }

  bool _annonceOuverte = false;
  void _verifierTrophees() {
    final d = widget.donnees;
    final obtenus = trophesObtenus(d);
    if (_connus != null && obtenus.length == _connus!.length) return;
    _connus = obtenus;
    final nouveaux = obtenus.difference(d.trophesVus).toList();
    if (nouveaux.isEmpty || _annonceOuverte || !mounted) return;
    d.trophesVus.addAll(nouveaux);
    d.sauverStats();
    _annonceOuverte = true;
    final n = niveau(d);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.emoji_events, size: 48, color: Color(0xFFFFC83D)),
        title: Text(nouveaux.length == 1 ? 'Trophée débloqué !' : '${nouveaux.length} trophées débloqués !',
            textAlign: TextAlign.center),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final id in nouveaux.take(8))
              Builder(builder: (_) {
                final (nom, desc, ic, coul) = descriptionTrophee(id);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                      backgroundColor: coul.withValues(alpha: 0.2), child: Icon(ic, color: coul)),
                  title: Text(nom, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(desc),
                );
              }),
            if (nouveaux.length > 8) Text('… et ${nouveaux.length - 8} autres'),
            const SizedBox(height: 8),
            Text('Niveau ${n.niveau} · ${n.titre}', style: const TextStyle(fontWeight: FontWeight.w600)),
          ]),
        ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Super !')),
        ],
      ),
    ).then((_) => _annonceOuverte = false);
  }

  void _aller(int i) => setState(() => _onglet = _ongletMemorise = i);

  @override
  Widget build(BuildContext context) {
    final d = widget.donnees;
    final l = widget.lecteur;
    return Scaffold(
      body: IndexedStack(
        index: _onglet,
        children: [
          EcranAccueil(donnees: d, lecteur: l, aller: _aller),
          EcranBibliotheque(donnees: d, lecteur: l, allerALecture: () => _aller(2)),
          EcranLecture(donnees: d, lecteur: l, allerABibliotheque: () => _aller(1)),
          EcranCarnet(donnees: d, lecteur: l, allerALecture: () => _aller(2)),
          EcranReglages(donnees: d, lecteur: l),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _onglet,
        onDestinationSelected: _aller,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Accueil'),
          NavigationDestination(
              icon: Icon(Icons.library_books_outlined),
              selectedIcon: Icon(Icons.library_books),
              label: 'Bibliothèque'),
          NavigationDestination(
              icon: Icon(Icons.headphones_outlined),
              selectedIcon: Icon(Icons.headphones),
              label: 'Lecture'),
          NavigationDestination(
              icon: Icon(Icons.edit_note_outlined),
              selectedIcon: Icon(Icons.edit_note),
              label: 'Carnet'),
          NavigationDestination(
              icon: Icon(Icons.tune_outlined),
              selectedIcon: Icon(Icons.tune),
              label: 'Réglages'),
        ],
      ),
    );
  }
}
