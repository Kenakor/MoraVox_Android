import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../donnees.dart';
import '../import_pdf.dart';
import '../lecteur.dart';
import '../theme.dart';

class EcranBibliotheque extends StatefulWidget {
  final Donnees donnees;
  final Lecteur lecteur;
  final VoidCallback allerALecture;
  const EcranBibliotheque(
      {super.key,
      required this.donnees,
      required this.lecteur,
      required this.allerALecture});

  @override
  State<EcranBibliotheque> createState() => _EcranBibliothequeState();
}

class _EcranBibliothequeState extends State<EcranBibliotheque> {
  String _recherche = '';

  Future<void> _importer() async {
    final fichiers = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (fichiers.isEmpty || fichiers.first.path == null || !mounted) return;
    final f = fichiers.first;

    final avancement = ValueNotifier<String>('Ouverture du PDF…');
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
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
    );
    String? erreur;
    Livre? livre;
    try {
      livre = await importerPdf(widget.donnees, f.path!, f.name,
          progression: (pg, total) =>
              avancement.value = 'Lecture du texte : page $pg sur $total');
    } catch (e) {
      erreur = e is ErreurImport ? e.message : 'Import impossible : $e';
    }
    if (!mounted) return;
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

  Future<void> _reimporter(Livre l) async {
    final avancement = ValueNotifier<String>('Ouverture du PDF…');
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Réimport en cours'),
        content: Row(children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 20),
          Expanded(
            child: ValueListenableBuilder<String>(
                valueListenable: avancement, builder: (_, v, _) => Text(v)),
          ),
        ]),
      ),
    );
    String? erreur;
    final ouvert = widget.lecteur.livre?.id == l.id;
    if (ouvert) await widget.lecteur.arreter();
    try {
      await reimporterPdf(widget.donnees, l,
          progression: (pg, total) =>
              avancement.value = 'Analyse de la mise en page : page $pg sur $total');
      if (ouvert) await widget.lecteur.recharger();
    } catch (e) {
      erreur = '$e';
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(erreur == null
            ? '« ${l.titre} » réimporté : titres et paragraphes reconnus.'
            : 'Réimport impossible : $erreur')));
  }

  Future<void> _ouvrir(Livre l) async {
    await widget.lecteur.ouvrirLivre(l);
    widget.allerALecture();
  }

  Future<void> _menu(Livre l) async {
    final choix = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
              title: Text(l.titre,
                  style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(
              leading: const Icon(Icons.play_arrow),
              title: const Text('Lire'),
              onTap: () => Navigator.pop(ctx, 'lire')),
          ListTile(
              leading: const Icon(Icons.replay),
              title: const Text('Reprendre au début'),
              onTap: () => Navigator.pop(ctx, 'debut')),
          ListTile(
              leading: const Icon(Icons.auto_fix_high),
              title: const Text('Réimporter (titres et paragraphes)'),
              subtitle: l.formatImport < 2
                  ? const Text('Conseillé : ce livre a été importé avec l\'ancienne version')
                  : null,
              onTap: () => Navigator.pop(ctx, 'reimporter')),
          ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Renommer'),
              onTap: () => Navigator.pop(ctx, 'renommer')),
          ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Supprimer de la bibliothèque'),
              onTap: () => Navigator.pop(ctx, 'supprimer')),
        ]),
      ),
    );
    if (!mounted) return;
    switch (choix) {
      case 'lire':
        _ouvrir(l);
      case 'debut':
        if (widget.lecteur.livre?.id == l.id) {
          await widget.lecteur.arreter();
          widget.lecteur.placer(0);
        } else {
          widget.donnees.memoriserPosition(l, 0, forcer: true);
        }
        _ouvrir(l);
      case 'reimporter':
        await _reimporter(l);
      case 'renommer':
        final ctrl = TextEditingController(text: l.titre);
        final titre = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Renommer'),
            content: TextField(controller: ctrl, autofocus: true),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Annuler')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                  child: const Text('Valider')),
            ],
          ),
        );
        if (titre != null && titre.isNotEmpty) {
          l.titre = titre;
          await widget.donnees.sauverLivres();
        }
      case 'supprimer':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Supprimer ce livre ?'),
            content: Text(
                '« ${l.titre} » sera retiré du téléphone. Les notes de ton carnet sont conservées.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Annuler')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('Supprimer')),
            ],
          ),
        );
        if (ok == true) {
          await widget.donnees.supprimerLivre(l);
          widget.lecteur.fermerLivreSiSupprime();
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.donnees,
      builder: (context, _) {
        final livres = widget.donnees.livres
            .where((l) =>
                _recherche.isEmpty ||
                l.titre.toLowerCase().contains(_recherche.toLowerCase()))
            .toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Bibliothèque'),
            bottom: widget.donnees.livres.length < 4
                ? null
                : PreferredSize(
                    preferredSize: const Size.fromHeight(56),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Chercher un livre',
                            isDense: true,
                            border: OutlineInputBorder()),
                        onChanged: (v) => setState(() => _recherche = v),
                      ),
                    ),
                  ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: _importer,
            icon: const Icon(Icons.add),
            label: const Text('Importer un PDF'),
          ),
          body: widget.donnees.livres.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Ta bibliothèque est vide.\n\nAppuie sur « Importer un PDF » et choisis un livre '
                      'dans ton téléphone (Téléchargements, Drive…).',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: Colors.white70),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                  itemCount: livres.length,
                  itemBuilder: (ctx, i) {
                    final l = livres[i];
                    final enCours = widget.lecteur.livre?.id == l.id;
                    return Card(
                      color: carte,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                            color: enCours ? cyan : Colors.transparent),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        leading: const Icon(Icons.menu_book, color: violet, size: 32),
                        title: Text(l.titre,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 6),
                            LinearProgressIndicator(
                                value: l.progression,
                                color: cyan,
                                backgroundColor: Colors.white12),
                            const SizedBox(height: 4),
                            Text(
                                '${(l.progression * 100).round()} % · ${l.nbPages} pages'),
                            if (l.formatImport < 2)
                              const Text('Ancien import : ⋮ puis « Réimporter »',
                                  style: TextStyle(color: cyan, fontSize: 12)),
                          ],
                        ),
                        trailing: IconButton(
                            icon: const Icon(Icons.more_vert),
                            onPressed: () => _menu(l)),
                        onTap: () => _ouvrir(l),
                        onLongPress: () => _menu(l),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
