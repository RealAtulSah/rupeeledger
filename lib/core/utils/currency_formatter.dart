import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Indian Rupee (`₹`) formatting utilities using `en_IN` numbering and integer paise.
class CurrencyFormatter {
  CurrencyFormatter._();

  static final NumberFormat _inrWithDecimals = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 2,
  );

  static final NumberFormat _inrWhole = NumberFormat.currency(
    locale: 'en_IN',
    symbol: '₹',
    decimalDigits: 0,
  );

  /// Formats [amountPaise] using `en_IN` grouping (e.g. `₹1,25,000.00`).
  static String formatPaise(
    int amountPaise, {
    bool showSign = false,
    bool showDecimals = true,
  }) {
    final isNegative = amountPaise < 0;
    final absRupees = amountPaise.abs() / 100.0;
    final formatter = showDecimals ? _inrWithDecimals : _inrWhole;
    final formatted = formatter.format(absRupees);
    if (isNegative) return '-$formatted';
    if (showSign && amountPaise > 0) return '+$formatted';
    return formatted;
  }

  /// Formats [amountPaise] compactly using Indian scale (`K`, `L`, `Cr`).
  static String formatCompactPaise(
    int amountPaise, {
    bool showSign = false,
  }) {
    final isNegative = amountPaise < 0;
    final rupees = amountPaise.abs() / 100.0;

    String body;
    if (rupees >= 10000000) {
      body = '₹${_trimTrailingZeros((rupees / 10000000).toStringAsFixed(2))}Cr';
    } else if (rupees >= 100000) {
      body = '₹${_trimTrailingZeros((rupees / 100000).toStringAsFixed(2))}L';
    } else if (rupees >= 1000) {
      body = '₹${_trimTrailingZeros((rupees / 1000).toStringAsFixed(1))}K';
    } else {
      body = _inrWhole.format(rupees);
    }

    if (isNegative) return '-$body';
    if (showSign && amountPaise > 0) return '+$body';
    return body;
  }

  /// Parses a rupee string (e.g. `"1,250.50"`) into integer paise.
  static int? parseRupeesToPaise(String raw) {
    final cleaned = raw.replaceAll('₹', '').replaceAll(',', '').trim();
    if (cleaned.isEmpty) return null;
    final parsed = double.tryParse(cleaned);
    if (parsed == null) return null;
    return (parsed * 100).round();
  }

  /// Applies `FontFeature.tabularFigures()` so monetary columns align cleanly.
  static TextStyle tabularFigures([TextStyle? base]) {
    final style = base ?? const TextStyle();
    final existing = style.fontFeatures ?? const <FontFeature>[];
    if (existing.contains(FontFeature.tabularFigures())) {
      return style;
    }
    return style.copyWith(
      fontFeatures: <FontFeature>[...existing, FontFeature.tabularFigures()],
    );
  }

  static String _trimTrailingZeros(String value) {
    if (!value.contains('.')) return value;
    return value.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}
