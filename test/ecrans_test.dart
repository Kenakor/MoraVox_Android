import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moravox/donnees.dart';
import 'package:moravox/ecrans/trophees_ecran.dart';
import 'package:moravox/theme.dart';
import 'package:moravox/trophees.dart';

void main() {
  for (final clair in [false, true]) {
    testWidgets('écran des trophées sans débordement (clair: $clair)', (t) async {
      t.view.physicalSize = const Size(1080, 2340);
      t.view.devicePixelRatio = 3;
      final d = Donnees()
        ..ecoute = {Donnees.jour(DateTime.now()): 4000}
        ..exploits = {'nuit'};
      await t.pumpWidget(MaterialApp(theme: themeMoraVox(clair), home: EcranTrophees(donnees: d)));
      await t.pumpAndSettle();
      expect(find.textContaining('Niveau'), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }
  test('nombre de trophées et niveaux croissants', () {
    expect(nombreTotalTrophees, greaterThanOrEqualTo(60));
    for (var n = 1; n < 30; n++) {
      expect(seuilNiveau(n + 1), greaterThan(seuilNiveau(n)));
    }
  });
}
