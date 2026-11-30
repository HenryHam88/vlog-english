import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// Soft sage / warm neutrals, starting from 8FA68B, A3B1BD, D9CBB4.
/// Shapes are generously rounded: pills for actions, 24–28 for cards.
class AppColors {
  AppColors._();

  static const sage = Color(0xFF8FA68B);
  static const sageDeep = Color(0xFF5E7A5B);
  static const sageSoft = Color(0xFFB7C7B4);
  static const mist = Color(0xFFA3B1BD);
  static const mistDeep = Color(0xFF6E7D89);
  static const oat = Color(0xFFD9CBB4);
  static const oatDeep = Color(0xFFA89272);
  static const rose = Color(0xFFC98989);
  static const roseDeep = Color(0xFFA86A6A);

  static const lightBg = Color(0xFFF3F0EA);
  static const lightSurface = Color(0xFFFAF8F4);
  static const lightCard = Color(0xFFFFFDF9);
  static const lightText = Color(0xFF2F2D2A);
  static const lightSub = Color(0xFF7A756E);
  static const lightLine = Color(0xFFE4DFD6);
  static const lightSheet = Color(0xFFF7F4EE);

  static const darkBg = Color(0xFF1C1F1E);
  static const darkSurface = Color(0xFF252826);
  static const darkCard = Color(0xFF2C302E);
  static const darkText = Color(0xFFE8E3DB);
  static const darkSub = Color(0xFFA39E96);
  static const darkLine = Color(0xFF3E4441);
  static const darkSheet = Color(0xFF232624);
}

class AppRadii {
  AppRadii._();
  static const pill = 999.0;
  static const card = 24.0;
  static const cardLarge = 28.0;
  static const field = 20.0;
  static const sheet = 28.0;
  static const chip = 999.0;
  static const iconBtn = 999.0;
}

class AppTheme {
  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final bg = isDark ? AppColors.darkBg : AppColors.lightBg;
    final surface = isDark ? AppColors.darkSurface : AppColors.lightSurface;
    final card = isDark ? AppColors.darkCard : AppColors.lightCard;
    final text = isDark ? AppColors.darkText : AppColors.lightText;
    final sub = isDark ? AppColors.darkSub : AppColors.lightSub;
    final line = isDark ? AppColors.darkLine : AppColors.lightLine;
    final sheet = isDark ? AppColors.darkSheet : AppColors.lightSheet;
    final primary = isDark ? AppColors.sageSoft : AppColors.sageDeep;
    final onPrimary = isDark ? AppColors.darkBg : Colors.white;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: isDark ? const Color(0xFF3A4A39) : const Color(0xFFDCE6DA),
      onPrimaryContainer: text,
      secondary: isDark ? AppColors.mist : AppColors.mistDeep,
      onSecondary: onPrimary,
      secondaryContainer: isDark ? const Color(0xFF3A444C) : const Color(0xFFE3E8EC),
      onSecondaryContainer: text,
      tertiary: isDark ? AppColors.oat : AppColors.oatDeep,
      onTertiary: onPrimary,
      error: isDark ? const Color(0xFFE0A8A8) : AppColors.roseDeep,
      onError: onPrimary,
      errorContainer: isDark ? const Color(0xFF4A3333) : const Color(0xFFF3E0E0),
      onErrorContainer: text,
      surface: bg,
      onSurface: text,
      onSurfaceVariant: sub,
      surfaceContainerLowest: bg,
      surfaceContainerLow: surface,
      surfaceContainer: card,
      surfaceContainerHigh: isDark ? const Color(0xFF323634) : const Color(0xFFF4F0E8),
      surfaceContainerHighest: isDark ? const Color(0xFF3A3F3C) : const Color(0xFFEFEBE3),
      outline: line,
      outlineVariant: line,
      shadow: Colors.black.withValues(alpha: 0.18),
      scrim: Colors.black.withValues(alpha: 0.45),
      inverseSurface: text,
      onInverseSurface: bg,
      inversePrimary: AppColors.sage,
    );

    final textTheme = Typography.blackMountainView.apply(
      fontFamily: 'sans-serif',
      bodyColor: text,
      displayColor: text,
    ).copyWith(
      headlineLarge: TextStyle(
        fontSize: 32,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        color: text,
      ),
      headlineMedium: TextStyle(
        fontSize: 24,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: text,
      ),
      titleLarge: TextStyle(
        fontSize: 18,
        height: 1.3,
        fontWeight: FontWeight.w600,
        color: text,
      ),
      titleMedium: TextStyle(
        fontSize: 16,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: text,
      ),
      bodyLarge: TextStyle(fontSize: 16, height: 1.55, color: text),
      bodyMedium: TextStyle(fontSize: 14, height: 1.55, color: text),
      bodySmall: TextStyle(fontSize: 12.5, height: 1.45, color: sub),
      labelLarge: TextStyle(
        fontSize: 15,
        height: 1.2,
        fontWeight: FontWeight.w600,
        color: text,
      ),
    );

    final pill = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.pill),
    );
    final cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadii.card),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      textTheme: textTheme,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: bg,
        foregroundColor: text,
        centerTitle: true,
        titleTextStyle: textTheme.titleMedium?.copyWith(fontFamily: 'sans-serif'),
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light.copyWith(statusBarColor: Colors.transparent)
            : SystemUiOverlayStyle.dark.copyWith(statusBarColor: Colors.transparent),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: cardShape,
        surfaceTintColor: Colors.transparent,
      ),
      dividerTheme: DividerThemeData(color: line, space: 1, thickness: 1),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerHighest,
        selectedColor: scheme.primaryContainer,
        labelStyle: textTheme.bodySmall!.copyWith(color: text, fontWeight: FontWeight.w600),
        shape: const StadiumBorder(),
        side: BorderSide.none,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          shape: pill,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          textStyle: textTheme.labelLarge,
          backgroundColor: primary,
          foregroundColor: onPrimary,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shadowColor: Colors.transparent,
          shape: pill,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: pill,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          side: BorderSide(color: line),
          foregroundColor: text,
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: pill,
          minimumSize: const Size(40, 40),
          foregroundColor: primary,
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: const CircleBorder(),
          foregroundColor: text,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 0,
        highlightElevation: 0,
        shape: const CircleBorder(),
        backgroundColor: primary,
        foregroundColor: onPrimary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        hintStyle: textTheme.bodyMedium!.copyWith(color: sub),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.field),
          borderSide: BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.field),
          borderSide: BorderSide(color: line),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.field),
          borderSide: BorderSide(color: primary, width: 1.4),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadii.field),
          borderSide: BorderSide(color: scheme.error),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sheet,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadii.sheet)),
        ),
        showDragHandle: true,
        dragHandleColor: line,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: sheet,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.cardLarge),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF3A3F3C) : const Color(0xFF2F2D2A),
        contentTextStyle: const TextStyle(color: Colors.white, height: 1.35),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.field),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        elevation: 0,
        height: 72,
        indicatorColor: scheme.primaryContainer,
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith((s) {
          final selected = s.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? primary : sub,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((s) {
          final selected = s.contains(WidgetState.selected);
          return IconThemeData(color: selected ? primary : sub, size: 24);
        }),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        circularTrackColor: line,
        linearTrackColor: line,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onPrimary : sub,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? primary : line,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primary,
        inactiveTrackColor: line,
        thumbColor: primary,
        overlayColor: primary.withValues(alpha: 0.12),
        trackHeight: 8,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
        trackShape: const RoundedRectSliderTrackShape(),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: sub,
        textColor: text,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
    );
  }
}

