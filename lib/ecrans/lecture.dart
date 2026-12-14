import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../donnees.dart';
import '../lecteur.dart';
import '../theme.dart';

class EcranLecture extends StatefulWidget {
  final Donnees donnees;
  final Lecteur lecteur;
  final VoidCallback allerABibliotheque;
  const EcranLecture(
      {super.key,
      required this.donnees,
      required this.lecteur,
      required this.allerABibliotheque});

  @override
  State<EcranLecture> createState() => _EcranLectureState();
}

class _EcranLectureState extends State<EcranLecture> {
  final _scroll = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  int _dernierIndexSuivi = -1;
  String? _livreAffiche;
  bool _suivre = true;

  Lecteur get lecteur => widget.lecteur;

  @override
  void initState() {
    super.initState();
    lecteur.addListener(_suivreLecture);
  }

  @override
  void dispose() {
    lecteur.removeListener(_suivreLecture);
    super.dispose();
  }

  void _suivreLecture() {
    if (lecteur.livre?.id != _livreAffiche) {
      _livreAffiche = lecteur.livre?.id;
      _dernierIndexSuivi = -1;
      _suivre = true;
    }
    if (lecteur.index != _dernierIndexSuivi && _suivre) {
      _dernierIndexSuivi = lecteur.index;
      WidgetsBinding.instance.addPostFrameCallback((_) => _centrer());
    }
  }

  void _centrer({bool force = false}) {
    if (!_scroll.isAttached || lecteur.nbPhrases == 0) return;
    if (force) setState(() => _suivre = true);
    _scroll.scrollTo(
      index: lecteur.index,
      alignment: 0.3,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  Future<void> _actionsPhrase(int i) async {
    final c = lecteur.contenu!;
    final l = lecteur.livre!;
    final phrase = c.phrases[i];
    final choix = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(phrase,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontStyle: FontStyle.italic)),
          ),
          ListTile(
              leading: const Icon(Icons.play_arrow),
              title: const Text('Lire à partir d\'ici'),
              onTap: () => Navigator.pop(ctx, 'lire')),
          ListTile(
              leading: const Icon(Icons.bookmark_add_outlined),
              title: const Text('Ajouter un signet'),
              onTap: () => Navigator.pop(ctx, 'signet')),
          ListTile(
              leading: const Icon(Icons.format_quote),
              title: const Text('Garder comme citation'),
              onTap: () => Navigator.pop(ctx, 'citation')),
          ListTile(
              leading: const Icon(Icons.spellcheck),
              title: const Text('Noter un mot de cette phrase'),
              onTap: () => Navigator.pop(ctx, 'mot')),
          ListTile(
              leading: const Icon(Icons.copy),
              title: const Text('Copier la phrase'),
              onTap: () => Navigator.pop(ctx, 'copier')),
        ]),
      ),
    );
    if (!mounted || choix == null) return;
    Note nouvelle(TypeNote t, String texte, [String? contexte]) => Note(
          id: nouvelId(),
          type: t,
          texte: texte,
          contexte: contexte,
          livreId: l.id,
          titreLivre: l.titre,
          phrase: i,
          page: c.pages[i],
          date: DateTime.now(),
        );
    switch (choix) {
      case 'lire':
        setState(() => _suivre = true);
        lecteur.lire(i);
      case 'signet':
        await widget.donnees.ajouterNote(nouvelle(TypeNote.signet,
            phrase.length > 140 ? '${phrase.substring(0, 140)}…' : phrase));
        _confirmer('Signet ajouté au carnet (page ${c.pages[i]}).');
      case 'citation':
        await widget.donnees.ajouterNote(nouvelle(TypeNote.citation, phrase));
        _confirmer('Citation ajoutée au carnet.');
      case 'mot':
        final mot = await _choisirMot(phrase);
        if (mot != null) {
          await widget.donnees.ajouterNote(nouvelle(TypeNote.mot, mot, phrase));
          _confirmer('« $mot » ajouté au carnet.');
        }
      case 'copier':
        await Clipboard.setData(ClipboardData(text: phrase));
        _confirmer('Phrase copiée.');
    }
  }

  Future<String?> _choisirMot(String phrase) {
    final mots = RegExp(r"[A-Za-zÀ-ÖØ-öø-ÿœŒæÆ'’\-]{3,}")
        .allMatches(phrase)
        .map((m) => m.group(0)!.replaceAll(RegExp(r"^[\-'’]+|[\-'’]+$"), ''))
        .where((m) => m.length >= 3)
        .toSet()
        .toList();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quel mot ?'),
        content: SingleChildScrollView(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in mots)
                ActionChip(label: Text(m), onPressed: () => Navigator.pop(ctx, m)),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Annuler'))
        ],
      ),
    );
  }

  void _confirmer(String texte) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(texte), duration: const Duration(seconds: 2)));
  }

  Future<void> _allerAPage() async {
    final c = lecteur.contenu!;
    final ctrl = TextEditingController();
    final page = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Aller à la page (1 à ${lecteur.livre!.nbPages})'),
        content: TextField(
            controller: ctrl,
            autofocus: true,
            keyboardType: TextInputType.number),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text)),
              child: const Text('Aller')),
        ],
      ),
    );
    if (page == null) return;
    var i = c.pages.indexWhere((p) => p >= page);
    if (i < 0) i = c.phrases.length - 1;
    setState(() => _suivre = true);
    if (lecteur.enLecture) {
      lecteur.lire(i);
    } else {
      lecteur.placer(i);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([lecteur, widget.donnees]),
      builder: (context, _) {
        final l = lecteur.livre;
        final c = lecteur.contenu;
        if (l == null || c == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Lecture')),
            body: Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.headphones, size: 64, color: violet),
                const SizedBox(height: 16),
                const Text('Aucun livre ouvert.',
                    style: TextStyle(fontSize: 16)),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: widget.allerABibliotheque,
                  icon: const Icon(Icons.library_books),
                  label: const Text('Choisir un livre'),
                ),
                const SizedBox(height: 24),
                Text(lecteur.etatMoteur,
                    style: const TextStyle(color: Colors.white54)),
              ]),
            ),
          );
        }
        final taille = widget.donnees.reglages.taillePolice;
        final vitesse = widget.donnees.reglages.vitesse;
        return Scaffold(
          appBar: AppBar(
            title: Text(l.titre, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              TextButton(
                onPressed: _allerAPage,
                child: Text('p. ${lecteur.pageCourante}/${l.nbPages}',
                    style: const TextStyle(color: cyan)),
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(3),
              child: LinearProgressIndicator(
                value: c.phrases.isEmpty ? 0 : (lecteur.index + 1) / c.phrases.length,
                minHeight: 3,
                color: cyan,
                backgroundColor: Colors.white10,
              ),
            ),
          ),
          body: Column(children: [
            Expanded(
              child: Stack(children: [
                NotificationListener<ScrollNotification>(
                  onNotification: (n) {
                    if (n is UserScrollNotification && _suivre) {
                      setState(() => _suivre = false);
                    }
                    return false;
                  },
                  child: ScrollablePositionedList.builder(
                    key: ValueKey(l.id),
                    itemScrollController: _scroll,
                    itemPositionsListener: _positions,
                    initialScrollIndex: lecteur.index,
                    initialAlignment: 0.3,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
                    itemCount: c.phrases.length,
                    itemBuilder: (ctx, i) {
                      final active = i == lecteur.index;
                      final nouvellePage = i == 0 || c.pages[i] != c.pages[i - 1];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (nouvellePage)
                            Padding(
                              padding: const EdgeInsets.only(top: 12, bottom: 4, left: 8),
                              child: Text('— page ${c.pages[i]} —',
                                  style: const TextStyle(
                                      color: Colors.white38, fontSize: 12)),
                            ),
                          InkWell(
                            borderRadius: BorderRadius.circular(6),
                            onTap: () {
                              setState(() => _suivre = true);
                              lecteur.lire(i);
                            },
                            onLongPress: () => _actionsPhrase(i),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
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
                              child: Text(c.phrases[i],
                                  style: TextStyle(
                                      fontSize: taille,
                                      height: 1.45,
                                      color: active ? Colors.white : Colors.white70)),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (!_suivre)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FloatingActionButton.small(
                      tooltip: 'Revenir à la phrase lue',
                      onPressed: () => _centrer(force: true),
                      child: const Icon(Icons.my_location),
                    ),
                  ),
              ]),
            ),
            Container(
              color: carte,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (!lecteur.moteurPret || lecteur.enPreparation)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                        lecteur.moteurPret ? 'Préparation de la voix…' : lecteur.etatMoteur,
                        style: const TextStyle(fontSize: 12, color: Colors.white54)),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: 'Phrase précédente',
                      iconSize: 30,
                      onPressed: lecteur.precedente,
                      icon: const Icon(Icons.skip_previous),
                    ),
                    IconButton.filled(
                      iconSize: 40,
                      onPressed: lecteur.moteurPret ? lecteur.basculer : null,
                      icon: Icon(lecteur.enLecture ? Icons.pause : Icons.play_arrow),
                    ),
                    IconButton(
                      tooltip: 'Phrase suivante',
                      iconSize: 30,
                      onPressed: lecteur.suivante,
                      icon: const Icon(Icons.skip_next),
                    ),
                    ActionChip(
                      label: Text('×${vitesse.toStringAsFixed(1)}'),
                      onPressed: () {
                        const choix = [0.8, 1.0, 1.2, 1.4, 1.6, 1.8];
                        final i = choix.indexWhere((v) => v > vitesse + 0.01);
                        lecteur.changerVitesse(i < 0 ? choix.first : choix[i]);
                      },
                    ),
                  ],
                ),
              ]),
            ),
          ]),
        );
      },
    );
  }
}
