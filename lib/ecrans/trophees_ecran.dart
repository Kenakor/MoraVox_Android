import 'package:material_ui/material_ui.dart';

import '../donnees.dart';
import '../theme.dart';
import '../trophees.dart';

class EcranTrophees extends StatelessWidget {
  final Donnees donnees;
  const EcranTrophees({super.key, required this.donnees});

  @override
  Widget build(BuildContext context) {
    final d = donnees;
    final obtenus = trophesObtenus(d).length;
    final n = niveau(d);
    return Scaffold(
      appBar: AppBar(title: Text('Trophées · $obtenus/$nombreTotalTrophees')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          CarteNiveau(donnees: d),
          const SizedBox(height: 8),
          Text('${n.pts} points. Chaque palier rapporte des points : '
              'Bronze 10, Argent 25, Or 50, Platine 100, Diamant 200, Légende 400, Mythe 800. '
              'Exploit : 40. Et 1 point par 5 minutes d\'écoute.',
              style: TextStyle(color: P.t54, fontSize: 12)),
          const SizedBox(height: 16),
          for (final f in familles) _famille(f),
          const SizedBox(height: 8),
          Text('EXPLOITS', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2, color: P.t60)),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 0.78,
            mainAxisSpacing: 10,
            crossAxisSpacing: 8,
            children: [
              for (final e in exploits) _exploit(e.nom, e.description, e.icone, e.obtenu(d)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _famille(Famille f) {
    final v = f.valeur(donnees);
    final k = f.atteints(donnees);
    final suivant = k < f.seuils.length ? f.seuils[k] : null;
    final precedent = k == 0 ? 0 : f.seuils[k - 1];
    final ratio = suivant == null ? 1.0 : ((v - precedent) / (suivant - precedent)).clamp(0.0, 1.0);
    final couleur = k == 0 ? P.t24 : paliers[k - 1].couleur;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: P.carte,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: P.bord),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: couleur.withValues(alpha: 0.2),
            child: Icon(f.icone, color: k == 0 ? P.t38 : couleur),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.nom, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text(k == 0 ? 'Pas encore de palier' : 'Palier ${paliers[k - 1].nom}',
                  style: TextStyle(color: k == 0 ? P.t54 : couleur, fontWeight: FontWeight.w600)),
            ]),
          ),
          Text('$k/${f.seuils.length}', style: TextStyle(color: P.t60, fontWeight: FontWeight.bold)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          for (var i = 0; i < f.seuils.length; i++)
            Expanded(
              child: Container(
                height: 8,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                decoration: BoxDecoration(
                  color: i < k ? paliers[i].couleur : P.t12,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
        ]),
        const SizedBox(height: 8),
        if (suivant != null) ...[
          Text('Prochain : ${f.libelle(suivant)} (${paliers[k].nom})',
              style: TextStyle(color: P.t70, fontSize: 13)),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: ratio, minHeight: 5, color: P.cyan, backgroundColor: P.t12),
          ),
          const SizedBox(height: 2),
          Text('$v / $suivant ${f.unite}', style: TextStyle(color: P.t54, fontSize: 11)),
        ] else
          Text('Tous les paliers sont atteints. Respect.', style: TextStyle(color: couleur)),
      ]),
    );
  }

  Widget _exploit(String nom, String desc, IconData ic, bool ok) => Column(children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: ok ? const Color(0xFFFF8A3D).withValues(alpha: 0.22) : P.t10,
          child: Icon(ic, size: 28, color: ok ? const Color(0xFFFF8A3D) : P.t24),
        ),
        const SizedBox(height: 6),
        Text(nom,
            textAlign: TextAlign.center,
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: ok ? P.t : P.t38)),
        Text(desc, textAlign: TextAlign.center, style: TextStyle(fontSize: 10, color: P.t38)),
      ]);
}

/// Niveau, points et barre vers le niveau suivant.
class CarteNiveau extends StatelessWidget {
  final Donnees donnees;
  final VoidCallback? onTap;
  const CarteNiveau({super.key, required this.donnees, this.onTap});

  @override
  Widget build(BuildContext context) {
    final n = niveau(donnees);
    final ratio = ((n.pts - n.debut) / (n.fin - n.debut)).clamp(0.0, 1.0);
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(
            colors: [violet, P.cyan],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: Row(children: [
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.22),
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: Text('${n.niveau}',
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: Colors.white)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Niveau ${n.niveau} · ${n.titre}',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                    value: ratio, minHeight: 8, color: Colors.white, backgroundColor: Colors.white24),
              ),
              const SizedBox(height: 4),
              Text('${n.pts - n.debut} / ${n.fin - n.debut} points vers le niveau ${n.niveau + 1}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
          ),
          if (onTap != null) const Icon(Icons.chevron_right, color: Colors.white),
        ]),
      ),
    );
  }
}
