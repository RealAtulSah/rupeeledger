import 'package:flutter/foundation.dart';

/// Structured transaction fields extracted locally from a receipt image via OCR.
@immutable
class ReceiptOcrResult {
  const ReceiptOcrResult({
    required this.rawText,
    this.amountPaise,
    this.merchant,
    this.occurredAt,
    this.suggestedCategoryId,
  });

  final String rawText;
  final int? amountPaise;
  final String? merchant;
  final DateTime? occurredAt;
  final String? suggestedCategoryId;
}

/// Pure-Dart, 100% on-device heuristic parser for Indian receipts, bills,
/// and POS slips.
class ReceiptOcrParser {
  ReceiptOcrParser._();

  static final RegExp _lineSplitPattern = RegExp(r'\r?\n');

  static final RegExp _tier1TotalPattern = RegExp(
    r'\b(grand\s*total|net\s*payable|net\s*amount|net\s*amt|total\s*payable|amount\s*payable|amount\s*paid|amt\s*paid|total\s*paid|bill\s*total|final\s*total|total\s*amount|net\s*total|invoice\s*total)\b',
    caseSensitive: false,
  );

  static final RegExp _tier2TotalPattern = RegExp(
    r'\btotal\b',
    caseSensitive: false,
  );

  static final RegExp _tier3PayablePattern = RegExp(
    r'\b(payable|to\s*pay|paid|bill\s*amt|bill\s*amount|total\s*due|amount\s*due)\b',
    caseSensitive: false,
  );

  static final RegExp _excludedTotalContextPattern = RegExp(
    r'\b(sub[\s-]*total|item\s*total|total\s*qty|total\s*quantity|total\s*items?|total\s*units?|total\s*savings?|total\s*discount|you\s*saved|savings|cgst|sgst|igst|utgst|gst\b|gstin|vat|cess|tax\b|round\s*off|rounding|change\s*due|cash\s*tendered)\b',
    caseSensitive: false,
  );

  static final RegExp _nonMonetaryLinePattern = RegExp(
    r'\b(gstin|gst\s*no|tin\b|fssai|cin\b|pan\b|hsn\b|sac\b|phone|ph\.?|mob(?:ile)?|tel(?:ephone)?|fax|inv(?:oice)?\s*no|bill\s*no|receipt\s*no|order\s*(?:no|id)|ref(?:erence)?\s*no|txn\s*(?:no|id)|utr|rrn|auth\s*code|batch\s*no|terminal\s*id|mid\b|tid\b|pin\s*code|pincode)\b',
    caseSensitive: false,
  );

  static final RegExp _currencyAmountPattern = RegExp(
    r'(?:₹|rs\.?|inr)\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _genericDecimalAmountPattern = RegExp(
    r'(?<![\d./-])([0-9]{1,3}(?:,[0-9]{2,3})*\.[0-9]{1,2}|[0-9]+\.[0-9]{1,2})(?!\s*%)(?![\d./-])',
  );

  static final RegExp _genericIntegerAmountPattern = RegExp(
    r'(?<![\d./-])([0-9]{1,3}(?:,[0-9]{2,3})+|[0-9]{2,6})(?:\s*/-)?(?!\s*%)(?![\d./-])',
  );

  static final RegExp _headerNoisePattern = RegExp(
    r'\b(tax\s*invoice|retail\s*invoice|proforma\s*invoice|cash\s*memo|credit\s*memo|bill\s*of\s*supply|receipt|estimate|quotation|order\s*summary|duplicate\s*copy|customer\s*copy|merchant\s*copy|welcome|thank\s*you|thanks\s*for|visit\s*again|have\s*a\s*nice\s*day|gstin|gst\s*no|tin\b|fssai|cin\b|pan\b|phone|ph\.?|mob(?:ile)?|tel|fax|email|e-mail|www\.|http|date|time|bill\s*no|inv(?:oice)?\s*no|order\s*no|table\s*no|token\s*no|cashier|server|pos\b|qty|quantity|item|description|particulars|rate|price|mrp|amt|amount|sr\.?\s*no|s\.?\s*no|hsn)\b',
    caseSensitive: false,
  );

  static final RegExp _addressNoisePattern = RegExp(
    r'\b(road|rd\.?|street|st\.?|lane|marg|nagar|colony|sector|phase|block|floor|flr|shop\s*no|plot\s*no|building|bldg|tower|plaza|complex|near|opp\.?|opposite|behind|beside|pin\s*code|pincode|india|karnataka|maharashtra|delhi|telangana|tamil\s*nadu|gujarat|west\s*bengal|uttar\s*pradesh|kerala|rajasthan|haryana|punjab|bengaluru|bangalore|mumbai|new\s*delhi|hyderabad|chennai|pune|kolkata|ahmedabad|gurugram|gurgaon|noida|jaipur|kochi)\b',
    caseSensitive: false,
  );

  static final RegExp _dateHintPattern = RegExp(
    r'\b(date|dated|dt|bill\s*dt|inv\s*dt|time)\b',
    caseSensitive: false,
  );

  static final RegExp _isoDatePattern = RegExp(
    r'\b(20[0-3][0-9])[-/.](0?[1-9]|1[0-2])[-/.](0?[1-9]|[12][0-9]|3[01])\b',
  );

  static final RegExp _dmyNumericDatePattern = RegExp(
    r'\b(0?[1-9]|[12][0-9]|3[01])[-/.](0?[1-9]|1[0-2])[-/.]((?:20)?[0-9]{2})\b',
  );

  static final RegExp _dmyMonthNamePattern = RegExp(
    r'\b(0?[1-9]|[12][0-9]|3[01])[\s,-]+(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*[\s,-]+((?:20)?[0-9]{2})\b',
    caseSensitive: false,
  );

  static final RegExp _mdyMonthNamePattern = RegExp(
    r'\b(jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)[a-z]*[\s.]+(0?[1-9]|[12][0-9]|3[01])[\s,]+(20[0-9]{2})\b',
    caseSensitive: false,
  );

  static const Map<String, int> _monthMap = <String, int>{
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'sept': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };

  static const List<({List<String> keywords, String categoryId})>
      _categoryKeywordRules = [
    (
      keywords: [
        'swiggy',
        'zomato',
        'dominos',
        'domino',
        'pizza hut',
        'mcdonald',
        'burger king',
        'kfc',
        'starbucks',
        'cafe coffee day',
        'ccd',
        'third wave',
        'blue tokai',
        'chai point',
        'haldiram',
        'bikanervala',
        'saravana bhavan',
        'barbeque nation',
        'restaurant',
        'cafe',
        'bistro',
        'bakery',
        'sweets',
        'mithai',
        'biryani',
        'pizza',
        'burger',
        'dosa',
        'idli',
        'dhaba',
        'kitchen',
        'canteen',
        'tiffin',
        'dining',
        'food court',
        'chai',
        'coffee',
      ],
      categoryId: 'cat_exp_food',
    ),
    (
      keywords: [
        'blinkit',
        'zepto',
        'instamart',
        'bigbasket',
        'big basket',
        'dmart',
        'd-mart',
        'jiomart',
        'reliance smart',
        'reliance fresh',
        'more supermarket',
        'spencer',
        'star bazaar',
        'nature\'s basket',
        'ratnadeep',
        'heritage fresh',
        'nilgiris',
        'kirana',
        'supermarket',
        'super market',
        'hypermarket',
        'grocery',
        'groceries',
        'provisions',
        'vegetables',
        'fruits',
        'dairy',
        'milk',
      ],
      categoryId: 'cat_exp_groceries',
    ),
    (
      keywords: [
        'uber',
        'ola',
        'rapido',
        'namma yatri',
        'irctc',
        'metro',
        'bmrc',
        'dmrc',
        'petrol',
        'diesel',
        'fuel',
        'cng',
        'hpcl',
        'bpcl',
        'iocl',
        'indian oil',
        'bharat petroleum',
        'hindustan petroleum',
        'shell',
        'nayara',
        'fastag',
        'toll',
        'parking',
        'indigo',
        'air india',
        'vistara',
        'akasa',
        'spicejet',
        'redbus',
        'makemytrip',
        'cab',
        'taxi',
        'railway',
      ],
      categoryId: 'cat_exp_transport',
    ),
    (
      keywords: [
        'jio',
        'airtel',
        'vodafone',
        'bsnl',
        'electricity',
        'bescom',
        'tatapower',
        'tata power',
        'adani electricity',
        'mahavitaran',
        'msedcl',
        'torrent power',
        'indane',
        'bharatgas',
        'hp gas',
        'mahanagar gas',
        'igl',
        'water bill',
        'broadband',
        'act fibernet',
        'recharge',
        'dth',
        'tata play',
        'billdesk',
        'postpaid',
        'prepaid',
        'utility bill',
      ],
      categoryId: 'cat_exp_bills',
    ),
    (
      keywords: [
        'amazon',
        'flipkart',
        'myntra',
        'ajio',
        'nykaa',
        'meesho',
        'tatacliq',
        'croma',
        'reliance digital',
        'vijay sales',
        'decathlon',
        'zara',
        'h&m',
        'westside',
        'pantaloons',
        'trends',
        'shoppers stop',
        'lifestyle',
        'ikea',
        'bata',
        'metro shoes',
        'lenskart',
        'titan',
        'fabindia',
        'uniqlo',
        'apparel',
        'garments',
        'electronics',
        'footwear',
      ],
      categoryId: 'cat_exp_shopping',
    ),
    (
      keywords: [
        'apollo',
        'pharmeasy',
        '1mg',
        'tata 1mg',
        'netmeds',
        'medplus',
        'wellness forever',
        'practo',
        'hospital',
        'clinic',
        'pharmacy',
        'medical',
        'chemist',
        'druggist',
        'diagnostics',
        'pathology',
        'lal path',
        'dr lal',
        'thyrocare',
        'metropolis',
        'dental',
        'doctor',
        'consultation',
        'lab test',
        'tablet',
        'capsule',
        'syrup',
      ],
      categoryId: 'cat_exp_health',
    ),
    (
      keywords: [
        'netflix',
        'spotify',
        'hotstar',
        'prime video',
        'youtube',
        'bookmyshow',
        'pvr',
        'inox',
        'cinepolis',
        'multiplex',
        'cinema',
        'movie',
        'theatre',
        'sony liv',
        'zee5',
        'steam',
        'playstation',
        'gaming',
        'amusement',
        'arcade',
      ],
      categoryId: 'cat_exp_entertainment',
    ),
    (
      keywords: [
        'udemy',
        'coursera',
        'byju',
        'unacademy',
        'school',
        'college',
        'university',
        'tuition',
        'coaching',
        'institute',
        'books',
        'book store',
        'crossword',
        'sapna book',
        'stationery',
        'exam fee',
        'academy',
      ],
      categoryId: 'cat_exp_education',
    ),
  ];

  /// Extracts total amount (in paise), merchant, date, and suggested category
  /// from [rawText] recognized on-device.
  static ReceiptOcrResult parse(String rawText) {
    final lines = rawText
        .split(_lineSplitPattern)
        .map((l) => l.trim().replaceAll(RegExp(r'\s+'), ' '))
        .where((l) => l.isNotEmpty)
        .toList(growable: false);

    if (lines.isEmpty) {
      return ReceiptOcrResult(rawText: rawText);
    }

    final amountPaise = _extractTotalPaise(lines);
    final merchant = _extractMerchant(lines);
    final occurredAt = _extractDate(lines);
    final suggestedCategoryId = _suggestCategoryId(
      merchant: merchant,
      rawText: rawText,
    );

    return ReceiptOcrResult(
      rawText: rawText,
      amountPaise: amountPaise,
      merchant: merchant,
      occurredAt: occurredAt,
      suggestedCategoryId: suggestedCategoryId,
    );
  }

  static int? _extractTotalPaise(List<String> lines) {
    final candidates = <({int tier, int lineIndex, int paise})>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (_nonMonetaryLinePattern.hasMatch(line) &&
          !_tier1TotalPattern.hasMatch(line)) {
        continue;
      }

      final isExcluded = _excludedTotalContextPattern.hasMatch(line);
      final isTier1 = _tier1TotalPattern.hasMatch(line) && !isExcluded;
      final isTier2 =
          !isTier1 && _tier2TotalPattern.hasMatch(line) && !isExcluded;
      final isTier3 =
          !isTier1 && !isTier2 && _tier3PayablePattern.hasMatch(line) && !isExcluded;

      if (isTier1 || isTier2 || isTier3) {
        final tier = isTier1 ? 1 : (isTier2 ? 2 : 3);
        var paise = _extractLastAmountFromLine(line, allowInteger: true);
        if (paise == null && i + 1 < lines.length) {
          final nextLine = lines[i + 1];
          if (!_nonMonetaryLinePattern.hasMatch(nextLine)) {
            paise = _extractLastAmountFromLine(nextLine, allowInteger: true);
          }
        }
        if (paise != null) {
          candidates.add((tier: tier, lineIndex: i, paise: paise));
        }
        continue;
      }

      if (isExcluded) continue;

      if (_currencyAmountPattern.hasMatch(line)) {
        final paise = _extractLastAmountFromLine(line, allowInteger: true);
        if (paise != null) {
          candidates.add((tier: 4, lineIndex: i, paise: paise));
        }
        continue;
      }

      // Skip date/time-only lines for generic decimal fallback.
      if (_looksLikeDateLine(line)) continue;

      final decimalPaise =
          _extractLastAmountFromLine(line, allowInteger: false);
      if (decimalPaise != null) {
        candidates.add((tier: 5, lineIndex: i, paise: decimalPaise));
      }
    }

    if (candidates.isEmpty) return null;

    var bestTier = candidates.first.tier;
    for (final c in candidates) {
      if (c.tier < bestTier) bestTier = c.tier;
    }

    final bestTierCandidates =
        candidates.where((c) => c.tier == bestTier).toList(growable: false);

    // For explicit total tiers (1..3), prefer the bottom-most match (Grand Total
    // typically appears after item/sub-total lines). For fallback tiers (4..5),
    // prefer the largest plausible amount.
    if (bestTier <= 3) {
      return bestTierCandidates.last.paise;
    }

    var maxPaise = bestTierCandidates.first.paise;
    for (final c in bestTierCandidates) {
      if (c.paise > maxPaise) maxPaise = c.paise;
    }
    return maxPaise;
  }

  static int? _extractLastAmountFromLine(
    String line, {
    required bool allowInteger,
  }) {
    final currencyMatches = _currencyAmountPattern.allMatches(line).toList();
    if (currencyMatches.isNotEmpty) {
      for (var idx = currencyMatches.length - 1; idx >= 0; idx--) {
        final paise = _parseAmountToPaise(currencyMatches[idx].group(1)!);
        if (paise != null) return paise;
      }
    }

    final decimalMatches = _genericDecimalAmountPattern.allMatches(line).toList();
    if (decimalMatches.isNotEmpty) {
      for (var idx = decimalMatches.length - 1; idx >= 0; idx--) {
        final paise = _parseAmountToPaise(decimalMatches[idx].group(1)!);
        if (paise != null) return paise;
      }
    }

    if (allowInteger) {
      final intMatches = _genericIntegerAmountPattern.allMatches(line).toList();
      if (intMatches.isNotEmpty) {
        for (var idx = intMatches.length - 1; idx >= 0; idx--) {
          final raw = intMatches[idx].group(1)!;
          final digitsOnly = raw.replaceAll(',', '');
          // Avoid picking 4-digit years (e.g. 2024/2025/2026) or 6+ digit IDs
          // unless separated by commas.
          if (!raw.contains(',') && digitsOnly.length >= 6) continue;
          final asInt = int.tryParse(digitsOnly);
          if (!raw.contains(',') &&
              asInt != null &&
              asInt >= 2015 &&
              asInt <= 2035) {
            continue;
          }
          final paise = _parseAmountToPaise(raw);
          if (paise != null) return paise;
        }
      }
    }

    return null;
  }

  static int? _parseAmountToPaise(String raw) {
    final cleaned = raw.replaceAll(',', '').trim();
    if (cleaned.isEmpty) return null;
    final parts = cleaned.split('.');
    if (parts.length > 2) return null;

    final rupees = int.tryParse(parts[0]);
    if (rupees == null || rupees < 0 || rupees > 10000000) return null;

    var paise = 0;
    if (parts.length == 2 && parts[1].isNotEmpty) {
      final frac = parts[1].padRight(2, '0').substring(0, 2);
      final parsedFrac = int.tryParse(frac);
      if (parsedFrac == null) return null;
      paise = parsedFrac;
    }

    final total = (rupees * 100) + paise;
    return total > 0 ? total : null;
  }

  static bool _looksLikeDateLine(String line) {
    return _isoDatePattern.hasMatch(line) ||
        _dmyNumericDatePattern.hasMatch(line) ||
        _dmyMonthNamePattern.hasMatch(line);
  }

  static String? _extractMerchant(List<String> lines) {
    final limit = lines.length < 10 ? lines.length : 10;

    for (var i = 0; i < limit; i++) {
      final line = lines[i];
      if (_isSkippableHeaderLine(line)) continue;

      final cleaned = line
          .replaceAll(RegExp(r'^[^a-zA-Z0-9]+|[^a-zA-Z0-9)&.]+$'), '')
          .trim();
      if (cleaned.length < 3) continue;

      return cleaned.length > 50 ? cleaned.substring(0, 50).trim() : cleaned;
    }
    return null;
  }

  static bool _isSkippableHeaderLine(String line) {
    if (_headerNoisePattern.hasMatch(line)) return true;
    if (_addressNoisePattern.hasMatch(line)) return true;
    if (_looksLikeDateLine(line)) return true;
    if (_currencyAmountPattern.hasMatch(line)) return true;

    // Skip separator lines (---, ===, ***) or lines without enough letters.
    final letters = RegExp(r'[a-zA-Z]').allMatches(line).length;
    final digits = RegExp(r'[0-9]').allMatches(line).length;
    if (letters < 3) return true;
    if (digits > letters) return true;

    // Skip phone-like sequences (7+ consecutive digits).
    if (RegExp(r'\d{7,}').hasMatch(line.replaceAll(RegExp(r'[\s-]'), ''))) {
      return true;
    }

    return false;
  }

  static DateTime? _extractDate(List<String> lines) {
    DateTime? fallbackDate;

    for (final line in lines) {
      final parsed = _parseDateFromLine(line);
      if (parsed == null) continue;
      if (_dateHintPattern.hasMatch(line)) {
        return parsed;
      }
      fallbackDate ??= parsed;
    }
    return fallbackDate;
  }

  static DateTime? _parseDateFromLine(String line) {
    final isoMatch = _isoDatePattern.firstMatch(line);
    if (isoMatch != null) {
      final year = int.tryParse(isoMatch.group(1)!);
      final month = int.tryParse(isoMatch.group(2)!);
      final day = int.tryParse(isoMatch.group(3)!);
      final valid = _buildValidDate(year, month, day);
      if (valid != null) return valid;
    }

    final dmyMonthMatch = _dmyMonthNamePattern.firstMatch(line);
    if (dmyMonthMatch != null) {
      final day = int.tryParse(dmyMonthMatch.group(1)!);
      final monthKey = dmyMonthMatch.group(2)!.toLowerCase();
      final month = _monthMap[monthKey.length >= 4 && monthKey.startsWith('sept')
          ? 'sept'
          : monthKey.substring(0, 3)];
      final year = _normalizeYear(int.tryParse(dmyMonthMatch.group(3)!));
      final valid = _buildValidDate(year, month, day);
      if (valid != null) return valid;
    }

    final mdyMonthMatch = _mdyMonthNamePattern.firstMatch(line);
    if (mdyMonthMatch != null) {
      final monthKey = mdyMonthMatch.group(1)!.toLowerCase();
      final month = _monthMap[monthKey.length >= 4 && monthKey.startsWith('sept')
          ? 'sept'
          : monthKey.substring(0, 3)];
      final day = int.tryParse(mdyMonthMatch.group(2)!);
      final year = _normalizeYear(int.tryParse(mdyMonthMatch.group(3)!));
      final valid = _buildValidDate(year, month, day);
      if (valid != null) return valid;
    }

    final dmyNumericMatch = _dmyNumericDatePattern.firstMatch(line);
    if (dmyNumericMatch != null) {
      final day = int.tryParse(dmyNumericMatch.group(1)!);
      final month = int.tryParse(dmyNumericMatch.group(2)!);
      final year = _normalizeYear(int.tryParse(dmyNumericMatch.group(3)!));
      final valid = _buildValidDate(year, month, day);
      if (valid != null) return valid;
    }

    return null;
  }

  static int? _normalizeYear(int? rawYear) {
    if (rawYear == null) return null;
    if (rawYear < 100) return 2000 + rawYear;
    return rawYear;
  }

  static DateTime? _buildValidDate(int? year, int? month, int? day) {
    if (year == null || month == null || day == null) return null;
    final maxYear = DateTime.now().year + 1;
    if (year < 2000 || year > maxYear) return null;
    if (month < 1 || month > 12 || day < 1) return null;

    final daysInMonth = DateTime(year, month + 1, 0).day;
    if (day > daysInMonth) return null;

    return DateTime(year, month, day);
  }

  static String? _suggestCategoryId({
    required String? merchant,
    required String rawText,
  }) {
    final merchantLower = (merchant ?? '').toLowerCase();
    final fullLower = '$merchantLower ${rawText.toLowerCase()}';

    if (merchantLower.isNotEmpty) {
      for (final rule in _categoryKeywordRules) {
        for (final kw in rule.keywords) {
          if (merchantLower.contains(kw)) return rule.categoryId;
        }
      }
    }

    for (final rule in _categoryKeywordRules) {
      for (final kw in rule.keywords) {
        if (fullLower.contains(kw)) return rule.categoryId;
      }
    }

    return null;
  }
}
