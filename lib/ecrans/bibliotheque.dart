import 'package:material_ui/material_ui.dart';

import '../donnees.dart';
import '../import_pdf.dart';
import '../lecteur.dart';
import '../mise_a_jour.dart';
import '../theme.dart';
import 'commun.dart';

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

  Future<void> _importer() => lancerImport(context, widget.donnees);

  Future<void> _reimporter(Livre l) async {
    final avancement = ValueNotifier<String>('Ouverture du PDF…');
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false, // le bouton Retour ne doit pas fermer l'attente
        child: AlertDialog(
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
      ),
    );
    String? erreur;
    final ouvert = widget.lecteur.livre?.id == l.id;
    final maj = miseAJourLivres;
    void suivre() {
      if (maj != null && maj.titreEnCours == l.titre) {
        avancement.value = 'Analyse de la mise en page : page ${maj.page} sur ${maj.pages}';
      }
    }
    maj?.addListener(suivre);
    Future<void> travail() async {
      if (maj != null) {
        // Passe par la file des réanalyses : jamais deux fois le même livre en même temps.
        await maj.forcer(l);
        if (l.formatImport < versionAnalyse) throw ErreurImport('le PDF n\'a pas pu être relu');
      } else {
        await reimporterPdf(widget.donnees, l,
            progression: (pg, total) => avancement.value = 'Analyse de la mise en page : page $pg sur $total');
      }
    }
    try {
      if (ouvert) {
        await widget.lecteur.pendantReanalyse(travail);
      } else {
        await travail();
      }
    } catch (e) {
      erreur = '$e';
    } finally {
      maj?.removeListener(suivre);
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(erreur == null
            ? '« ${l.titre} » réimporté : titres et paragraphes reconnus.'
            : 'Réimport impossible : $erreur')));
  }

  Future<void> _ouvrir(Livre l) async {
    if (!await ouvrirOuExpliquer(context, widget.lecteur, l)) return;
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
          l.titreChoisi = true;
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
        final livres = trierLivres(
            widget.donnees.livres
                .where((l) => sansAccents(l.titre).contains(sansAccents(_recherche.trim()))),
            widget.donnees.reglages.tri);
        return Scaffold(
          appBar: AppBar(
            title: const Text('Bibliothèque'),
            actions: [
              if (widget.donnees.livres.length > 1)
                PopupMenuButton<String>(
                  key: const Key('tri'),
                  tooltip: 'Trier les livres',
                  icon: const Icon(Icons.sort),
                  initialValue: widget.donnees.reglages.tri,
                  onSelected: (v) {
                    widget.donnees.reglages.tri = v;
                    widget.donnees.sauverReglages();
                  },
                  itemBuilder: (_) => [
                    for (final e in nomsTris.entries) PopupMenuItem(value: e.key, child: Text(e.value)),
                  ],
                ),
            ],
            bottom: widget.donnees.livres.length < 4 && _recherche.isEmpty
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
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Ta bibliothèque est vide.\n\nAppuie sur « Importer un PDF » et choisis un livre '
                      'dans ton téléphone (Téléchargements, Drive…).',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: P.t70),
                    ),
                  ),
                )
              : livres.isEmpty
              ? Center(child: Text('Aucun livre ne correspond à « ${_recherche.trim()} ».', style: TextStyle(color: P.t70)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                  itemCount: livres.length,
                  itemBuilder: (ctx, i) {
                    final l = livres[i];
                    final enCours = widget.lecteur.livre?.id == l.id;
                    return Card(
                      color: P.carte,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                            color: enCours ? P.cyan : Colors.transparent),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 6),
                        leading: Couverture(livre: l, largeur: 44),
                        title: Text(l.titre,
                            maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 6),
                            LinearProgressIndicator(
                                value: l.progression,
                                color: P.cyan,
                                backgroundColor: P.t12),
                            const SizedBox(height: 4),
                            Text(
                                '${(l.progression * 100).round()} % · ${l.nbPages} pages'),
                            if (l.formatImport < 2)
                              Text('Ancien import : ⋮ puis « Réimporter »',
                                  style: TextStyle(color: P.cyan, fontSize: 12)),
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
