// Découpage d'un texte en phrases, pour la lecture et le surlignage.

const _abreviations = {
  'M', 'Mme', 'Mlle', 'MM', 'Dr', 'Pr', 'St', 'Ste', 'etc', 'cf', 'p',
  'pp', 'vol', 'chap', 'fig', 'env', 'av', 'J.-C', 'n°', 'no', 'art',
};

List<String> decouperPhrases(String texte) {
  final propre = texte.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (propre.isEmpty) return [];
  final phrases = <String>[];
  final fin = RegExp(r'[.!?…]+(?:\s*["»”)])*\s+(?=[«"“(A-ZÀ-ÖØ-Þ0-9—–-])');
  var debut = 0;
  for (final m in fin.allMatches(propre)) {
    final morceau = propre.substring(debut, m.start);
    final dernierMot = RegExp(r'([\wÀ-ÿ.\-°]+)$').firstMatch(morceau)?.group(1);
    // Numéro de liste en début de morceau (« 1. », « IV. ») : on ne coupe pas.
    if (RegExp(r'^\s*([0-9]{1,3}|[IVXLC]{1,6}|[a-z])$').hasMatch(morceau)) continue;
    if (dernierMot != null &&
        propre[m.start] == '.' &&
        (_abreviations.contains(dernierMot) ||
            RegExp(r'^[A-ZÀ-Þ]$').hasMatch(dernierMot))) {
      continue; // abréviation ou initiale : on ne coupe pas
    }
    phrases.add(propre.substring(debut, m.end).trim());
    debut = m.end;
  }
  if (debut < propre.length) phrases.add(propre.substring(debut).trim());
  return phrases.where((p) => p.isNotEmpty).toList();
}
