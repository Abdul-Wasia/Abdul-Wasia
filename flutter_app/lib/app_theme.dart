import 'package:flutter/material.dart';

abstract final class SchoolColors {
  static const navy = Color(0xFF1E3A5F);
  static const primary = Color(0xFF2563EB);
  static const primaryDark = Color(0xFF1D4ED8);
  static const success = Color(0xFF16A34A);
  static const warning = Color(0xFFD97706);
  static const danger = Color(0xFFDC2626);
  static const info = Color(0xFF0891B2);
  static const background = Color(0xFFF1F5F9);
  static const text = Color(0xFF1E293B);
  static const muted = Color(0xFF64748B);
  static const border = Color(0xFFE2E8F0);
}

ThemeData schoolTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: SchoolColors.primary,
    primary: SchoolColors.primary,
    secondary: SchoolColors.success,
    error: SchoolColors.danger,
    surface: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: SchoolColors.background,
    fontFamily: 'Roboto',
    appBarTheme: const AppBarTheme(
      backgroundColor: SchoolColors.background,
      foregroundColor: SchoolColors.text,
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: SchoolColors.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
      labelStyle: const TextStyle(color: SchoolColors.muted),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: SchoolColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: SchoolColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: const BorderSide(color: SchoolColors.primary, width: 1.6),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: SchoolColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(50),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ),
    dividerTheme: const DividerThemeData(color: SchoolColors.border),
  );
}

class SchoolLogo extends StatelessWidget {
  const SchoolLogo({super.key, this.size = 46, this.dark = false});

  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: dark ? Colors.white : SchoolColors.primary,
      borderRadius: BorderRadius.circular(size * .25),
      boxShadow: dark
          ? null
          : [
              BoxShadow(
                color: SchoolColors.primary.withValues(alpha: .28),
                blurRadius: 16,
                offset: const Offset(0, 7),
              ),
            ],
    ),
    child: Icon(
      Icons.account_balance_rounded,
      size: size * .58,
      color: dark ? SchoolColors.primary : Colors.white,
    ),
  );
}
