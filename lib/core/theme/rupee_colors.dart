import 'package:flutter/material.dart';

/// Flat minimalist color tokens for RupeeLedger.
///
/// Strictly avoids gradients and heavy shadows across light and dark modes.
@immutable
class RupeeColors extends ThemeExtension<RupeeColors> {
  const RupeeColors({
    required this.background,
    required this.surface,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.income,
    required this.incomeBg,
    required this.expense,
    required this.expenseBg,
    required this.transfer,
    required this.transferBg,
    required this.warning,
    required this.warningBg,
  });

  final Color background;
  final Color surface;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color income;
  final Color incomeBg;
  final Color expense;
  final Color expenseBg;
  final Color transfer;
  final Color transferBg;
  final Color warning;
  final Color warningBg;

  static const RupeeColors light = RupeeColors(
    background: Color(0xFFFAFAFA),
    surface: Color(0xFFFFFFFF),
    border: Color(0xFFE5E7EB),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF6B7280),
    accent: Color(0xFF111827),
    income: Color(0xFF15803D),
    incomeBg: Color(0xFFDCFCE7),
    expense: Color(0xFFB91C1C),
    expenseBg: Color(0xFFFEE2E2),
    transfer: Color(0xFF1D4ED8),
    transferBg: Color(0xFFDBEAFE),
    warning: Color(0xFFB45309),
    warningBg: Color(0xFFFEF3C7),
  );

  static const RupeeColors dark = RupeeColors(
    background: Color(0xFF0E1013),
    surface: Color(0xFF171A1F),
    border: Color(0xFF262A31),
    textPrimary: Color(0xFFF3F4F6),
    textSecondary: Color(0xFF9CA3AF),
    accent: Color(0xFFF3F4F6),
    income: Color(0xFF15803D),
    incomeBg: Color(0xFF142E1F),
    expense: Color(0xFFB91C1C),
    expenseBg: Color(0xFF331717),
    transfer: Color(0xFF1D4ED8),
    transferBg: Color(0xFF17253B),
    warning: Color(0xFFB45309),
    warningBg: Color(0xFF332614),
  );

  /// Convenience accessor from [BuildContext].
  static RupeeColors of(BuildContext context) {
    final ext = Theme.of(context).extension<RupeeColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  RupeeColors copyWith({
    Color? background,
    Color? surface,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? income,
    Color? incomeBg,
    Color? expense,
    Color? expenseBg,
    Color? transfer,
    Color? transferBg,
    Color? warning,
    Color? warningBg,
  }) {
    return RupeeColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      income: income ?? this.income,
      incomeBg: incomeBg ?? this.incomeBg,
      expense: expense ?? this.expense,
      expenseBg: expenseBg ?? this.expenseBg,
      transfer: transfer ?? this.transfer,
      transferBg: transferBg ?? this.transferBg,
      warning: warning ?? this.warning,
      warningBg: warningBg ?? this.warningBg,
    );
  }

  @override
  RupeeColors lerp(ThemeExtension<RupeeColors>? other, double t) {
    if (other is! RupeeColors) return this;
    return RupeeColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      income: Color.lerp(income, other.income, t)!,
      incomeBg: Color.lerp(incomeBg, other.incomeBg, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      expenseBg: Color.lerp(expenseBg, other.expenseBg, t)!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      transferBg: Color.lerp(transferBg, other.transferBg, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningBg: Color.lerp(warningBg, other.warningBg, t)!,
    );
  }
}

extension RupeeColorsContext on BuildContext {
  RupeeColors get rupeeColors => RupeeColors.of(this);
}
