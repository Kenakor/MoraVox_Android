import 'package:flutter_test/flutter_test.dart';
import 'package:moravox/phrases.dart';

void main() {
  test('découpe simple', () {
    expect(decouperPhrases('Bonjour. Comment ça va ? Très bien !'),
        ['Bonjour.', 'Comment ça va ?', 'Très bien !']);
  });
  test('abréviations et initiales', () {
    expect(decouperPhrases('M. Dupont est venu. J. Martin aussi, etc. Fin.'),
        ['M. Dupont est venu.', 'J. Martin aussi, etc. Fin.']);
  });
  test('guillemets et espaces', () {
    expect(decouperPhrases('Il dit : « Viens. » Puis\n il partit.'),
        ['Il dit : « Viens. »', 'Puis il partit.']);
  });
}
