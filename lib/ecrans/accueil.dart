import 'dart:math';
// Accueil : série d'écoute, livres en cours, raccourcis, chiffres de l'année.

import 'package:material_ui/material_ui.dart';

import '../donnees.dart';
import '../lecteur.dart';
import '../mise_a_jour.dart';
import '../theme.dart';
import 'commun.dart';
import 'trophees_ecran.dart';

const _jours = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];
const _mois = [
  'janvier', 'février', 'mars', 'avril', 'mai', 'juin', 'juillet', 'août',
  'septembre', 'octobre', 'novembre', 'décembre'
];

String duree(int secondes) {
  final m = secondes ~/ 60;
  if (m < 60) return '$m min';
  return '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')}';
}

class EcranAccueil extends StatelessWidget {
  final Donnees donnees;
  final Lecteur lecteur;
  final void Function(int onglet) aller;
  const EcranAccueil(
      {super.key, required this.donnees, required this.lecteur, required this.aller});

  Future<void> _ecouter(BuildContext context, Livre l) async {
    if (!await ouvrirOuExpliquer(context, lecteur, l)) return;
    aller(2);
    lecteur.lire(lecteur.index);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([donnees, lecteur]),
      builder: (context, _) {
        final h = DateTime.now().hour;
        final salut = h < 5 || h >= 18 ? 'Bonsoir' : 'Bonjour';
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                _entete(context, salut),
                const SizedBox(height: 16),
                if (miseAJourLivres != null)
                  ListenableBuilder(
                    listenable: miseAJourLivres!,
                    builder: (context, _) {
                      final m = miseAJourLivres!;
                      if (!m.active) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: P.cyan.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(children: [
                            const SizedBox(
                                width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Mise en page améliorée pour « ${m.titreEnCours} »'
                                '${m.total > 1 ? ' (${m.faits + 1}/${m.total})' : ''}'
                                '${m.pages > 0 ? ' · page ${m.page}/${m.pages}' : ''}',
                                style: TextStyle(color: P.t70, fontSize: 13),
                              ),
                            ),
                          ]),
                        ),
                      );
                    },
                  ),
                CarteNiveau(donnees: donnees, onTap: () => _trophees(context)),
                const SizedBox(height: 14),
                _serie(context),
                _enCours(context),
                _raccourcis(context),
                _chiffres(context),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _entete(BuildContext context, String salut) {
    final d = DateTime.now();
    return Row(children: [
      Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [violet, P.cyan]),
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Icon(Icons.graphic_eq, color: Colors.white, size: 28),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$salut !', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          Text('${d.day} ${_mois[d.month - 1]} · MoraVox',
              style: TextStyle(color: P.t54)),
        ]),
      ),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
            foregroundColor: P.cyan,
            side: BorderSide(color: P.cyan),
            shape: const StadiumBorder()),
        onPressed: () => lancerImport(context, donnees),
        icon: const Icon(Icons.add),
        label: const Text('Ajouter'),
      ),
    ]);
  }

  Widget _serie(BuildContext context) {
    final serie = donnees.serie;
    final maintenant = DateTime.now();
    final lundi = DateTime(maintenant.year, maintenant.month, maintenant.day - (maintenant.weekday - 1));
    final aujourdhui = donnees.ecoute[Donnees.jour(maintenant)] ?? 0;
    return Carte(
      icone: Icons.local_fire_department,
      couleur: orange,
      titre: 'Série d\'écoute',
      child: Column(children: [
        Row(children: [
          // Anneau : progression vers l'objectif du jour.
          SizedBox(
            width: 62,
            height: 62,
            child: Stack(alignment: Alignment.center, children: [
              SizedBox(
                width: 62,
                height: 62,
                child: CircularProgressIndicator(
                  value: (aujourdhui / (donnees.objectifJour * 60)).clamp(0.0, 1.0),
                  strokeWidth: 5,
                  color: orange,
                  backgroundColor: P.t12,
                  strokeCap: StrokeCap.round,
                ),
              ),
              Icon(Icons.local_fire_department, size: 36, color: serie > 0 ? orange : P.t24),
            ]),
          ),
          const SizedBox(width: 6),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('$serie',
                style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, height: 1)),
            Text(serie > 1 ? 'JOURS' : 'JOUR',
                style: TextStyle(color: P.t60, fontWeight: FontWeight.bold)),
          ]),
          const SizedBox(width: 8),
          // Rétrécit au besoin sur les petits écrans.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var k = 0; k < 7; k++)
                    _point(DateTime(lundi.year, lundi.month, lundi.day + k), k, maintenant),
                ]),
                const SizedBox(height: 8),
                Text('Record : ${donnees.record} jour${donnees.record > 1 ? 's' : ''}',
                    style: TextStyle(color: P.t60)),
              ]),
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Text(
          aujourdhui >= donnees.objectifJour * 60
              ? 'Objectif du jour atteint : ${duree(aujourdhui)}. Ta flamme brille.'
              : aujourdhui >= 60
                  ? 'Aujourd\'hui : ${duree(aujourdhui)} sur ${donnees.objectifJour} min. Encore ${donnees.objectifJour - aujourdhui ~/ 60} min pour l\'objectif.'
                  : 'Écoute au moins une minute aujourd\'hui pour garder ta flamme. Objectif : ${donnees.objectifJour} min.',
          style: TextStyle(color: P.t70),
        ),
      ]),
    );
  }

  Widget _point(DateTime d, int k, DateTime maintenant) {
    final actif = donnees.jourActif(d);
    final estAujourdhui = Donnees.jour(d) == Donnees.jour(maintenant);
    final futur = d.isAfter(maintenant);
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Column(children: [
        Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: actif ? orange : (futur ? P.t10 : P.t24),
            border: estAujourdhui ? Border.all(color: P.t, width: 2) : null,
          ),
        ),
        const SizedBox(height: 3),
        Text(_jours[k], style: TextStyle(fontSize: 10, color: P.t54)),
      ]),
    );
  }

  Widget _enCours(BuildContext context) {
    final enCours = donnees.livres
        .where((l) => l.enCours)
        .toList()
      ..sort((a, b) => (b.derniereLecture ?? b.ajoute).compareTo(a.derniereLecture ?? a.ajoute));
    return Carte(
      icone: Icons.menu_book,
      titre: 'En cours',
      action: TextButton(
        onPressed: () => aller(1),
        child: Text('Tout voir · ${donnees.livres.length}'),
      ),
      child: enCours.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(children: [
                Text('Aucun livre pour l\'instant.', style: TextStyle(color: P.t70)),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => lancerImport(context, donnees),
                  icon: const Icon(Icons.add),
                  label: const Text('Importer mon premier PDF'),
                ),
              ]),
            )
          : SizedBox(
              height: 150,
              // Défilement carte par carte : chaque carte s'arrête bien
              // alignée, la suivante dépasse un peu pour inviter à glisser.
              child: PageView.builder(
                controller: PageController(
                    viewportFraction: enCours.length == 1 ? 1.0 : 0.9),
                padEnds: false,
                itemCount: enCours.length.clamp(0, 10),
                itemBuilder: (ctx, i) => Padding(
                  padding: EdgeInsets.only(right: enCours.length == 1 ? 0 : 10),
                  child: _carteLivre(ctx, enCours[i]),
                ),
              ),
            ),
    );
  }

  Widget _carteLivre(BuildContext context, Livre l) {
    final pct = (l.progression * 100).round();
    final actif = lecteur.livre?.id == l.id && lecteur.enLecture;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: P.t.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Couverture(livre: l, largeur: 90),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text.rich(TextSpan(children: [
              TextSpan(text: '$pct', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
              const TextSpan(text: '%', style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            ])),
            const SizedBox(height: 4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  value: l.progression, minHeight: 6, color: P.cyan, backgroundColor: P.t12),
            ),
            const SizedBox(height: 6),
            Text(l.titre, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: P.t70)),
            const Spacer(),
            Align(
              alignment: Alignment.bottomRight,
              child: IconButton.filled(
                onPressed: () => actif ? lecteur.pause() : _ecouter(context, l),
                icon: Icon(actif ? Icons.pause : Icons.play_arrow),
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _raccourcis(BuildContext context) {
    Widget bouton(IconData ic, String t, VoidCallback f) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Material(
              color: P.carte,
              borderRadius: BorderRadius.circular(18),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: f,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: P.t10)),
                  child: Column(children: [
                    CircleAvatar(
                        radius: 20,
                        backgroundColor: violet.withValues(alpha: 0.25),
                        child: Icon(ic, color: P.t)),
                    const SizedBox(height: 8),
                    Text(t, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                  ]),
                ),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(children: [
        bouton(Icons.calendar_month, 'Calendrier', () => _calendrier(context)),
        bouton(Icons.edit_note, 'Carnet', () => aller(3)),
        bouton(Icons.emoji_events, 'Trophées', () => _trophees(context)),
        bouton(Icons.tune, 'Réglages', () => aller(4)),
      ]),
    );
  }

  Widget _chiffres(BuildContext context) {
    final annee = DateTime.now().year;
    final finis = donnees.livresTerminesEn(annee);
    final obj = donnees.objectifAnnuel;
    final ratio = obj == 0 ? 0.0 : (finis / obj).clamp(0.0, 1.0);
    // Le compte part du début du suivi si celui-ci date de cette année.
    final debutAnnee = DateTime(annee);
    final ds = donnees.debutSuivi;
    final depart = ds.isAfter(debutAnnee) ? DateTime(ds.year, ds.month, ds.day) : debutAnnee;
    final periode = DateTime(annee + 1).difference(depart).inDays;
    final joursEcoules = DateTime.now().difference(depart).inDays + 1;
    final enRodage = joursEcoules < 7;
    final attendu = obj * joursEcoules / max(periode, 1);
    final ecart = (finis - attendu).round();
    final rythme = enRodage ? null : (finis * periode / joursEcoules).round();
    final maintenant = DateTime.now();
    final semaine = donnees.secondesDepuis(maintenant.subtract(Duration(days: maintenant.weekday - 1)));
    return Carte(
      icone: Icons.insights,
      titre: 'En chiffres',
      action: TextButton.icon(
        onPressed: () => _changerObjectif(context),
        icon: const Icon(Icons.flag_outlined, size: 18),
        label: const Text('Objectif'),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text.rich(TextSpan(children: [
            TextSpan(text: '$finis', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
            TextSpan(text: '/$obj livres en $annee', style: TextStyle(color: P.t70, fontSize: 16)),
          ])),
          const Spacer(),
          Text('${(ratio * 100).round()} %', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: ratio, minHeight: 10, color: P.cyan, backgroundColor: P.t12),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: (ecart >= 0 || enRodage ? P.vert : orange).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              enRodage && ecart <= 0
                  ? '✦ Suivi démarré le ${ds.day}/${ds.month}'
                  : ecart > 0
                  ? '↗ $ecart livre${ecart > 1 ? 's' : ''} d\'avance'
                  : ecart == 0
                      ? '→ Dans les temps'
                      : '↘ ${-ecart} livre${ecart < -1 ? 's' : ''} de retard',
              style: TextStyle(color: ecart >= 0 || enRodage ? P.vert : orange, fontWeight: FontWeight.bold),
            ),
          ),
          const Spacer(),
          if (rythme != null)
            Text('À ce rythme : ~$rythme', style: TextStyle(color: P.t60)),
        ]),
        Divider(height: 28, color: P.t12),
        Row(children: [
          _stat('Cette semaine', duree(semaine)),
          _stat('Au total', duree(donnees.secondesTotal)),
          _stat('Notes', '${donnees.carnet.length}'),
        ]),
      ]),
    );
  }

  Widget _stat(String t, String v) => Expanded(
        child: Column(children: [
          Text(v, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          Text(t, style: TextStyle(color: P.t54, fontSize: 12)),
        ]),
      );

  Future<void> _changerObjectif(BuildContext context) async {
    var v = donnees.objectifAnnuel.toDouble();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Objectif de l\'année'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${v.round()} livres', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900)),
            Slider(value: v, min: 1, max: 100, divisions: 99, onChanged: (x) => set(() => v = x)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Valider')),
          ],
        ),
      ),
    );
    if (ok == true) {
      donnees.objectifAnnuel = v.round();
      await donnees.sauverStats();
    }
  }

  void _calendrier(BuildContext context) {
    final m = DateTime.now();
    final premier = DateTime(m.year, m.month);
    final nbJours = DateTime(m.year, m.month + 1, 0).day;
    final decalage = premier.weekday - 1;
    final totalMois = donnees.secondesDepuis(premier);
    showModalBottomSheet(
      context: context,
      backgroundColor: P.carte,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('${_mois[m.month - 1][0].toUpperCase()}${_mois[m.month - 1].substring(1)} ${m.year}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            Text('${duree(totalMois)} d\'écoute ce mois-ci', style: TextStyle(color: P.t60)),
            const SizedBox(height: 14),
            Row(children: [
              for (final j in _jours)
                Expanded(child: Center(child: Text(j, style: TextStyle(color: P.t54)))),
            ]),
            const SizedBox(height: 6),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                for (var k = 0; k < decalage; k++) const SizedBox(),
                for (var d = 1; d <= nbJours; d++)
                  Builder(builder: (_) {
                    final date = DateTime(m.year, m.month, d);
                    final s = donnees.ecoute[Donnees.jour(date)] ?? 0;
                    final intensite = (s / 1800).clamp(0.0, 1.0);
                    return Container(
                      margin: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: s >= 60
                            ? Color.lerp(orange.withValues(alpha: 0.45), orange, intensite)
                            : P.t10,
                        border: d == m.day ? Border.all(color: P.t, width: 2) : null,
                      ),
                      alignment: Alignment.center,
                      child: Text('$d', style: const TextStyle(fontSize: 12)),
                    );
                  }),
              ],
            ),
          ]),
        ),
      ),
    );
  }

  void _trophees(BuildContext context) {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ListenableBuilder(
        listenable: donnees,
        builder: (_, _) => EcranTrophees(donnees: donnees),
      ),
    ));
  }
}
