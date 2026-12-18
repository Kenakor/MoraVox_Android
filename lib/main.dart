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
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  // Rouvrir le dernier livre lu, à la phrase près.
  final dernier = [...donnees.livres.where((l) => l.derniereLecture != null)]
    ..sort((a, b) => b.derniereLecture!.compareTo(a.derniereLecture!));
  if (dernier.isNotEmpty) {
    try {
      await lecteur.ouvrirLivre(dernier.first);
    } catch (_) {}
  }
  runApp(MoraVoxApp(donnees: donnees, lecteur: lecteur));
}

class MoraVoxApp extends StatelessWidget {
  final Donnees donnees;
  final Lecteur lecteur;
  const MoraVoxApp({super.key, required this.donnees, required this.lecteur});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MoraVox',
      debugShowCheckedModeBanner: false,
      theme: themeMoraVox(),
      home: Accueil(donnees: donnees, lecteur: lecteur),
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
  int _onglet = 0;

  void _aller(int i) => setState(() => _onglet = i);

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
        indicatorColor: violet.withValues(alpha: 0.4),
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
