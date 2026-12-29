import 'package:material_ui/material_ui.dart';

/// One of the five accent palettes the app ships with. Every palette keeps the
/// same obsidian base so the UI stays cohesive; only the glow changes.
@immutable
class PrahaPalette {
  final String id;
  final String name;
  final Color accent;
  final Color accentAlt;
  final Color ink;
  final Color glow;

  const PrahaPalette({
    required this.id,
    required this.name,
    required this.accent,
    required this.accentAlt,
    required this.ink,
    required this.glow,
  });

  static const aurora = PrahaPalette(
    id: 'aurora',
    name: 'Aurora',
    accent: Color(0xFFCCFF63),
    accentAlt: Color(0xFF55E6C1),
    ink: Color(0xFF0B1405),
    glow: Color(0xFF8B5CF6),
  );

  static const gold = PrahaPalette(
    id: 'gold',
    name: 'Gold',
    accent: Color(0xFFFFD45C),
    accentAlt: Color(0xFFF5A524),
    ink: Color(0xFF1A1305),
    glow: Color(0xFFFF8A3D),
  );

  static const jade = PrahaPalette(
    id: 'jade',
    name: 'Jade',
    accent: Color(0xFF7BF08D),
    accentAlt: Color(0xFF2BD9A1),
    ink: Color(0xFF06190E),
    glow: Color(0xFF14B8A6),
  );

  static const rose = PrahaPalette(
    id: 'rose',
    name: 'Rose',
    accent: Color(0xFFFF8FA3),
    accentAlt: Color(0xFFF472B6),
    ink: Color(0xFF1E0A12),
    glow: Color(0xFFC084FC),
  );

  static const arctic = PrahaPalette(
    id: 'arctic',
    name: 'Arctic',
    accent: Color(0xFF9ACBFF),
    accentAlt: Color(0xFF7DD3FC),
    ink: Color(0xFF071626),
    glow: Color(0xFF818CF8),
  );

  static const List<PrahaPalette> all = [aurora, gold, jade, rose, arctic];

  static PrahaPalette byId(String id) =>
      all.firstWhere((p) => p.id == id, orElse: () => aurora);

  LinearGradient get gradient => LinearGradient(
        colors: [accent, accentAlt],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );
}

/// The runtime colour tokens every widget reads. Attached to [ThemeData] as a
/// [ThemeExtension] so switching palette never rebuilds a hard-coded colour.
@immutable
class PrahaColors extends ThemeExtension<PrahaColors> {
  final Color bg;
  final Color bgSoft;
  final Color surface;
  final Color surfaceHigh;
  final Color surfaceHigher;
  final Color line;
  final Color lineStrong;
  final Color text;
  final Color muted;
  final Color mutedDim;
  final Color accent;
  final Color accentAlt;
  final Color accentInk;
  final Color glow;
  final Color danger;
  final Color success;

  const PrahaColors({
    required this.bg,
    required this.bgSoft,
    required this.surface,
    required this.surfaceHigh,
    required this.surfaceHigher,
    required this.line,
    required this.lineStrong,
    required this.text,
    required this.muted,
    required this.mutedDim,
    required this.accent,
    required this.accentAlt,
    required this.accentInk,
    required this.glow,
    required this.danger,
    required this.success,
  });

  factory PrahaColors.fromPalette(PrahaPalette palette) => PrahaColors(
        bg: const Color(0xFF06070A),
        bgSoft: const Color(0xFF0B0D12),
        surface: const Color(0xFF10131A),
        surfaceHigh: const Color(0xFF161A23),
        surfaceHigher: const Color(0xFF1D2230),
        line: const Color(0x12FFFFFF),
        lineStrong: const Color(0x24FFFFFF),
        text: const Color(0xFFF7F8F5),
        muted: const Color(0xFF9BA1AE),
        mutedDim: const Color(0xFF6A7180),
        accent: palette.accent,
        accentAlt: palette.accentAlt,
        accentInk: palette.ink,
        glow: palette.glow,
        danger: const Color(0xFFFF6B78),
        success: const Color(0xFF5EE6A8),
      );

  LinearGradient get accentGradient => LinearGradient(
        colors: [accent, accentAlt],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      );

  @override
  PrahaColors copyWith({
    Color? bg,
    Color? bgSoft,
    Color? surface,
    Color? surfaceHigh,
    Color? surfaceHigher,
    Color? line,
    Color? lineStrong,
    Color? text,
    Color? muted,
    Color? mutedDim,
    Color? accent,
    Color? accentAlt,
    Color? accentInk,
    Color? glow,
    Color? danger,
    Color? success,
  }) {
    return PrahaColors(
      bg: bg ?? this.bg,
      bgSoft: bgSoft ?? this.bgSoft,
      surface: surface ?? this.surface,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      surfaceHigher: surfaceHigher ?? this.surfaceHigher,
      line: line ?? this.line,
      lineStrong: lineStrong ?? this.lineStrong,
      text: text ?? this.text,
      muted: muted ?? this.muted,
      mutedDim: mutedDim ?? this.mutedDim,
      accent: accent ?? this.accent,
      accentAlt: accentAlt ?? this.accentAlt,
      accentInk: accentInk ?? this.accentInk,
      glow: glow ?? this.glow,
      danger: danger ?? this.danger,
      success: success ?? this.success,
    );
  }

  @override
  PrahaColors lerp(ThemeExtension<PrahaColors>? other, double t) {
    if (other is! PrahaColors) return this;
    return PrahaColors(
      bg: Color.lerp(bg, other.bg, t)!,
      bgSoft: Color.lerp(bgSoft, other.bgSoft, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceHigh: Color.lerp(surfaceHigh, other.surfaceHigh, t)!,
      surfaceHigher: Color.lerp(surfaceHigher, other.surfaceHigher, t)!,
      line: Color.lerp(line, other.line, t)!,
      lineStrong: Color.lerp(lineStrong, other.lineStrong, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      mutedDim: Color.lerp(mutedDim, other.mutedDim, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentAlt: Color.lerp(accentAlt, other.accentAlt, t)!,
      accentInk: Color.lerp(accentInk, other.accentInk, t)!,
      glow: Color.lerp(glow, other.glow, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      success: Color.lerp(success, other.success, t)!,
    );
  }
}

/// `context.praha` / `context.texts` shorthand so screens stay readable.
extension PrahaContext on BuildContext {
  PrahaColors get praha =>
      Theme.of(this).extension<PrahaColors>() ?? PrahaColors.fromPalette(PrahaPalette.aurora);

  TextTheme get texts => Theme.of(this).textTheme;

  bool get reduceMotion =>
      (MediaQuery.maybeOf(this)?.disableAnimations ?? false) || PrahaMotion.reduceMotion;
}

/// Global switch flipped by the Settings screen (and mirrored from the system
/// accessibility setting through [MediaQuery.disableAnimations]).
class PrahaMotion {
  static bool reduceMotion = false;
}

class PrahaTheme {
  static ThemeData build(PrahaPalette palette) {
    final colors = PrahaColors.fromPalette(palette);
    final text = TextTheme(
      displayLarge: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 36,
        height: 1.05,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.1,
        color: colors.text,
      ),
      displayMedium: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 30,
        height: 1.08,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
        color: colors.text,
      ),
      headlineMedium: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 24,
        height: 1.15,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
        color: colors.text,
      ),
      headlineSmall: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 20,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: colors.text,
      ),
      titleLarge: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 18,
        height: 1.25,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: colors.text,
      ),
      titleMedium: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: colors.text,
      ),
      titleSmall: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 13,
        height: 1.3,
        fontWeight: FontWeight.w700,
        color: colors.text,
      ),
      bodyLarge: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 15,
        height: 1.5,
        fontWeight: FontWeight.w500,
        color: colors.text,
      ),
      bodyMedium: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 13.5,
        height: 1.5,
        fontWeight: FontWeight.w500,
        color: colors.muted,
      ),
      bodySmall: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 12,
        height: 1.4,
        fontWeight: FontWeight.w500,
        color: colors.muted,
      ),
      labelLarge: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 13.5,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.1,
        color: colors.text,
      ),
      labelMedium: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 11.5,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
        color: colors.muted,
      ),
      labelSmall: TextStyle(
        fontFamily: 'Manrope',
        fontSize: 10,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.4,
        color: colors.muted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: 'Manrope',
      scaffoldBackgroundColor: colors.bg,
      canvasColor: colors.bg,
      colorScheme: ColorScheme.dark(
        primary: colors.accent,
        onPrimary: colors.accentInk,
        secondary: colors.accentAlt,
        onSecondary: colors.accentInk,
        surface: colors.surface,
        onSurface: colors.text,
        error: colors.danger,
        onError: Colors.white,
      ),
      extensions: <ThemeExtension<dynamic>>[colors],
      textTheme: text,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.white.withValues(alpha: 0.03),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.surfaceHigher,
        contentTextStyle: text.bodyMedium?.copyWith(color: colors.text),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.lineStrong),
        ),
      ),
      dividerColor: colors.line,
      iconTheme: IconThemeData(color: colors.text, size: 22),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: colors.surfaceHigher,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: colors.lineStrong),
        ),
        textStyle: text.bodySmall?.copyWith(color: colors.text),
      ),
    );
  }
}

/// Layout rhythm shared by every screen.
class PrahaSpace {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 14;
  static const double lg = 20;
  static const double xl = 28;
  static const double xxl = 40;
  static const double pageH = 20;
  static const double navBarHeight = 104;
}
