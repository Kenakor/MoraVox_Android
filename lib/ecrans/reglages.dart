import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../donnees.dart';
import '../import_pdf.dart' show versionAnalyse;
import '../journal.dart';
import '../lecteur.dart';
import '../mise_a_jour.dart';
import '../sauvegarde.dart';
import '../signalement.dart';
import '../theme.dart';
import '../tts_engine.dart' show toutesLesVoix;

class EcranReglages extends StatelessWidget {
  final Donnees donnees;
  final Lecteur lecteur;
  const EcranReglages({super.key, required this.donnees, required this.lecteur});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([donnees, lecteur]),
      builder: (context, _) {
        final r = donnees.reglages;
        return Scaffold(
          appBar: AppBar(title: const Text('Réglages')),
          body: ListView(
            padding: const EdgeInsets.all(8),
            children: [
              const _Titre('Voix'),
              for (final v in toutesLesVoix)
                ListTile(
                  key: Key('voix-${v.id}'),
                  leading: Icon(
                      lecteur.moteur.voix.id == v.id ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                      color: lecteur.moteur.voix.id == v.id ? P.cyan : null),
                  title: Text('${v.nom} : ${v.description}'),
                  subtitle: lecteur.moteur.voix.id == v.id
                      ? Text('Hors ligne · ${lecteur.etatMoteur}')
                      : const Text('Hors ligne'),
                  trailing: lecteur.moteur.voix.id == v.id && lecteur.moteurPret
                      ? IconButton(
                          key: Key('essai-${v.id}'),
                          tooltip: 'Écouter un exemple',
                          icon: const Icon(Icons.volume_up),
                          onPressed: () => lecteur.direExemple())
                      : null,
                  onTap: () => lecteur.changerVoix(v.id),
                ),
              ListTile(
                title: Text('Vitesse de lecture : ×${r.vitesse.toStringAsFixed(1)}'),
                subtitle: Slider(
                  value: r.vitesse,
                  min: 0.6,
                  max: 2.0,
                  divisions: 14,
                  label: '×${r.vitesse.toStringAsFixed(1)}',
                  onChanged: (v) {
                    r.vitesse = v;
                    donnees.rafraichir();
                  },
                  onChangeEnd: (v) => lecteur.changerVitesse(v),
                ),
              ),
              const _Titre('Affichage'),
              ListTile(
                title: const Text('Thème'),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'clair', icon: Icon(Icons.light_mode), label: Text('Clair')),
                      ButtonSegment(value: 'sombre', icon: Icon(Icons.dark_mode), label: Text('Sombre')),
                      ButtonSegment(value: 'auto', icon: Icon(Icons.brightness_auto), label: Text('Auto')),
                    ],
                    selected: {r.theme},
                    onSelectionChanged: (v) {
                      r.theme = v.first;
                      donnees.sauverReglages();
                    },
                  ),
                ),
              ),
              ListTile(
                title: Text('Objectif du jour : ${donnees.objectifJour} min d\'écoute'),
                subtitle: Slider(
                  value: donnees.objectifJour.toDouble(),
                  min: 5,
                  max: 120,
                  divisions: 23,
                  label: '${donnees.objectifJour} min',
                  onChanged: (v) {
                    donnees.objectifJour = v.round();
                    donnees.rafraichir();
                  },
                  onChangeEnd: (_) => donnees.sauverStats(),
                ),
              ),
              ListTile(
                title: Text('Taille du texte : ${r.taillePolice.round()}'),
                subtitle: Slider(
                  value: r.taillePolice,
                  min: 14,
                  max: 30,
                  divisions: 8,
                  onChanged: (v) {
                    r.taillePolice = v;
                    donnees.rafraichir();
                  },
                  onChangeEnd: (_) => donnees.sauverReglages(),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('Aperçu du texte de lecture.',
                    style: TextStyle(fontSize: r.taillePolice)),
              ),
              const _Titre('Import des PDF'),
              SwitchListTile(
                title: const Text('Retirer en-têtes, pieds de page et numéros'),
                subtitle: const Text(
                    "S'applique aux prochains imports. Pour un livre déjà importé : "
                    'Bibliothèque, ⋮ à côté du livre, puis « Réimporter ».'),
                value: r.filtrerEntetes,
                onChanged: (v) {
                  r.filtrerEntetes = v;
                  donnees.sauverReglages();
                },
              ),
              const _Titre('Sauvegarde'),
              ListTile(
                key: const Key('sauvegarder'),
                leading: const Icon(Icons.save_alt),
                title: const Text('Sauvegarder mes données'),
                subtitle: const Text('Carnet, statistiques et position dans chaque livre, dans un fichier à garder '
                    'hors de l\'appli. Les PDF ne sont pas inclus.'),
                onTap: () => partagerSauvegarde(donnees),
              ),
              ListTile(
                key: const Key('restaurer'),
                leading: const Icon(Icons.settings_backup_restore),
                title: const Text('Restaurer une sauvegarde'),
                subtitle: const Text('S\'ajoute à tes données actuelles, sans rien effacer.'),
                onTap: () => choisirEtRestaurer(context, donnees),
              ),
              const _Titre('Passages signalés'),
              FutureBuilder<List<Map<String, dynamic>>>(
                future: lireSignalements(donnees),
                builder: (context, snap) {
                  final n = snap.data?.length ?? 0;
                  return ListTile(
                    key: const Key('signalements'),
                    leading: const Icon(Icons.flag_outlined),
                    title: Text(n == 0 ? 'Aucun passage signalé' : '$n passage(s) signalé(s)'),
                    subtitle: const Text(
                        'Appui long sur une phrase mal lue → « Signaler ». Envoie-les pour qu\'ils soient corrigés pour tous les livres.'),
                    trailing: n == 0
                        ? null
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                                tooltip: 'Envoyer',
                                icon: const Icon(Icons.send),
                                onPressed: () => envoyerSignalements(donnees)),
                            IconButton(
                                tooltip: 'Effacer',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () async {
                                  await effacerSignalements(donnees);
                                  donnees.sauverReglages();
                                }),
                          ]),
                  );
                },
              ),
              ListTile(
                key: const Key('journal'),
                leading: const Icon(Icons.receipt_long_outlined),
                title: const Text('Envoyer le journal technique'),
                subtitle: const Text('Si un import bloque ou plante : il dit à quelle étape.'),
                trailing: const Icon(Icons.send),
                onTap: () {
                  final c = cheminJournal;
                  if (c == null || !File(c).existsSync()) return;
                  SharePlus.instance.share(ShareParams(
                    files: [XFile(c, mimeType: 'text/plain')],
                    subject: 'MoraVox : journal technique',
                  ));
                },
              ),
              const _Titre('À propos'),
              ListTile(
                key: const Key('version'),
                title: Text('MoraVox version ${const String.fromEnvironment('VERSION', defaultValue: 'test')}'),
                subtitle: Text(
                    'Analyse des pages : version $versionAnalyse. '
                    'Livres à jour : ${donnees.livres.where((l) => l.formatImport >= versionAnalyse).length}'
                    ' sur ${donnees.livres.length}.'),
              ),
              if (miseAJourLivres != null)
                ListenableBuilder(
                  listenable: miseAJourLivres!,
                  builder: (context, _) {
                    final m = miseAJourLivres!;
                    return ListTile(
                      leading: m.active
                          ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5))
                          : const Icon(Icons.auto_fix_high),
                      title: Text(m.active
                          ? 'Réanalyse en cours : « ${m.titreEnCours} »'
                          : 'Réanalyser tous les livres maintenant'),
                      subtitle: Text(m.active
                          ? 'Page ${m.page} sur ${m.pages}'
                          : 'Refait la mise en page de chaque livre. Position et carnet gardés.'),
                      onTap: m.active
                          ? null
                          : () => lecteur.pendantReanalyse(() async {
                                for (final l in donnees.livres) {
                                  l.formatImport = 0;
                                }
                                await donnees.sauverLivres();
                                await m.tout();
                              }),
                    );
                  },
                ),
              ListTile(
                title: const Text('MoraVox pour Android'),
                subtitle: Text(
                    '${donnees.livres.length} livre(s), ${donnees.carnet.length} note(s). '
                    'Tout reste sur ce téléphone, sans connexion.'),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Titre extends StatelessWidget {
  final String texte;
  const _Titre(this.texte);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(texte.toUpperCase(),
            style: const TextStyle(
                color: violet, fontWeight: FontWeight.bold, letterSpacing: 1.2)),
      );
}
