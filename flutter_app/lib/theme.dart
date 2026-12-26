import 'package:flutter/material.dart';
import 'config.dart';

class AppTheme {
  static ThemeData light() {
    final base = ThemeData(
      useMaterial3: true,
      scaffoldBackgroundColor: AppColors.bg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.brand,
        primary: AppColors.primary,
        secondary: AppColors.brand,
        surface: AppColors.surface,
      ),
      fontFamily: 'Roboto',
    );

    return base.copyWith(
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.surface,
        foregroundColor: AppColors.text,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.slate200,
          disabledForegroundColor: AppColors.slate600,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.primary,
          minimumSize: const Size.fromHeight(48),
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        hintStyle: const TextStyle(color: AppColors.slate500, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AppColors.brand, width: 1.6),
        ),
      ),
      dividerColor: AppColors.borderLight,
      // Every tappable control gets a >=48dp target, not just filled
      // buttons (text/icon buttons default to 40dp visually).
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        materialTapTargetSize: MaterialTapTargetSize.padded,
        labelStyle: const TextStyle(fontSize: 13, color: AppColors.text),
      ),
      listTileTheme: const ListTileThemeData(
        minTileHeight: 48,
        subtitleTextStyle: TextStyle(
          fontSize: 12,
          color: AppColors.slate600,
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// Common decorations reused across pages.
class UI {
  static BoxDecoration card({Color? color, Color? border}) => BoxDecoration(
    color: color ?? AppColors.surface,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: border ?? AppColors.borderLight),
    boxShadow: const [
      BoxShadow(color: Color(0x0A0F172A), blurRadius: 3, offset: Offset(0, 1)),
    ],
  );

  static const sectionTitle = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: AppColors.text,
  );

  static const label = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    // slate500, not textMuted/slate400 (#94A3B8 = 2.6:1 on white).
    color: AppColors.slate600,
    letterSpacing: 0.2,
  );

  // Corner-radius tokens: cards 16, controls (buttons/inputs) 12,
  // small badges/chips 8, pills fully round.
  static const double radiusCard = 16;
  static const double radiusControl = 12;
  static const double radiusSmall = 8;
  static const double radiusPill = 999;

  // Type scale (Burmese body copy stays at 12+ for readability).
  static const title = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w700,
    color: AppColors.text,
  );
  static const heading = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: AppColors.text,
  );
  static const body = TextStyle(fontSize: 14, color: AppColors.text);
  static const secondary = TextStyle(
    fontSize: 13,
    color: AppColors.slate600,
  );
  static const caption = TextStyle(fontSize: 12, color: AppColors.slate600);
  static const micro = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w600,
    color: AppColors.slate600,
  );
}
