import 'package:flutter/material.dart';
import 'package:rupeeledger/core/theme/rupee_colors.dart';

enum SemanticTone {
  income,
  expense,
  transfer,
  warning,
  neutral,
}

/// Flat muted pill badge for transaction types, budget alerts, and statuses.
class SemanticBadge extends StatelessWidget {
  const SemanticBadge({
    super.key,
    required this.label,
    this.tone = SemanticTone.neutral,
    this.icon,
    this.compact = false,
  });

  final String label;
  final SemanticTone tone;
  final IconData? icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.rupeeColors;
    final (fg, bg) = _resolveColors(colors, tone);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: compact ? 12 : 14, color: fg),
            SizedBox(width: compact ? 4 : 5),
          ],
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: compact ? 11 : 12,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  (Color, Color) _resolveColors(RupeeColors colors, SemanticTone tone) {
    switch (tone) {
      case SemanticTone.income:
        return (colors.income, colors.incomeBg);
      case SemanticTone.expense:
        return (colors.expense, colors.expenseBg);
      case SemanticTone.transfer:
        return (colors.transfer, colors.transferBg);
      case SemanticTone.warning:
        return (colors.warning, colors.warningBg);
      case SemanticTone.neutral:
        return (colors.textSecondary, colors.background);
    }
  }
}
