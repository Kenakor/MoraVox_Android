import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../donnees.dart';
import '../import_pdf.dart';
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

Future<void> lancerImport(BuildContext context, Donnees donnees) async {
  final fichiers = await FilePicker.pickFiles(
    type: FileType.custom,
    allowedExtensions: ['pdf'],
  );
  if (fichiers.isEmpty || fichiers.first.path == null || !context.mounted) return;
  final f = fichiers.first;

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
  String? erreur;
  Livre? livre;
  try {
    var scannees = 0;
    livre = await importerPdf(donnees, f.path!, f.name,
        scans: (n) => scannees = n,
        etape: (e) => avancement.value = e,
        progression: (pg, total) => avancement.value = scannees == 0
            ? 'Lecture du texte : page $pg sur $total'
            : 'Lecture du texte : page $pg sur $total\n'
                '($scannees pages scannées, lues image par image : environ 1 seconde par page)');
  } catch (e) {
    erreur = e is ErreurImport ? e.message : 'Import impossible : $e';
  } finally {
    // file_picker garde une copie de chaque PDF choisi : on la jette.
    FilePicker.clearTemporaryFiles().catchError((_) {});
  }
  if (!context.mounted) return;
  Navigator.of(context).pop();
  if (erreur != null) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ce livre ne peut pas être lu'),
        content: Text(erreur!),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('OK'))
        ],
      ),
    );
  } else if (livre != null) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
            '« ${livre.titre} » ajouté : ${livre.nbPages} pages, ${livre.nbPhrases} phrases.')));
  }
}

