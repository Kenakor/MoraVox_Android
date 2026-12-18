import 'package:material_ui/material_ui.dart';

const violet = Color(0xFF8B5CF6);

/// Palette de l'appli : change avec le thème clair ou sombre.
class P {
  static bool clair = false;

  static Color get fond => clair ? const Color(0xFFF1F4F9) : const Color(0xFF0F0B1E);
  static Color get carte => clair ? Colors.white : const Color(0xFF1C1633);
  static Color get cyan => clair ? const Color(0xFF1E7FD8) : const Color(0xFF22D3EE);
  static Color get vert => clair ? const Color(0xFF1B9E5A) : Colors.greenAccent;
  static Color get bord => clair ? const Color(0xFFE3E8F0) : Colors.white10;
  static Color get ombre => clair ? const Color(0x1A1B2A4A) : Colors.black54;

  static Color _t(int a) => clair
      ? Color.fromARGB((a * 255 / 100).round(), 0x16, 0x1B, 0x2E)
      : Color.fromARGB((a * 255 / 100).round(), 255, 255, 255);
  static Color get t => _t(100);
  static Color get t70 => _t(clair ? 78 : 70);
  static Color get t60 => _t(clair ? 66 : 60);
  static Color get t54 => _t(clair ? 60 : 54);
  static Color get t38 => _t(clair ? 45 : 38);
  static Color get t30 => _t(clair ? 38 : 30);
  static Color get t24 => _t(clair ? 25 : 24);
  static Color get t12 => _t(clair ? 10 : 12);
  static Color get t10 => _t(clair ? 7 : 10);
}

ThemeData themeMoraVox(bool clair) {
  P.clair = clair;
  final b = clair ? Brightness.light : Brightness.dark;
  return ThemeData(
    brightness: b,
    scaffoldBackgroundColor: P.fond,
    appBarTheme: AppBarTheme(backgroundColor: P.fond, foregroundColor: P.t),
    cardColor: P.carte,
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: P.carte,
      indicatorColor: violet.withValues(alpha: clair ? 0.18 : 0.4),
    ),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: P.carte),
    dialogTheme: DialogThemeData(backgroundColor: P.carte),
    colorScheme: ColorScheme.fromSeed(
      seedColor: violet,
      brightness: b,
      primary: violet,
      secondary: P.cyan,
      surface: P.carte,
    ),
  );
}
