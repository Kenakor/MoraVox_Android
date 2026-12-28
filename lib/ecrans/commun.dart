import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../donnees.dart';
import '../import_pdf.dart';
import '../lecteur.dart';
import '../theme.dart';

const orange = Color(0xFFFF8A3D);

/// Couverture d'un livre : la première page du PDF.
class Couverture extends StatelessWidget {
  final Livre livre;
  final double largeur;
  const Couverture({super.key, required this.livre, this.largeur = 72});

  @override
  Widget build(BuildContext context) {
    final h = largeur * 1.42;
    Widget secours() => Container(
          color: violet.withValues(alpha: 0.35),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(6),
          child: Text(livre.titre,
              textAlign: TextAlign.center,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: largeur / 7, fontWeight: FontWeight.bold)),
        );
    return Container(
      width: largeur,
      height: h,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        boxShadow: [BoxShadow(color: P.ombre, blurRadius: 8, offset: Offset(0, 3))],
      ),
      clipBehavior: Clip.antiAlias,
      child: PdfDocumentViewBuilder.file(
        livre.fichierPdf,
        builder: (ctx, doc) => doc == null
            ? secours()
            : Container(
                color: const Color(0xFFFFFFFF),
                child: PdfPageView(document: doc, pageNumber: 1, maximumDpi: 72),
              ),
        errorBuilder: (ctx, e, st) => secours(),
      ),
    );
  }
}

/// Carte arrondie avec en-tête (icône + titre + action facultative).
class Carte extends StatelessWidget {
  final IconData icone;
  final Color? couleur;
  final String titre;
  final Widget? action;
  final Widget child;
  const Carte({super.key, required this.icone, this.couleur, required this.titre, this.action, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: P.carte,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: P.t10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 4),
          child: Row(children: [
            CircleAvatar(radius: 16, backgroundColor: (couleur ?? P.cyan).withValues(alpha: 0.18), child: Icon(icone, size: 18, color: couleur ?? P.cyan)),
            const SizedBox(width: 10),
            Expanded(
                child: Text(titre.toUpperCase(),
                    style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.1, color: P.t70))),
            ?action,
          ]),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(14, 6, 14, 14), child: child),
      ]),
    );
  }
}

/// Ouvre un livre ; s'il est illisible, dit quoi faire au lieu de rester muet.
Future<bool> ouvrirOuExpliquer(BuildContext context, Lecteur lecteur, Livre l) async {
  try {
    await lecteur.ouvrirLivre(l);
    return true;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('« ${l.titre} » ne s\'ouvre pas : son fichier est abîmé. '
              'Supprime-le de la bibliothèque puis importe à nouveau le PDF.')));
    }
    return false;
  }
}

const nomsTris = {
  'lecture': 'Derniers lus',
  'ajout': 'Derniers ajoutés',
  'titre': 'Titre (A à Z)',
  'progression': 'Les plus avancés',
};

String sansAccents(String t) {
  const avec = 'àâäáãçéèêëíìîïñóòôöõúùûüÿ', sans = 'aaaaaceeeeiiiinooooouuuuy';
  final b = StringBuffer();
  for (final c in t.toLowerCase().replaceAll('œ', 'oe').replaceAll('æ', 'ae').split('')) {
    final i = avec.indexOf(c);
    b.write(i < 0 ? c : sans[i]);
  }
  return b.toString();
}

List<Livre> trierLivres(Iterable<Livre> livres, String tri) => livres.toList()
  ..sort((a, b) => switch (tri) {
        'ajout' => b.ajoute.compareTo(a.ajoute),
        'titre' => sansAccents(a.titre).compareTo(sansAccents(b.titre)),
        'progression' => b.progression.compareTo(a.progression),
        _ => (b.derniereLecture ?? b.ajoute).compareTo(a.derniereLecture ?? a.ajoute),
      });

Future<void> lancerImport(BuildContext context, Donnees donnees) async {
  final fichiers = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['pdf'],
  );
  final choisis = [for (final f in fichiers) if (f.path != null) f];
  if (choisis.isEmpty || !context.mounted) return;

  final avancement = ValueNotifier<String>('Ouverture du PDF…');
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false, // le bouton Retour ne doit pas fermer l'attente
      child: AlertDialog(
      title: const Text('Import en cours'),
      content: Row(children: [
        const CircularProgressIndicator(),
        const SizedBox(width: 20),
        Expanded(
          child: ValueListenableBuilder<String>(
              valueListenable: avancement, builder: (_, v, _) => Text(v)),
        ),
      ]),
    ),
    ),
  );
  // Tous les PDF choisis sont importés, l'un après l'autre.
  final ajoutes = <Livre>[];
  final erreurs = <String>[];
  for (final (k, f) in choisis.indexed) {
  final rang = choisis.length == 1 ? '' : 'Livre ${k + 1} sur ${choisis.length} : ${f.name}\n';
  try {
    var scannees = 0;
    ajoutes.add(await importerPdf(donnees, f.path!, f.name,
        scans: (n) => scannees = n,
        refuserDoublon: true,
        etape: (e) => avancement.value = '$rang$e',
        progression: (pg, total) => avancement.value = scannees == 0
            ? '${rang}Lecture du texte : page $pg sur $total'
            : '${rang}Lecture du texte : page $pg sur $total\n'
                '($scannees pages scannées, lues image par image : environ 1 seconde par page)'));
  } catch (e) {
    final m = e is ErreurImport ? e.message : 'Import impossible : $e';
    erreurs.add(choisis.length == 1 ? m : '${f.name} : $m');
  }
  }
  // file_picker garde une copie de chaque PDF choisi : on la jette.
  FilePicker.clearTemporaryFiles().catchError((_) {});
  if (!context.mounted) return;
  Navigator.of(context).pop();
  if (erreurs.isNotEmpty) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ajoutes.isEmpty ? 'Rien n\'a été ajouté' : '${ajoutes.length} livre(s) ajouté(s)'),
        content: SingleChildScrollView(child: Text(erreurs.join('\n\n'))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK'))
        ],
      ),
    );
  } else {
    final livre = ajoutes.first;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(ajoutes.length > 1
            ? '${ajoutes.length} livres ajoutés.'
            : '« ${livre.titre} » ajouté : ${livre.nbPages} pages, ${livre.nbPhrases} phrases.')));
  }
}

