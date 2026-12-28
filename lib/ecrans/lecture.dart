import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../donnees.dart';
import '../lecteur.dart';
import '../mise_a_jour.dart';
import '../signalement.dart';
import '../theme.dart';

/// Petite ligne d'état au-dessus des boutons de lecture.
String texteEtat(Lecteur l) {
  if (!l.moteurPret) {
    return l.attendVoix ? '${l.etatMoteur} La lecture partira toute seule.' : l.etatMoteur;
  }
  if (l.enPreparation) return 'Préparation de la voix…';
  if (l.arretFinChapitre) return 'Arrêt au prochain titre';
  final f = l.finMinuterie;
  return f == null ? '' : 'Arrêt à ${f.hour} h ${f.minute.toString().padLeft(2, '0')}';
}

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
  /// Phrase choisie d'un toucher : la lecture partira d'ici.
  int? _selection;

  // Blocs affichés : un titre ou un paragraphe (plage de phrases).
  List<(int, int, bool)> _blocs = [];
  List<int> _blocDePhrase = [];
  ContenuLivre? _contenuDesBlocs;

  void _calculerBlocs(ContenuLivre c) {
    if (identical(c, _contenuDesBlocs)) return;
    _contenuDesBlocs = c;
    final blocs = <(int, int, bool)>[];
    final blocDe = List<int>.filled(c.phrases.length, 0);
    var debut = 0;
    final sansRoles = c.roles.every((r) => r == 0);
    for (var i = 0; i < c.phrases.length; i++) {
      final role = i < c.roles.length ? c.roles[i] : 1;
      final suivantTitre = i + 1 < c.roles.length && c.roles[i + 1] == 2;
      // Livres importés avant la v5 (sans rôles) : une phrase par bloc.
      final fin = role != 0 || suivantTitre || sansRoles;
      blocDe[i] = blocs.length;
      if (fin || i == c.phrases.length - 1) {
        blocs.add((debut, i, role == 2));
        debut = i + 1;
      }
    }
    _blocs = blocs;
    _blocDePhrase = blocDe;
  }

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
      _selection = null; // une phrase choisie dans un autre livre ne vaut plus
    }
    final c = lecteur.contenu;
    if (c != null) _calculerBlocs(c);
    if (lecteur.index != _dernierIndexSuivi && _suivre) {
      final changeDeBloc = _dernierIndexSuivi < 0 ||
          _dernierIndexSuivi >= _blocDePhrase.length ||
          lecteur.index >= _blocDePhrase.length ||
          _blocDePhrase[_dernierIndexSuivi] != _blocDePhrase[lecteur.index];
      _dernierIndexSuivi = lecteur.index;
      if (changeDeBloc) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _centrer());
      }
    }
  }

  void _centrer({bool force = false}) {
    if (!_scroll.isAttached || lecteur.nbPhrases == 0) return;
    if (force) setState(() => _suivre = true);
    if (lecteur.index >= _blocDePhrase.length) return;
    _scroll.scrollTo(
      index: _blocDePhrase[lecteur.index],
      alignment: 0.15,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  /// Toucher une entrée de la table des matières mène au chapitre.
  int _cibleDuSommaire(ContenuLivre c, int i) {
    // Résumé d'une entrée : on vise l'entrée qui le précède.
    while (i > 0 && i < c.roles.length && c.roles[i] == 4) {
      i--;
    }
    if (i >= c.roles.length || c.roles[i] != 3) return i;
    String norm(String t) => t
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-zà-ÿ0-9]+'), ' ')
        .trim();
    final entree = norm(c.phrases[i]);
    if (entree.isEmpty) return i;
    final debut = entree.length > 24 ? entree.substring(0, 24) : entree;
    // Le titre peut être coupé en deux (« CHAPITRE I » puis son intitulé) :
    // on compare avec chaque titre et avec le titre suivant collé.
    for (var k = i + 1; k < c.phrases.length; k++) {
      if (c.roles[k] != 2) continue;
      var t = norm(c.phrases[k]);
      if (k + 1 < c.phrases.length && c.roles[k + 1] == 2) {
        t = '$t ${norm(c.phrases[k + 1])}';
      }
      if (t.startsWith(debut) || entree.startsWith(t)) return k;
    }
    return i;
  }

  /// Toucher une phrase la choisit (surlignée en cyan) sans couper la
  /// lecture en cours ; « Lire d'ici » ou ▶ lance la voix depuis elle.
  void _choisir(int i, {bool defiler = false}) {
    HapticFeedback.selectionClick();
    // La vue ne suit plus la voix, pour ne pas emporter le passage choisi.
    setState(() {
      _selection = i;
      _suivre = false;
    });
    if (defiler && i < _blocDePhrase.length && _scroll.isAttached) {
      _scroll.scrollTo(
          index: _blocDePhrase[i], alignment: 0.15, duration: const Duration(milliseconds: 350));
    }
  }

  void _lireSelection() {
    final i = _selection;
    if (i == null) return;
    setState(() {
      _selection = null;
      _suivre = true;
      _dernierIndexSuivi = -1;
    });
    lecteur.lire(i);
  }

  void _boutonLecture() {
    if (_selection != null) {
      _lireSelection();
    } else {
      lecteur.basculer();
    }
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
          ListTile(
              key: const Key('signaler'),
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Signaler un problème de lecture'),
              subtitle: const Text('Mal coupé, mal prononcé, lu à tort…'),
              onTap: () => Navigator.pop(ctx, 'signaler')),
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
        setState(() => _selection = i);
        _lireSelection();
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
      case 'signaler':
        await _signaler(i);
    }
  }

  /// Demande ce qui ne va pas, puis enregistre le passage (avec la page
  /// brute) pour qu'il puisse être corrigé.
  Future<void> _signaler(int i) async {
    var type = 'coupe';
    final commentaire = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Qu\'est-ce qui ne va pas ?'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final e in typesSignalement.entries)
                ListTile(
                  key: Key('type-${e.key}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(type == e.key ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      color: type == e.key ? P.cyan : null),
                  title: Text(e.value),
                  onTap: () => setD(() => type = e.key),
                ),
              TextField(
                controller: commentaire,
                decoration: const InputDecoration(
                    hintText: 'Précision (facultatif) : ex. « devrait dire Louis quatorze »'),
                maxLines: 2,
              ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(
                key: const Key('signaler-ok'),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Enregistrer')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final n = await signaler(widget.donnees, lecteur.livre!, lecteur.contenu!, i,
        type: type, commentaire: commentaire.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Passage signalé ($n en tout). Envoie-les depuis Réglages, ou maintenant.'),
      action: SnackBarAction(label: 'Envoyer', onPressed: () => envoyerSignalements(widget.donnees)),
    ));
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
    _choisir(i, defiler: true);
  }

  /// Reste-t-il un titre plus loin dans le livre ?
  bool _titreApres() {
    final c = lecteur.contenu;
    return c != null && c.roles.indexOf(2, lecteur.index + 1) >= 0;
  }

  Future<void> _minuterie() async {
    final choix = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ListTile(
                title: Text('Arrêter la lecture', style: TextStyle(fontWeight: FontWeight.bold))),
            for (final m in const [10, 15, 30, 45, 60])
              ListTile(
                  key: Key('minuterie-$m'),
                  leading: const Icon(Icons.timer_outlined),
                  title: Text('Dans $m minutes'),
                  onTap: () => Navigator.pop(ctx, m)),
            if (_titreApres())
              ListTile(
                key: const Key('minuterie-chapitre'),
                leading: const Icon(Icons.menu_book),
                title: const Text('Au prochain titre'),
                onTap: () => Navigator.pop(ctx, 0)),
            if (lecteur.minuterieActive)
              ListTile(
                  key: const Key('minuterie-annuler'),
                  leading: const Icon(Icons.close),
                  title: const Text('Annuler la minuterie'),
                  onTap: () => Navigator.pop(ctx, -1)),
          ]),
        ),
      ),
    );
    if (choix == null) return;
    if (choix > 0) {
      lecteur.programmerArret(Duration(minutes: choix));
    } else if (choix == 0) {
      lecteur.programmerFinChapitre();
    } else {
      lecteur.annulerMinuterie();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([lecteur, widget.donnees]),
      builder: (context, _) {
        final l = lecteur.livre;
        final c = lecteur.contenu;
        if (l != null && c == null && lecteur.enMiseAJour) {
          final maj = miseAJourLivres;
          return Scaffold(
            appBar: AppBar(title: Text(l.titre, maxLines: 1, overflow: TextOverflow.ellipsis)),
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: ListenableBuilder(
                  listenable: maj ?? lecteur,
                  builder: (context, _) => Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.auto_fix_high, size: 56, color: violet),
                    const SizedBox(height: 16),
                    const Text('Amélioration de la mise en page…',
                        key: Key('mise-a-jour'),
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(
                        'MoraVox relit ce livre avec sa nouvelle analyse des pages. '
                        'Ta position et ton carnet sont gardés.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: P.t60)),
                    const SizedBox(height: 20),
                    LinearProgressIndicator(
                      value: maj == null || maj.pages == 0 ? null : maj.page / maj.pages,
                      color: P.cyan,
                      backgroundColor: P.t10,
                    ),
                    if (maj != null && maj.pages > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Page ${maj.page} sur ${maj.pages}', style: TextStyle(color: P.t54)),
                      ),
                  ]),
                ),
              ),
            ),
          );
        }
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
                    style: TextStyle(color: P.t54)),
              ]),
            ),
          );
        }
        _calculerBlocs(c);
        final taille = widget.donnees.reglages.taillePolice;
        final vitesse = widget.donnees.reglages.vitesse;
        return Scaffold(
          appBar: AppBar(
            title: Text(l.titre, maxLines: 1, overflow: TextOverflow.ellipsis),
            actions: [
              IconButton(
                key: const Key('mode-page'),
                tooltip: widget.donnees.reglages.modePage ? 'Texte remis en forme' : 'Page d\'origine du PDF',
                icon: Icon(widget.donnees.reglages.modePage ? Icons.notes : Icons.picture_as_pdf_outlined),
                onPressed: () {
                  widget.donnees.reglages.modePage = !widget.donnees.reglages.modePage;
                  widget.donnees.sauverReglages();
                  if (!widget.donnees.reglages.modePage) {
                    _dernierIndexSuivi = -1;
                    WidgetsBinding.instance.addPostFrameCallback((_) => _centrer(force: true));
                  }
                },
              ),
              TextButton(
                onPressed: _allerAPage,
                child: Text('p. ${lecteur.pageCourante}/${l.nbPages}',
                    style: TextStyle(color: P.cyan)),
              ),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(3),
              child: LinearProgressIndicator(
                value: c.phrases.isEmpty ? 0 : (lecteur.index + 1) / c.phrases.length,
                minHeight: 3,
                color: P.cyan,
                backgroundColor: P.t10,
              ),
            ),
          ),
          body: Column(children: [
            if (widget.donnees.reglages.modePage)
              Expanded(
                child: VuePageOrigine(
                  key: ValueKey('page-${l.id}'),
                  livre: l,
                  lecteur: lecteur,
                  onLirePage: (page) {
                    var i = c.pages.indexWhere((p) => p >= page);
                    while (i >= 0 && i < c.roles.length && c.roles[i] >= 3) {
                      i++;
                    }
                    if (i < 0 || i >= c.phrases.length) return;
                    setState(() => _selection = i);
                    _lireSelection();
                  },
                ),
              )
            else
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
                    initialScrollIndex: lecteur.index < _blocDePhrase.length
                        ? _blocDePhrase[lecteur.index]
                        : 0,
                    initialAlignment: 0.15,
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 80),
                    itemCount: _blocs.length,
                    itemBuilder: (ctx, b) {
                      final (debut, fin, titre) = _blocs[b];
                      final nouvellePage =
                          b == 0 || c.pages[debut] != c.pages[_blocs[b - 1].$2];
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (nouvellePage)
                            Padding(
                              padding: const EdgeInsets.only(top: 6, bottom: 2),
                              child: Text('page ${c.pages[debut]}',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(
                                      color: P.t30, fontSize: 11)),
                            ),
                          _BlocTexte(
                            phrases: c.phrases,
                            debut: debut,
                            fin: fin,
                            titre: titre,
                            active: lecteur.index,
                            taille: taille,
                            sommaire: c.roles.length > debut && c.roles[debut] >= 3,
                            detail: c.roles.length > debut && (c.roles[debut] == 4 || c.roles[debut] == 5),
                            selection: _selection,
                            onTap: (i) => _choisir(_cibleDuSommaire(c, i), defiler: c.roles.length > i && c.roles[i] >= 3),
                            onLongPress: _actionsPhrase,
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (_selection != null && _selection! < c.phrases.length)
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: Material(
                      key: const Key('barre-selection'),
                      color: P.carte,
                      elevation: 6,
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                        child: Row(children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Passage choisi · page ${c.pages[_selection!]}',
                                    style: TextStyle(fontSize: 11, color: P.t54)),
                                Text('« ${c.phrases[_selection!]} »',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontSize: 13, color: P.t)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton.icon(
                            key: const Key('lire-ici'),
                            onPressed: lecteur.moteurPret ? _lireSelection : null,
                            icon: const Icon(Icons.play_arrow),
                            label: const Text("Lire d'ici"),
                          ),
                          IconButton(
                            tooltip: 'Annuler',
                            onPressed: () => setState(() => _selection = null),
                            icon: const Icon(Icons.close),
                          ),
                        ]),
                      ),
                    ),
                  ),
                if (!_suivre && _selection == null)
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
              color: P.carte,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (!lecteur.moteurPret || lecteur.enPreparation || lecteur.minuterieActive)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                        texteEtat(lecteur),
                        style: TextStyle(fontSize: 12, color: P.t54)),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      key: const Key('minuterie'),
                      tooltip: 'Minuterie de sommeil',
                      onPressed: _minuterie,
                      icon: Icon(lecteur.minuterieActive ? Icons.bedtime : Icons.bedtime_outlined,
                          color: lecteur.minuterieActive ? P.cyan : null),
                    ),
                    IconButton(
                      tooltip: 'Phrase précédente',
                      iconSize: 30,
                      onPressed: lecteur.precedente,
                      icon: const Icon(Icons.skip_previous),
                    ),
                    IconButton.filled(
                      key: const Key('bouton-lecture'),
                      iconSize: 40,
                      onPressed: lecteur.moteurPret ? _boutonLecture : null,
                      icon: Icon(lecteur.enLecture && _selection == null ? Icons.pause : Icons.play_arrow),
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

/// Un titre ou un paragraphe, avec la phrase lue surlignée. Toucher une
/// phrase la lit ; appui long : actions (carnet, copie…).
class _BlocTexte extends StatefulWidget {
  final List<String> phrases;
  final int debut, fin, active;
  final int? selection;
  final bool titre;
  final bool sommaire;
  final bool detail;
  final double taille;
  final void Function(int) onTap, onLongPress;
  const _BlocTexte({
    required this.phrases,
    required this.debut,
    required this.fin,
    required this.titre,
    this.sommaire = false,
    this.detail = false,
    required this.active,
    this.selection,
    required this.taille,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  State<_BlocTexte> createState() => _BlocTexteState();
}

class _BlocTexteState extends State<_BlocTexte> {
  final _cle = GlobalKey();
  List<int> _debuts = [];

  /// Phrase sous le doigt ([global] : position à l'écran).
  int _phraseA(Offset global) {
    final rendu = _cle.currentContext?.findRenderObject();
    if (rendu is! RenderParagraph) return widget.debut;
    final decalage = rendu.getPositionForOffset(rendu.globalToLocal(global)).offset;
    var k = 0;
    while (k + 1 < _debuts.length && _debuts[k + 1] <= decalage) {
      k++;
    }
    return widget.debut + k;
  }

  @override
  Widget build(BuildContext context) {
    final spans = <TextSpan>[];
    _debuts = [];
    var pos = 0;
    for (var i = widget.debut; i <= widget.fin; i++) {
      final t = i == widget.fin ? widget.phrases[i] : '${widget.phrases[i]} ';
      _debuts.add(pos);
      pos += t.length;
      final active = i == widget.active;
      final choisie = i == widget.selection;
      spans.add(TextSpan(
        text: t,
        style: TextStyle(
          color: active || choisie ? P.t : P.t70,
          backgroundColor: choisie
              ? P.cyan.withValues(alpha: 0.30)
              : active
                  ? violet.withValues(alpha: 0.45)
                  : null,
          decoration: active ? TextDecoration.underline : null,
          decorationColor: P.cyan,
          decorationThickness: 2,
        ),
      ));
    }
    final style = widget.detail
        ? TextStyle(fontSize: widget.taille * 0.75, height: 1.3, color: P.t54, fontStyle: FontStyle.italic)
        : widget.sommaire
        ? TextStyle(fontSize: widget.taille * 0.85, height: 1.3, color: P.cyan, fontWeight: FontWeight.w600)
        : widget.titre
        ? TextStyle(
            fontSize: widget.taille * 1.3,
            fontWeight: FontWeight.bold,
            height: 1.3,
            color: P.t)
        : TextStyle(fontSize: widget.taille, height: 1.5);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => widget.onTap(_phraseA(d.globalPosition)),
      onLongPressStart: (d) => widget.onLongPress(_phraseA(d.globalPosition)),
      child: Padding(
        padding: widget.titre
            ? const EdgeInsets.only(top: 28, bottom: 14)
            : widget.sommaire
                ? const EdgeInsets.only(bottom: 8)
                : const EdgeInsets.only(bottom: 14),
        child: RichText(
          key: _cle,
          textAlign: widget.titre ? TextAlign.center : TextAlign.justify,
          textScaler: MediaQuery.textScalerOf(context),
          text: TextSpan(
            style: style,
            children: [
              ...spans,
            ],
          ),
        ),
      ),
    );
  }
}


/// Mode « page d'origine » : la vraie page du PDF, telle qu'imprimée. Elle
/// suit la voix ; si on tourne les pages soi-même, « Lire cette page »
/// fait partir la voix du haut de la page affichée.
class VuePageOrigine extends StatefulWidget {
  final Livre livre;
  final Lecteur lecteur;
  final void Function(int page) onLirePage;
  const VuePageOrigine({super.key, required this.livre, required this.lecteur, required this.onLirePage});

  @override
  State<VuePageOrigine> createState() => _VuePageOrigineState();
}

class _VuePageOrigineState extends State<VuePageOrigine> {
  late final PageController _pages =
      PageController(initialPage: (widget.lecteur.pageCourante - 1).clamp(0, 1 << 20));
  late int _pageAffichee = widget.lecteur.pageCourante;
  int _pageLue = -1;

  @override
  void initState() {
    super.initState();
    _pageLue = widget.lecteur.pageCourante;
    widget.lecteur.addListener(_suivre);
  }

  @override
  void dispose() {
    widget.lecteur.removeListener(_suivre);
    _pages.dispose();
    super.dispose();
  }

  /// Quand la voix passe à la page suivante, on tourne la page.
  void _suivre() {
    final p = widget.lecteur.pageCourante;
    if (p == _pageLue) return;
    final suivait = _pageAffichee == _pageLue;
    _pageLue = p;
    if (suivait && _pages.hasClients) {
      _pages.animateToPage(p - 1, duration: const Duration(milliseconds: 350), curve: Curves.easeOut);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return PdfDocumentViewBuilder.file(
      widget.livre.fichierPdf,
      builder: (context, doc) {
        if (doc == null) return const Center(child: CircularProgressIndicator());
        return Stack(children: [
          PageView.builder(
            key: const Key('pages-pdf'),
            controller: _pages,
            itemCount: doc.pages.length,
            onPageChanged: (i) => setState(() => _pageAffichee = i + 1),
            itemBuilder: (context, i) => InteractiveViewer(
              maxScale: 4,
              child: Center(
                child: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(boxShadow: [BoxShadow(color: P.ombre, blurRadius: 6)]),
                  child: PdfPageView(document: doc, pageNumber: i + 1),
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(color: P.carte, borderRadius: BorderRadius.circular(12)),
                child: Text(
                    _pageAffichee == _pageLue
                        ? 'Page $_pageAffichee · lue en ce moment'
                        : 'Page $_pageAffichee sur ${doc.pages.length}',
                    style: TextStyle(color: P.t70, fontSize: 12)),
              ),
              const Spacer(),
              if (_pageAffichee != _pageLue)
                FilledButton.icon(
                  key: const Key('lire-cette-page'),
                  onPressed: () => widget.onLirePage(_pageAffichee),
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Lire cette page'),
                ),
            ]),
          ),
        ]);
      },
    );
  }
}
