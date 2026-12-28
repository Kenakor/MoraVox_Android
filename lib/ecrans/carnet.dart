import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../donnees.dart';
import '../lecteur.dart';
import '../sauvegarde.dart';
import '../theme.dart';
import 'commun.dart';

const _icones = {
  TypeNote.citation: Icons.format_quote,
  TypeNote.signet: Icons.bookmark,
  TypeNote.mot: Icons.spellcheck,
  TypeNote.note: Icons.sticky_note_2_outlined,
};

class EcranCarnet extends StatefulWidget {
  final Donnees donnees;
  final Lecteur lecteur;
  final VoidCallback allerALecture;
  const EcranCarnet(
      {super.key,
      required this.donnees,
      required this.lecteur,
      required this.allerALecture});

  @override
  State<EcranCarnet> createState() => _EcranCarnetState();
}

class _EcranCarnetState extends State<EcranCarnet> {
  TypeNote? _filtre;

  Future<void> _ouvrirPassage(Note n) async {
    final livre = widget.donnees.livreParId(n.livreId);
    if (livre == null || n.phrase == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("Le livre de cette note n'est plus dans la bibliothèque.")));
      return;
    }
    if (!await ouvrirOuExpliquer(context, widget.lecteur, livre)) return;
    if (widget.lecteur.enLecture) {
      widget.lecteur.lire(n.phrase!);
    } else {
      widget.lecteur.placer(n.phrase!);
    }
    widget.allerALecture();
  }

  Future<void> _editer({Note? note}) async {
    final ctrl = TextEditingController(text: note?.texte ?? '');
    final texte = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(note == null ? 'Nouvelle note' : 'Modifier'),
        content: TextField(
            controller: ctrl, autofocus: true, maxLines: 6, minLines: 2),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Enregistrer')),
        ],
      ),
    );
    if (texte == null || texte.isEmpty) return;
    if (note == null) {
      final l = widget.lecteur.livre;
      await widget.donnees.ajouterNote(Note(
        id: nouvelId(),
        type: TypeNote.note,
        texte: texte,
        livreId: l?.id,
        titreLivre: l?.titre,
        phrase: l == null ? null : widget.lecteur.index,
        page: l == null ? null : widget.lecteur.pageCourante,
        date: DateTime.now(),
      ));
    } else {
      note.texte = texte;
      await widget.donnees.sauverCarnet();
    }
  }

  Future<void> _menu(Note n) async {
    final choix = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (n.phrase != null)
            ListTile(
                leading: const Icon(Icons.menu_book),
                title: const Text('Aller au passage'),
                onTap: () => Navigator.pop(ctx, 'aller')),
          ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copier'),
              onTap: () => Navigator.pop(ctx, 'copier')),
          ListTile(
              leading: const Icon(Icons.edit),
              title: const Text('Modifier'),
              onTap: () => Navigator.pop(ctx, 'modifier')),
          ListTile(
              leading: const Icon(Icons.delete_outline, color: Colors.redAccent),
              title: const Text('Supprimer'),
              onTap: () => Navigator.pop(ctx, 'supprimer')),
        ]),
      ),
    );
    if (!mounted) return;
    switch (choix) {
      case 'aller':
        _ouvrirPassage(n);
      case 'copier':
        await Clipboard.setData(ClipboardData(
            text: n.contexte == null ? n.texte : '${n.texte} — ${n.contexte}'));
      case 'modifier':
        _editer(note: n);
      case 'supprimer':
        final place = widget.donnees.carnet.indexOf(n);
        await widget.donnees.supprimerNote(n);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: const Text('Note supprimée'),
          action: SnackBarAction(
              label: 'Annuler', onPressed: () => widget.donnees.ajouterNote(n, place: place)),
        ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.donnees,
      builder: (context, _) {
        final notes = widget.donnees.carnet
            .where((n) => _filtre == null || n.type == _filtre)
            .toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Carnet'),
            actions: [
              if (notes.isNotEmpty)
                IconButton(
                  key: const Key('exporter-carnet'),
                  tooltip: 'Exporter ces notes',
                  icon: const Icon(Icons.ios_share),
                  onPressed: () => partagerCarnet(notes),
                ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(48),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(children: [
                  ChoiceChip(
                      label: const Text('Tout'),
                      selected: _filtre == null,
                      onSelected: (_) => setState(() => _filtre = null)),
                  for (final t in TypeNote.values)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: ChoiceChip(
                          label: Text('${nomsTypes[t]}s'),
                          selected: _filtre == t,
                          onSelected: (_) => setState(() => _filtre = t)),
                    ),
                ]),
              ),
            ),
          ),
          floatingActionButton: FloatingActionButton(
            tooltip: 'Nouvelle note',
            onPressed: () => _editer(),
            child: const Icon(Icons.add),
          ),
          body: notes.isEmpty
              ? Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Ton carnet est vide.\n\nPendant la lecture, appuie longuement sur une phrase pour '
                      'la garder comme citation, poser un signet ou noter un mot.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: P.t70),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                  itemCount: notes.length,
                  itemBuilder: (ctx, i) {
                    final n = notes[i];
                    final source = [
                      if (n.titreLivre != null) n.titreLivre!,
                      if (n.page != null) 'p. ${n.page}',
                    ].join(' · ');
                    return Card(
                      color: P.carte,
                      child: ListTile(
                        leading: Icon(_icones[n.type], color: P.cyan),
                        title: Text(n.texte,
                            maxLines: n.type == TypeNote.citation ? 6 : 3,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontWeight: n.type == TypeNote.mot
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                fontStyle: n.type == TypeNote.citation
                                    ? FontStyle.italic
                                    : FontStyle.normal)),
                        subtitle: Text([
                          if (n.contexte != null) '« ${n.contexte} »',
                          if (source.isNotEmpty) source,
                        ].join('\n'),
                            maxLines: 4, overflow: TextOverflow.ellipsis),
                        onTap: () => n.phrase != null ? _ouvrirPassage(n) : _menu(n),
                        onLongPress: () => _menu(n),
                        trailing: IconButton(
                            icon: const Icon(Icons.more_vert),
                            onPressed: () => _menu(n)),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
