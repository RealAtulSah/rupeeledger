import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rupeeledger/core/utils/currency_formatter.dart';

void main() {
  group('CurrencyFormatter.formatPaise', () {
    test('formats Indian numbering system with ₹ and two decimals', () {
      expect(CurrencyFormatter.formatPaise(0), '₹0.00');
      expect(CurrencyFormatter.formatPaise(50), '₹0.50');
      expect(CurrencyFormatter.formatPaise(99900), '₹999.00');
      expect(CurrencyFormatter.formatPaise(100000), '₹1,000.00');
      expect(CurrencyFormatter.formatPaise(12500000), '₹1,25,000.00');
      expect(CurrencyFormatter.formatPaise(123456789), '₹12,34,567.89');
      expect(CurrencyFormatter.formatPaise(1000000000), '₹1,00,00,000.00');
    });

    test('formats negative values with leading minus before ₹', () {
      expect(CurrencyFormatter.formatPaise(-100), '-₹1.00');
      expect(CurrencyFormatter.formatPaise(-12500050), '-₹1,25,000.50');
    });

    test('supports showSign for positive, zero, and negative amounts', () {
      expect(
        CurrencyFormatter.formatPaise(50000, showSign: true),
        '+₹500.00',
      );
      expect(
        CurrencyFormatter.formatPaise(0, showSign: true),
        '₹0.00',
      );
      expect(
        CurrencyFormatter.formatPaise(-50000, showSign: true),
        '-₹500.00',
      );
    });

    test('supports whole-rupee formatting when showDecimals is false', () {
      expect(
        CurrencyFormatter.formatPaise(12500000, showDecimals: false),
        '₹1,25,000',
      );
      expect(
        CurrencyFormatter.formatPaise(1299, showDecimals: false),
        '₹13',
      );
      expect(
        CurrencyFormatter.formatPaise(1249, showDecimals: false),
        '₹12',
      );
    });
  });

  group('CurrencyFormatter.parseRupeesToPaise', () {
    test('parses formatted INR strings and rounds sub-paise accurately', () {
      expect(CurrencyFormatter.parseRupeesToPaise('₹1,25,000.00'), 12500000);
      expect(CurrencyFormatter.parseRupeesToPaise('1,250.50'), 125050);
      expect(CurrencyFormatter.parseRupeesToPaise('0.5'), 50);
      expect(CurrencyFormatter.parseRupeesToPaise('19.999'), 2000);
      expect(CurrencyFormatter.parseRupeesToPaise('10.004'), 1000);
      expect(CurrencyFormatter.parseRupeesToPaise('10.006'), 1001);
    });

    test('returns null for empty or invalid input', () {
      expect(CurrencyFormatter.parseRupeesToPaise(''), isNull);
      expect(CurrencyFormatter.parseRupeesToPaise('₹  '), isNull);
      expect(CurrencyFormatter.parseRupeesToPaise('abc'), isNull);
    });
  });

  group('CurrencyFormatter.formatCompactPaise', () {
    test('formats K, L, and Cr Indian compact notation', () {
      expect(CurrencyFormatter.formatCompactPaise(50000), '₹500');
      expect(CurrencyFormatter.formatCompactPaise(100000), '₹1K');
      expect(CurrencyFormatter.formatCompactPaise(150000), '₹1.5K');
      expect(CurrencyFormatter.formatCompactPaise(10000000), '₹1L');
      expect(CurrencyFormatter.formatCompactPaise(12500000), '₹1.25L');
      expect(CurrencyFormatter.formatCompactPaise(1000000000), '₹1Cr');
      expect(CurrencyFormatter.formatCompactPaise(2750000000), '₹2.75Cr');
    });

    test('handles negative values and showSign in compact mode', () {
      expect(CurrencyFormatter.formatCompactPaise(-25000000), '-₹2.5L');
      expect(
        CurrencyFormatter.formatCompactPaise(50000000, showSign: true),
        '+₹5L',
      );
      expect(
        CurrencyFormatter.formatCompactPaise(0, showSign: true),
        '₹0',
      );
    });
  });

  group('CurrencyFormatter.tabularFigures', () {
    test('attaches FontFeature.tabularFigures without duplicating', () {
      final styled = CurrencyFormatter.tabularFigures(const TextStyle(fontSize: 16));
      expect(styled.fontFeatures, contains(const FontFeature.tabularFigures()));

      final twice = CurrencyFormatter.tabularFigures(styled);
      expect(
        twice.fontFeatures!
            .where((f) => f == const FontFeature.tabularFigures())
            .length,
        1,
      );
    });
  });
}
