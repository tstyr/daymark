import 'package:flutter/material.dart';

extension TextLocale on BuildContext {
  bool get ja => Localizations.localeOf(this).languageCode == 'ja';
  String l(String japanese, String english) => ja ? japanese : english;
  Palette get colors => Theme.of(this).extension<Palette>()!;
}

class Palette extends ThemeExtension<Palette> {
  const Palette({
    required this.canvas,
    required this.surface,
    required this.sidebar,
    required this.ink,
    required this.muted,
    required this.line,
    required this.accent,
    required this.selection,
    required this.success,
    required this.warning,
    required this.danger,
  });

  final Color canvas,
      surface,
      sidebar,
      ink,
      muted,
      line,
      accent,
      selection,
      success,
      warning,
      danger;

  static Palette mode(
    bool dark,
    String accentName, {
    bool pureBlack = false,
    Color? systemAccent,
    Color? extensionAccent,
  }) {
    final accent =
        (accentName == 'device'
            ? systemAccent
            : accentName == 'plugin'
            ? extensionAccent
            : null) ??
        switch ((dark, accentName)) {
          (false, 'indigo') => const Color(0xff5557b6),
          (true, 'indigo') => const Color(0xffb2b4ff),
          (false, 'green') => const Color(0xff267353),
          (true, 'green') => const Color(0xff85cdb0),
          (false, 'gray') => const Color(0xff4b5567),
          (true, 'gray') => const Color(0xffcbd0db),
          (false, _) => const Color(0xff3163ce),
          (true, _) => const Color(0xff91b2ff),
        };
    final ink = dark ? const Color(0xfff2f3f6) : const Color(0xff17191e);
    final surface = dark ? const Color(0xff232529) : Colors.white;
    return Palette(
      canvas: pureBlack
          ? Colors.black
          : (dark ? const Color(0xff141518) : const Color(0xfff2f3f5)),
      surface: surface,
      sidebar: pureBlack
          ? Colors.black
          : (dark ? const Color(0xff1a1c20) : const Color(0xfff9fafc)),
      ink: ink,
      muted: dark ? const Color(0xffa1a5ad) : const Color(0xff666b75),
      line: dark ? const Color(0xff34373c) : const Color(0xffe7e9ed),
      accent: accent,
      selection: accentName == 'blue' || accentName.isEmpty
          ? (dark ? const Color(0xff293c61) : const Color(0xffe5edff))
          : Color.alphaBlend(
              accent.withValues(alpha: dark ? .23 : .13),
              surface,
            ),
      success: dark ? const Color(0xff89bea7) : const Color(0xff32775f),
      warning: dark ? const Color(0xffebbc83) : const Color(0xff8c591c),
      danger: dark ? const Color(0xffffadb7) : const Color(0xffaf4051),
    );
  }

  @override
  Palette copyWith() => this;

  @override
  Palette lerp(Palette? other, double t) {
    if (other == null) return this;
    Color blend(Color a, Color b) => Color.lerp(a, b, t)!;
    return Palette(
      canvas: blend(canvas, other.canvas),
      surface: blend(surface, other.surface),
      sidebar: blend(sidebar, other.sidebar),
      ink: blend(ink, other.ink),
      muted: blend(muted, other.muted),
      line: blend(line, other.line),
      accent: blend(accent, other.accent),
      selection: blend(selection, other.selection),
      success: blend(success, other.success),
      warning: blend(warning, other.warning),
      danger: blend(danger, other.danger),
    );
  }
}

ThemeData daymarkTheme(
  Brightness brightness,
  String accent, {
  bool pureBlack = false,
  bool android = false,
  Color? systemAccent,
  String? extensionAccent,
}) {
  final dark = brightness == Brightness.dark;
  final custom = extensionAccent == null
      ? null
      : Color(int.parse('ff${extensionAccent.substring(1)}', radix: 16));
  final hsl = custom == null ? null : HSLColor.fromColor(custom);
  final adjusted = hsl == null
      ? null
      : hsl
            .withLightness(
              hsl.lightness.clamp(dark ? .62 : .23, dark ? .82 : .37),
            )
            .toColor();
  final p = Palette.mode(
    dark,
    accent,
    pureBlack: dark && pureBlack,
    systemAccent: systemAccent,
    extensionAccent: adjusted,
  );
  final scheme =
      ColorScheme.fromSeed(
        seedColor: p.accent,
        brightness: brightness,
      ).copyWith(
        primary: p.accent,
        onPrimary:
            ThemeData.estimateBrightnessForColor(p.accent) == Brightness.light
            ? const Color(0xff17191e)
            : Colors.white,
        surface: p.surface,
        onSurface: p.ink,
        onSurfaceVariant: p.muted,
        outline: p.muted,
        outlineVariant: p.line,
        secondaryContainer: p.selection,
        onSecondaryContainer: p.accent,
        error: p.danger,
      );
  final base = ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    brightness: brightness,
    fontFamily: android ? null : 'Daymark Sans',
    fontFamilyFallback: const ['Meiryo', 'Noto Sans JP', 'Noto Sans CJK JP'],
  );
  return base.copyWith(
    scaffoldBackgroundColor: p.canvas,
    dividerColor: p.line,
    extensions: [p],
    textTheme: base.textTheme.apply(bodyColor: p.ink, displayColor: p.ink),
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 350),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.surface,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: p.line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        minimumSize: const Size(44, 44),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.ink,
        side: BorderSide(color: p.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
        minimumSize: const Size(44, 44),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.surface,
      indicatorColor: p.selection,
      height: 64,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
