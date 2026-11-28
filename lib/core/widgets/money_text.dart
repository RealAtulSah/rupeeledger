import 'package:flutter/material.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';
import 'package:rupeeledger/core/widgets/semantic_badge.dart';

/// Displays an integer paise amount formatted in `en_IN` INR (`₹`) with
/// mandatory `FontFeature.tabularFigures()` alignment.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.amountPaise, {
    super.key,
    this.style,
    this.tone,
    this.color,
    this.showSign = false,
    this.showDecimals = true,
    this.compact = false,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  final int amountPaise;
  final TextStyle? style;
  final SemanticTone? tone;
  final Color? color;
  final bool showSign;
  final bool showDecimals;
  final bool compact;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final resolvedColor = color ?? _toneColor(colors, tone) ?? colors.textPrimary;
    final baseStyle = (style ?? Theme.of(context).textTheme.bodyLarge)?.copyWith(
      color: resolvedColor,
    );

    final formatted = compact
        ? CurrencyFormatter.formatCompactPaise(amountPaise, showSign: showSign)
        : CurrencyFormatter.formatPaise(
            amountPaise,
            showSign: showSign,
            showDecimals: showDecimals,
          );

    return Text(
      formatted,
      style: CurrencyFormatter.tabularFigures(baseStyle),
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
    );
  }

  Color? _toneColor(RupeeColors colors, SemanticTone? tone) {
    switch (tone) {
      case SemanticTone.income:
        return colors.income;
      case SemanticTone.expense:
        return colors.expense;
      case SemanticTone.transfer:
        return colors.transfer;
      case SemanticTone.warning:
        return colors.warning;
      case SemanticTone.neutral:
        return colors.textSecondary;
      case null:
        return null;
    }
  }
}
