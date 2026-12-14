import 'package:material_ui/material_ui.dart';

const violet = Color(0xFF8B5CF6);
const cyan = Color(0xFF22D3EE);
const fond = Color(0xFF0F0B1E);
const carte = Color(0xFF1C1633);

ThemeData themeMoraVox() => ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: fond,
      appBarTheme: const AppBarTheme(backgroundColor: fond),
      colorScheme: ColorScheme.fromSeed(
        seedColor: violet,
        brightness: Brightness.dark,
        primary: violet,
        secondary: cyan,
        surface: carte,
      ),
    );
