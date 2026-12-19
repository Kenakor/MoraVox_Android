// Journal technique : chaque étape d'import ou de réanalyse y est notée avec
// sa durée. En cas de blocage sur le téléphone, Kena l'envoie depuis Réglages
// et on voit exactement l'étape fautive.
import 'dart:io';

import 'package:path/path.dart' as p;

String? _chemin;
Future<void> _file = Future.value();

void initJournal(String dossier) => _chemin = p.join(dossier, 'journal.txt');

String? get cheminJournal => _chemin;

void journal(String texte) {
  final ligne = '${DateTime.now().toIso8601String().substring(0, 19)} $texte\n';
  // ignore: avoid_print
  print('MORAVOX-JOURNAL $texte');
  final c = _chemin;
  if (c == null) return;
  _file = _file.then((_) async {
    try {
      final f = File(c);
      if (await f.exists() && await f.length() > 300000) {
        // Garder la fin seulement.
        final t = await f.readAsString();
        await f.writeAsString(t.substring(t.length - 150000));
      }
      await f.writeAsString(ligne, mode: FileMode.append, flush: true);
    } catch (_) {}
  });
}
