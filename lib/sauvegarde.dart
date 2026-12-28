// Sauvegarde dans un fichier que l'utilisateur garde où il veut : carnet,
// statistiques, réglages et position dans chaque livre (sans les PDF).
// Désinstaller l'appli efface tout : ce fichier permet de tout retrouver.
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'donnees.dart';

const _format = 'moravox-sauvegarde';

Future<Map<String, dynamic>> creerSauvegarde(Donnees d) async => {
      'format': _format,
      'version': 1,
      'date': DateTime.now().toIso8601String(),
      'livres': [
        for (final l in d.livres)
          {
            ...l.toJson()..remove('fichierPdf'),
            // Sert à reconnaître le même PDF quand il sera réimporté.
            'taillePdf': await File(l.fichierPdf).exists() ? await File(l.fichierPdf).length() : null,
          },
        ...await d.lireAttente(),
      ],
      'carnet': [for (final n in d.carnet) n.toJson()],
      'ecoute': d.ecoute,
      'exploits': d.exploits.toList(),
      'trophesVus': d.trophesVus.toList(),
      'objectifJour': d.objectifJour,
      'objectifAnnuel': d.objectifAnnuel,
      'debutSuivi': Donnees.jour(d.debutSuivi),
    };

/// Ajoute la sauvegarde aux données actuelles, sans rien effacer. Tout est
/// lu avant la première modification : un mauvais fichier ne change rien.
Future<({int notes, int positions, int enAttente})> restaurer(Donnees d, String texte) async {
  final Object? brut;
  try {
    brut = jsonDecode(texte);
  } catch (_) {
    throw const FormatException('Ce fichier n\'est pas une sauvegarde MoraVox.');
  }
  if (brut is! Map<String, dynamic> || brut['format'] != _format) {
    throw const FormatException('Ce fichier n\'est pas une sauvegarde MoraVox.');
  }
  final List<Note> notes;
  final List<Map<String, dynamic>> livres;
  final Map<String, int> ecoute;
  final Set<String> exploits, vus;
  final DateTime? debut;
  try {
    notes = [for (final n in brut['carnet'] as List) Note.fromJson(n)];
    livres = (brut['livres'] as List).cast<Map<String, dynamic>>().toList();
    for (final l in livres) {
      Livre.fromJson({...l, 'fichierPdf': ''}); // vérifie que l'entrée est complète
    }
    ecoute = (brut['ecoute'] as Map).map((k, v) => MapEntry(Donnees.jour(DateTime.parse('$k')), (v as num).toInt()));
    exploits = (brut['exploits'] as List).cast<String>().toSet();
    vus = (brut['trophesVus'] as List).cast<String>().toSet();
    debut = DateTime.tryParse('${brut['debutSuivi']}');
  } catch (_) {
    throw const FormatException('Cette sauvegarde est abîmée. Rien n\'a été modifié.');
  }

  final connues = d.carnet.map((n) => n.id).toSet();
  final nouvelles = notes.where((n) => !connues.contains(n.id)).toList();
  d.carnet
    ..addAll(nouvelles)
    ..sort((a, b) => b.date.compareTo(a.date));
  for (final e in ecoute.entries) {
    if (e.value > (d.ecoute[e.key] ?? 0)) d.ecoute[e.key] = e.value;
  }
  d.exploits.addAll(exploits);
  d.trophesVus.addAll(vus);
  if (debut != null && debut.isBefore(d.debutSuivi)) d.debutSuivi = debut;
  // Appli neuve : on reprend aussi les objectifs.
  if (connues.isEmpty && d.livres.isEmpty) {
    d.objectifJour = ((brut['objectifJour'] as num?)?.toInt() ?? d.objectifJour).clamp(5, 120);
    d.objectifAnnuel = ((brut['objectifAnnuel'] as num?)?.toInt() ?? d.objectifAnnuel).clamp(1, 100);
  }

  // Livres déjà là : position rendue si la lecture n'y a pas commencé.
  // Les autres attendent que leur PDF soit réimporté.
  final attente = [...await d.lireAttente()];
  var positions = 0;
  for (final s in livres) {
    Livre? ici = d.livreParId(s['id'] as String);
    if (ici == null) {
      for (final l in d.livres) {
        if (await _memePdf(l, s)) ici = l;
      }
    }
    if (ici != null) {
      if (ici.position == 0 && (s['position'] as int) > 0) positions++;
      _appliquer(d, ici, s);
    } else if (!attente.any((a) => a['id'] == s['id'])) {
      attente.add(s);
    }
  }
  await d.ecrireAttente(attente);
  await d.sauverCarnet();
  await d.sauverLivres();
  await d.sauverStats();
  return (notes: nouvelles.length, positions: positions, enAttente: attente.length);
}

Future<bool> _memePdf(Livre l, Map<String, dynamic> s) async {
  if (s['taillePdf'] == null || s['nbPages'] != l.nbPages) return false;
  final f = File(l.fichierPdf);
  return await f.exists() && await f.length() == s['taillePdf'];
}

void _appliquer(Donnees d, Livre l, Map<String, dynamic> s) {
  final vieux = Livre.fromJson({...s, 'fichierPdf': ''});
  int recaler(int i) => l.nbPhrases == 0
      ? 0
      : (vieux.nbPhrases == l.nbPhrases || vieux.nbPhrases == 0
              ? i
              : (i * l.nbPhrases / vieux.nbPhrases).floor())
          .clamp(0, l.nbPhrases - 1);
  if (l.position == 0) l.position = recaler(vieux.position);
  l.termineLe ??= vieux.termineLe;
  l.derniereLecture ??= vieux.derniereLecture;
  if (vieux.titreChoisi && !l.titreChoisi) {
    l.titre = vieux.titre;
    l.titreChoisi = true;
  }
  if (vieux.id == l.id) return;
  for (final n in d.carnet) {
    if (n.livreId != vieux.id) continue;
    n.livreId = l.id;
    if (n.phrase != null) n.phrase = recaler(n.phrase!);
  }
}

/// Un PDF vient d'être importé : s'il figurait dans une sauvegarde
/// restaurée, on retrouve la position et les notes.
Future<void> appliquerAttente(Donnees d, Livre l) async {
  final attente = [...await d.lireAttente()];
  for (final s in attente) {
    if (!await _memePdf(l, s)) continue;
    _appliquer(d, l, s);
    attente.remove(s);
    await d.sauverLivres();
    await d.sauverCarnet();
    await d.ecrireAttente(attente);
    return;
  }
}

/// Le carnet en texte lisible, groupé par livre.
String carnetEnTexte(List<Note> notes) {
  final parLivre = <String, List<Note>>{};
  for (final n in notes) {
    parLivre.putIfAbsent(n.titreLivre ?? 'Sans livre', () => []).add(n);
  }
  final b = StringBuffer('Carnet MoraVox\n');
  parLivre.forEach((titre, liste) {
    b.write('\n$titre\n${'=' * titre.length}\n');
    liste.sort((a, c) => (a.phrase ?? 1 << 30).compareTo(c.phrase ?? 1 << 30));
    for (final n in liste) {
      b.write('\n[${nomsTypes[n.type]}${n.page == null ? '' : ', p. ${n.page}'}] ${n.texte}\n');
      if (n.contexte != null) b.write('  « ${n.contexte} »\n');
    }
  });
  return b.toString();
}

Future<void> _partager(String nom, String texte, String type, String sujet) async {
  final f = File(p.join((await getTemporaryDirectory()).path, nom));
  await f.writeAsString(texte, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: type)], subject: sujet));
}

Future<void> partagerCarnet(List<Note> notes) => _partager(
    'moravox-carnet-${Donnees.jour(DateTime.now())}.txt', carnetEnTexte(notes), 'text/plain', 'Carnet MoraVox');

Future<void> partagerSauvegarde(Donnees d) async => _partager(
    'moravox-sauvegarde-${Donnees.jour(DateTime.now())}.json',
    jsonEncode(await creerSauvegarde(d)),
    'application/json',
    'Sauvegarde MoraVox');

Future<void> choisirEtRestaurer(BuildContext context, Donnees d) async {
  final f = await FilePicker.pickFile();
  if (f?.path == null) return;
  String message;
  try {
    final r = await restaurer(d, await File(f!.path!).readAsString());
    message = 'Sauvegarde restaurée : ${r.notes} note(s) ajoutée(s), ${r.positions} position(s) retrouvée(s).'
        '${r.enAttente == 0 ? '' : ' ${r.enAttente} livre(s) reprendront au bon endroit dès que tu réimporteras leur PDF.'}';
  } on FormatException catch (e) {
    message = e.message;
  } catch (_) {
    message = 'Ce fichier n\'a pas pu être lu.';
  } finally {
    FilePicker.clearTemporaryFiles().catchError((_) {});
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 6)));
}
