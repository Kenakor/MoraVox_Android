// Prépare le texte d'une phrase pour la voix.
//
// La voix (espeak + Piper) lit le texte tel quel : « Louis XIV » devient
// « Louis quatorze romain », « XVe siècle » devient « i-k-s-v siècle »,
// « M. Dupont » devient « èm Dupont », « 2e » devient « deux e ».
// On réécrit donc, juste avant la synthèse, ce qu'elle lit mal. Le texte
// affiché à l'écran ne change pas.

const _unites = [
  'zéro',
  'un',
  'deux',
  'trois',
  'quatre',
  'cinq',
  'six',
  'sept',
  'huit',
  'neuf',
  'dix',
  'onze',
  'douze',
  'treize',
  'quatorze',
  'quinze',
  'seize',
  'dix-sept',
  'dix-huit',
  'dix-neuf',
];
const _dizaines = [
  '',
  '',
  'vingt',
  'trente',
  'quarante',
  'cinquante',
  'soixante',
  'soixante',
  'quatre-vingt',
  'quatre-vingt',
];

String _moinsDeCent(int n) {
  if (n < 20) return _unites[n];
  final d = n ~/ 10, u = n % 10;
  if (d == 7 || d == 9) {
    final reste = 10 + u;
    final lien = (d == 7 && u == 1) ? ' et ' : '-';
    return '${_dizaines[d]}$lien${_unites[reste]}';
  }
  if (u == 0) return d == 8 ? 'quatre-vingts' : _dizaines[d];
  if (u == 1 && d != 8) return '${_dizaines[d]} et un';
  return '${_dizaines[d]}-${_unites[u]}';
}

String _moinsDeMille(int n) {
  final c = n ~/ 100, r = n % 100;
  if (c == 0) return _moinsDeCent(r);
  final cent = c == 1 ? 'cent' : '${_unites[c]} cent${r == 0 ? 's' : ''}';
  return r == 0 ? cent : '$cent ${_moinsDeCent(r)}';
}

/// Nombre en toutes lettres (0 à 999 999).
String nombreEnLettres(int n) {
  if (n < 1000) return _moinsDeMille(n);
  final m = n ~/ 1000, r = n % 1000;
  final mille = m == 1 ? 'mille' : '${_moinsDeMille(m).replaceAll(RegExp(r's$'), '')} mille';
  return r == 0 ? mille : '$mille ${_moinsDeMille(r)}';
}

/// Ordinal en toutes lettres : 1 → premier (ou première), 15 → quinzième.
String ordinalEnLettres(int n, {bool feminin = false}) {
  if (n == 1) return feminin ? 'première' : 'premier';
  var c = nombreEnLettres(n);
  if (c.endsWith('cinq')) return '${c}uième';
  if (c.endsWith('neuf')) return '${c.substring(0, c.length - 1)}vième';
  if (c.endsWith('vingts') || c.endsWith('cents')) {
    c = c.substring(0, c.length - 1); // quatre-vingts, deux cents
  }
  if (c.endsWith('e')) c = c.substring(0, c.length - 1); // quatre, onze, mille
  return '${c}ième';
}

const _valeursRomaines = {'I': 1, 'V': 5, 'X': 10, 'L': 50, 'C': 100, 'D': 500, 'M': 1000};

String _versRomain(int n) {
  const v = [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1];
  const s = ['M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I'];
  final b = StringBuffer();
  for (var i = 0; i < v.length; i++) {
    while (n >= v[i]) {
      b.write(s[i]);
      n -= v[i];
    }
  }
  return b.toString();
}

/// Valeur d'un chiffre romain écrit correctement (« XIV » → 14), sinon null.
int? valeurRomaine(String s) {
  if (s.isEmpty || s.length > 12) return null;
  var total = 0;
  for (var i = 0; i < s.length; i++) {
    final v = _valeursRomaines[s[i]];
    if (v == null) return null;
    final suiv = i + 1 < s.length ? _valeursRomaines[s[i + 1]] : null;
    total += (suiv != null && suiv > v) ? -v : v;
  }
  if (total <= 0 || total >= 4000) return null;
  return _versRomain(total) == s ? total : null;
}

// Mots après lesquels un chiffre romain, même d'une lettre, est un numéro.
const _motsNumero = {
  'loi',
  'lois',
  'chapitre',
  'chapitres',
  'livre',
  'livres',
  'tome',
  'tomes',
  'partie',
  'parties',
  'acte',
  'actes',
  'scène',
  'scènes',
  'titre',
  'article',
  'section',
  'volume',
  'annexe',
  'leçon',
  'chant',
  'épisode',
  'étape',
  'question',
  'principe',
  'règle',
  'canon',
  'psaume',
  'lettre',
  'note',
  'planche',
  'figure',
  'tableau',
  'session',
  'phase',
  'stratégie',
  'secret',
  'clé',
  'cle',
  'pilier',
  'jour',
  'semaine',
  'mois',
  'an',
  'vol',
  'chap',
  'art',
  'concile',
  'thèse',
  'axiome',
  'exemple',
  'exemples',
  'violation',
  'cas',
  'version',
  'niveau',
  'groupe',
  'étude',
  'exercice',
  'point',
};

// Sigles courants qui s'écrivent comme des chiffres romains valides.
const _pasRomains = {
  'CD',
  'DC',
  'MC',
  'MD',
  'MM',
  'XL',
  'CC',
  'CM',
  'DM',
  'LCD',
  'CDI',
  'MDC',
  'CDD',
  'DCD',
  'MI',
  'DI',
  'LI',
  'MIX',
  'DIX',
  'MIL',
  'CIL',
  'VIL',
  'CIVIL',
  'LIM',
  'DID',
  'DIV',
  'XXL',
  'XXX',
};

// Ordinal écrit après un nombre : 2e, 2ème, 2eme, 2è, 2ᵉ, XVe, XVIIIème…
const _suffixeOrdinal = r'(?:e|ème|eme|è|ᵉ|ième|ieme)';

bool _estPrenomOuTitre(String mot) =>
    RegExp(r'^[A-ZÀ-Þ][a-zà-ÿ]+$').hasMatch(mot) && !_motsCourants.contains(mot.toLowerCase());

// Mots à majuscule de début de phrase qui ne sont pas des noms propres.
const _motsCourants = {
  'le',
  'la',
  'les',
  'un',
  'une',
  'des',
  'de',
  'du',
  'et',
  'ou',
  'en',
  'au',
  'aux',
  'ce',
  'il',
  'elle',
  'on',
  'nous',
  'vous',
  'ils',
  'elles',
  'mais',
  'car',
  'donc',
  'or',
  'ni',
  'si',
  'puis',
  'voir',
  'page',
  'siècle',
  'an',
};

String _remplacerRomains(String t) {
  // Le texte est-il en capitales (titre « LOI XV · DISSIMULEZ ») ?
  final lettres = t.replaceAll(RegExp(r'[^A-Za-zÀ-ÿ]'), '');
  final enCapitales = lettres.length >= 6 && lettres.replaceAll(RegExp(r'[^a-zà-ÿ]'), '').length < lettres.length * 0.1;

  return t.replaceAllMapped(RegExp('(?<![\\wÀ-ÿ\'’.-])([IVXLCDM]+)($_suffixeOrdinal|er|re|ère|nd|nde)?(?![\\wÀ-ÿ])'), (
    m,
  ) {
    final r = m.group(1)!;
    final suffixe = m.group(2);
    final n = valeurRomaine(r);
    if (n == null) return m.group(0)!;
    final avant = t.substring(0, m.start);
    final motAvant = RegExp(r"([\wÀ-ÿ]+)\.?\s*$").firstMatch(avant)?.group(1) ?? '';
    final apresNumero = _motsNumero.contains(motAvant.toLowerCase());

    // XVe siècle, Ier, IIIe République : ordinal.
    if (suffixe != null) {
      if (suffixe == 'er') return n == 1 ? 'premier' : m.group(0)!;
      if (suffixe == 're' || suffixe == 'ère') {
        return n == 1 ? 'première' : m.group(0)!;
      }
      if (suffixe == 'nd') return n == 2 ? 'second' : m.group(0)!;
      if (suffixe == 'nde') return n == 2 ? 'seconde' : m.group(0)!;
      if (r.length == 1 && r != 'I' && r != 'V' && r != 'X') return m.group(0)!;
      return ordinalEnLettres(n);
    }
    if (_pasRomains.contains(r) && !apresNumero) return m.group(0)!;
    // Une lettre seule n'est un chiffre que pour I, V, X (« annexe C »).
    final uneLettreSure = r.length > 1 || r == 'I' || r == 'V' || r == 'X';
    // Numéro après « loi », « chapitre », « tome »… : on garde le chiffre
    // (la voix lit « 15 » correctement, mais pas « XV »).
    if (apresNumero) return uneLettreSure ? '$n' : m.group(0)!;
    // Roi, pape, siècle : « Louis XIV », « Henri IV », « Jean XXIII ».
    if (_estPrenomOuTitre(motAvant)) {
      return uneLettreSure ? nombreEnLettres(n) : m.group(0)!;
    }
    if (enCapitales) {
      // Dans un titre en capitales, seul un numéro en tête (« XV. … ») est sûr.
      final enTete = avant.trim().isEmpty && RegExp(r'^\s*[.:—–-]').hasMatch(t.substring(m.end));
      return enTete ? '$n' : m.group(0)!;
    }
    // « I. Introduction » : numéro en tête de phrase.
    if (r == 'I' && avant.trim().isEmpty && RegExp(r'^[.)]\s+[A-ZÀ-Þ]').hasMatch(t.substring(m.end))) {
      return '1';
    }
    // Ailleurs : au moins deux lettres (« la partie II », « au XV siècle »).
    if (r.length >= 2) return '$n';
    return m.group(0)!;
  });
}

String _remplacerOrdinauxArabes(String t) {
  return t.replaceAllMapped(
    RegExp('(?<![\\w,.])(\\d{1,6})($_suffixeOrdinal|er|re|ère|nd|nde|ers|res|ères|es|èmes)(?![\\wÀ-ÿ])'),
    (m) {
      final n = int.parse(m.group(1)!);
      final s = m.group(2)!;
      final pluriel = s.endsWith('s') ? 's' : '';
      if (s.startsWith('er')) return n == 1 ? 'premier$pluriel' : m.group(0)!;
      if (s.startsWith('re') || s.startsWith('ère')) {
        return n == 1 ? 'première$pluriel' : m.group(0)!;
      }
      if (s == 'nd') return n == 2 ? 'second' : m.group(0)!;
      if (s == 'nde') return n == 2 ? 'seconde' : m.group(0)!;
      return '${ordinalEnLettres(n)}$pluriel';
    },
  );
}

// Abréviations : (motif, remplacement). Les motifs sont appliqués dans l'ordre.
final _abreviations = <(RegExp, String)>[
  (RegExp(r'\bav\.\s*J\.?-?\s*C\.?'), 'avant Jésus-Christ'),
  (RegExp(r'\bapr\.\s*J\.?-?\s*C\.?'), 'après Jésus-Christ'),
  (RegExp(r'\bJ\.-C\.?'), 'Jésus-Christ'),
  (RegExp(r'\bc\.-à-d\.?'), "c'est-à-dire"),
  (RegExp(r'\bMM\.\s+(?=[A-ZÀ-Þ])'), 'Messieurs '),
  (RegExp(r"\bM\.\s+(?=[A-ZÀ-Þ]|d[’']|de\s|du\s|des\s)"), 'Monsieur '),
  (RegExp(r'\bMmes\.?\s+(?=[A-ZÀ-Þ])'), 'Mesdames '),
  (RegExp(r"\bMme\.?\s+(?=[A-ZÀ-Þ]|d[’']|de\s|du\s)"), 'Madame '),
  (RegExp(r'\bMlles\.?\s+(?=[A-ZÀ-Þ])'), 'Mesdemoiselles '),
  (RegExp(r'\bMlle\.?\s+(?=[A-ZÀ-Þ])'), 'Mademoiselle '),
  (RegExp(r'\bMgr\.?\s+(?=[A-ZÀ-Þ])'), 'Monseigneur '),
  (RegExp(r'\bDr\.?\s+(?=[A-ZÀ-Þ])'), 'Docteur '),
  (RegExp(r'\bPr\.?\s+(?=[A-ZÀ-Þ])'), 'Professeur '),
  (RegExp(r'\bMe\s+(?=[A-ZÀ-Þ][a-zà-ÿ])'), 'Maître '),
  (RegExp(r'\bSte\.?\s+(?=[A-ZÀ-Þ])'), 'Sainte '),
  (RegExp(r'\bSt\.?\s+(?=[A-ZÀ-Þ])'), 'Saint '),
  (RegExp(r'\bpp\.\s*(?=\d)'), 'pages '),
  (RegExp(r'\bp\.\s*(?=\d)'), 'page '),
  (RegExp(r'\b[nN]°\s*(?=\d)'), 'numéro '),
  (RegExp(r'\b[nN]o\s+(?=\d)'), 'numéro '),
  (RegExp(r'\bvol\.\s*(?=\d)'), 'volume '),
  (RegExp(r'\bchap\.\s*(?=\d)'), 'chapitre '),
  (RegExp(r'\bt\.\s*(?=\d)'), 'tome '),
  (RegExp(r'\bart\.\s*(?=\d)'), 'article '),
  (RegExp(r'\bfig\.\s*(?=\d)'), 'figure '),
  (RegExp(r'\bcf\.'), 'voir'),
  (RegExp(r'\benv\.\s*(?=\d)'), 'environ '),
  (RegExp(r'\bibid\.'), 'ibidem'),
  (RegExp(r'\bop\.\s*cit\.'), 'ouvrage cité'),
  (RegExp(r'\btrad\.'), 'traduction'),
  (RegExp(r'\béd\.\s'), 'édition '),
  (RegExp(r'(?<=[IVXLCDM\d](?:e|ème|ᵉ))\s+s\.(?=\s|$)'), ' siècle'),
  (RegExp(r'\s*&\s*'), ' et '),
  (RegExp(r'§\s*'), 'paragraphe '),
  (RegExp(r'\s*€'), ' euros'),
  (RegExp(r'\s*\$(?!\w)'), ' dollars'),
];

/// Texte à donner à la voix pour cette phrase.
String pourLaVoix(String phrase) {
  var t = phrase;
  for (final (motif, rempl) in _abreviations) {
    t = t.replaceAll(motif, rempl);
  }
  t = _remplacerRomains(t);
  // Intervalles : « pages 40-45 », « 1914-1918 » → « 40 à 45 ».
  t = t.replaceAllMapped(RegExp(r'(?<![\w,.-])(\d{1,4})\s*[-–]\s*(\d{1,4})(?![\w,.]\d|-)'), (m) => '${m[1]} à ${m[2]}');
  t = _remplacerOrdinauxArabes(t);
  // Puces et symboles décoratifs : la voix les épelle ou bute dessus.
  t = t.replaceAll(RegExp(r'[•●▪■◆◊❖★☆→⇒➔►▶]'), ' ');
  t = t.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  return t;
}

/// Coupe une longue phrase en morceaux à dire l'un après l'autre, aux
/// ponctuations (; : , –), pour que la voix commence plus vite. Une phrase
/// courte reste entière.
List<String> decouperPourVoix(String phrase, {int max = 160}) {
  final t = phrase.trim();
  if (t.length <= max) return [t];
  // Coupures possibles : après « ; », « : », « , » ou avant un tiret d'incise.
  final coupes = <int>[];
  for (final m in RegExp(r'[;:,](?=\s)|\s(?=[–—]\s)').allMatches(t)) {
    coupes.add(m.end);
  }
  // La coupure la plus proche du milieu, sans morceau trop court.
  int? meilleure;
  for (final c in coupes) {
    if (c < 40 || t.length - c < 40) continue;
    if (meilleure == null || (c - t.length / 2).abs() < (meilleure - t.length / 2).abs()) meilleure = c;
  }
  if (meilleure == null) return [t];
  return [
    ...decouperPourVoix(t.substring(0, meilleure), max: max),
    ...decouperPourVoix(t.substring(meilleure), max: max),
  ];
}
