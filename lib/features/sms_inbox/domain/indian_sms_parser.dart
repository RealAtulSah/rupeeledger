import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:rupeeledger/core/database/tables.dart';

/// Structured transaction fields extracted locally from an Indian bank/UPI SMS.
class ParsedSmsResult {
  const ParsedSmsResult({
    required this.type,
    required this.amountPaise,
    required this.smsHash,
    required this.paymentMethod,
    this.merchant,
    this.accountLastFour,
    this.upiRef,
    this.bankHint,
  });

  /// `TransactionTypes.income` or `TransactionTypes.expense`.
  final String type;

  /// Positive transaction amount in integer paise.
  final int amountPaise;

  /// Extracted payee, merchant, VPA, or sender name.
  final String? merchant;

  /// Last 4 digits of the bank account or card, when present.
  final String? accountLastFour;

  /// UPI RRN / UTR / reference number, when present.
  final String? upiRef;

  /// `'upi'`, `'card'`, or `'bank'`.
  final String paymentMethod;

  /// Detected bank or app hint (e.g. `'HDFC'`, `'SBI'`, `'GPay'`).
  final String? bankHint;

  /// Deterministic SHA-256 fingerprint of the SMS for deduplication.
  final String smsHash;
}

/// Pure-Dart, 100% on-device regex parser for Indian bank, credit card, and UPI SMS.
///
/// Rejects OTPs, promotional offers, failed/declined messages, mandate setup
/// alerts, and balance-only notifications.
class IndianSmsParser {
  IndianSmsParser._();

  // --- Rejection patterns (must be evaluated before extraction) ---

  static final RegExp _otpPattern = RegExp(
    r'\b(otp|one[\s-]*time[\s-]*password|verification\s+code|auth\s*code|cvv|mpin|tpin|pin\s+is|do\s+not\s+share|never\s+share)\b',
    caseSensitive: false,
  );

  static final RegExp _failedPattern = RegExp(
    r'\b(failed|declined|unsuccessful|could\s+not\s+be\s+processed|not\s+processed|rejected|cancelled|canceled|bounced|dishonoured|dishonored|insufficient\s+(funds|balance)|expired|timed\s*out|unable\s+to\s+process)\b',
    caseSensitive: false,
  );

  static final RegExp _promoPattern = RegExp(
    r'\b(pre[\s-]*approved|apply\s+now|avail\s+now|instant\s+loan|personal\s+loan|credit\s+limit\s+increase|upgrade\s+your\s+card|win\s+upto|cashback\s+offer|flat\s+\d+%\s+off|discount\s+code|use\s+code|voucher|reward\s+points\s+expiring|click\s+here|bit\.ly|tinyurl|t\.co|know\s+more|exclusive\s+offer|zero\s+processing\s+fee|congratulations!)\b',
    caseSensitive: false,
  );

  static final RegExp _mandateOrReminderPattern = RegExp(
    r'\b(will\s+be\s+debited|auto[\s-]*debit\s+scheduled|is\s+due\s+on|due\s+date|minimum\s+(?:amt|amount)\s+due|total\s+(?:amt|amount)\s+due|statement\s+(?:is\s+)?generated|e-statement|bill\s+generated|mandate\s+(?:created|registered|approved|modified)|autopay\s+(?:created|registered|enabled)|upi\s+autopay\s+set|requested\s+money|collect\s+request|has\s+requested\s+(?:rs|inr|₹))\b',
    caseSensitive: false,
  );

  static final RegExp _balanceOnlyVerbPattern = RegExp(
    r'\b(available\s+bal(?:ance)?|avl\.?\s*bal(?:ance)?|clear\s+bal(?:ance)?|closing\s+bal(?:ance)?|current\s+bal(?:ance)?|a/c\s+bal(?:ance)?)\b',
    caseSensitive: false,
  );

  // --- Amount extraction ---

  static final RegExp _amountPattern = RegExp(
    r'(?:rs\.?|inr|₹)\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
    caseSensitive: false,
  );

  static final RegExp _postAmountCurrencyPattern = RegExp(
    r'\b([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)\s*(?:rs\.?|inr)\b',
    caseSensitive: false,
  );

  // --- Debit / Credit classification ---

  static final RegExp _debitKeywords = RegExp(
    r'\b(debited|spent|paid|withdrawn|deducted|charged|sent|transferred\s+(?:to|from)|purchase(?:d)?(?:\s+at|\s+of)?|used\s+(?:at|for)|txn\s+of|pos\s+txn|atm\s+w/d|emi\s+deducted|bill\s+paid|dr\.?)\b',
    caseSensitive: false,
  );

  static final RegExp _creditKeywords = RegExp(
    r'\b(credited|received|deposited|refund(?:ed)?|reversed|cashback\s+(?:credited|received)|salary\s+credited|interest\s+credited|dividend\s+credited|cr\.?)\b',
    caseSensitive: false,
  );

  static final RegExp _explicitAccountCreditPattern = RegExp(
    r'(?:credited\s+to\s+(?:your\s+)?(?:a/c|acct|account|bank|card|wallet)|your\s+(?:a/c|acct|account|sb\s*a/c)\s+[^\n.]{0,40}\bcredited\b|has\s+been\s+credited\s+with|received\s+(?:rs\.?|inr|₹))',
    caseSensitive: false,
  );

  static final RegExp _explicitAccountDebitPattern = RegExp(
    r'(?:debited\s+(?:from|by|with|for)|from\s+(?:your\s+)?(?:a/c|acct|account)|spent\s+(?:on|using|via)|paid\s+(?:to|via|at|using)|withdrawn\s+from)',
    caseSensitive: false,
  );

  // --- Account last-4 extraction ---

  static final List<RegExp> _accountPatterns = [
    RegExp(
      r'\b(?:a/c|acct|account|acc|ac|sb|ca)\s*(?:no\.?|number)?\s*(?:ending(?:\s+with)?|xx+|x+|\*+)?\s*[-:]?\s*[x*]*([0-9]{4})\b',
      caseSensitive: false,
    ),
    RegExp(
      r'(?:credit|debit|rupay|visa|mastercard|amex)?\s*card\s*(?:no\.?|number)?\s*(?:ending(?:\s+with)?|xx+|x+|\*+)?\s*[x*]*([0-9]{4})\b',
      caseSensitive: false,
    ),
    RegExp(
      r'\b(?:xx+|x{2,}|\*{2,})([0-9]{4})\b',
      caseSensitive: false,
    ),
  ];

  // --- UPI / Reference extraction ---

  static final RegExp _upiRefPattern = RegExp(
    r'\b(?:upi\s*(?:ref(?:\s*no\.?)?|id|txn(?:\s*id)?)|ref(?:\s*no\.?)?|rrn|utr(?:\s*no\.?)?)\s*[:#-]?\s*([a-z0-9]{8,24})\b',
    caseSensitive: false,
  );

  // --- Merchant / Payee extraction ---

  static final List<RegExp> _merchantPatterns = [
    // "UPI/P2M/123456/SWIGGY" or "Info: UPI/ZOMATO/..."
    RegExp(
      r'\b(?:info\s*[:\-]?\s*)?upi/(?:p2[am]/)?(?:[0-9]{6,}/)?([a-z0-9][a-z0-9 &._@-]{1,40}?)(?=/|\.\s|\.$|[;,\n]|\s+(?:on|dated|via|through|using|ref|upi|utr|rrn|avl|avail|bal|not\s+you|if\s+not|call|sms)\b|$)',
      caseSensitive: false,
    ),
    // "credited to VPA xyz@okaxis" / "paid to merchant@ybl"
    RegExp(
      r'\b(?:to|at|towards|for|via|from|by)\s+(?:vpa\s+)?([a-z0-9._-]+@[a-z0-9.-]+)',
      caseSensitive: false,
    ),
    // "at AMAZON PAY INDIA on ..." / "to SWIGGY via ..." / "from ACME CORP"
    RegExp(
      r'\b(?:spent\s+at|paid\s+to|transferred\s+to|sent\s+to|debited\s+for|purchase\s+at|at|to|towards|from)\s+([a-z0-9][a-z0-9 &.*_-]{1,42}?)(?=\s+(?:on|dated|via|through|using|ref|upi|utr|rrn|avl|avail|bal|not\s+you|if\s+not|call|sms)\b|[.;,\n]|$)',
      caseSensitive: false,
    ),
  ];

  static final RegExp _upiIndicatorPattern = RegExp(
    r'\b(upi|vpa|gpay|google\s*pay|phonepe|paytm|bhim|okaxis|okicici|okhdfcbank|oksbi|ybl|ibl|axl)\b',
    caseSensitive: false,
  );

  static final RegExp _cardIndicatorPattern = RegExp(
    r'\b(credit\s*card|debit\s*card|card\s*(?:xx|ending|no)|pos\s+txn|visa|mastercard|rupay|amex)\b',
    caseSensitive: false,
  );

  static const Map<String, String> _bankHints = <String, String>{
    'HDFC': 'HDFC',
    'SBI': 'SBI',
    'ICICI': 'ICICI',
    'AXIS': 'Axis',
    'KOTAK': 'Kotak',
    'IDFC': 'IDFC',
    'INDUS': 'IndusInd',
    'PNB': 'PNB',
    'BOB': 'BOB',
    'BARODA': 'BOB',
    'GPAY': 'GPay',
    'GOOGLE PAY': 'GPay',
    'PHONEPE': 'PhonePe',
    'PAYTM': 'Paytm',
    'BHIM': 'BHIM',
  };

  /// Computes a deterministic SHA-256 fingerprint for deduplicating SMS rows.
  static String computeSmsHash({
    required String sender,
    required String body,
    DateTime? receivedAt,
  }) {
    final normalizedSender = sender.trim().toUpperCase();
    final normalizedBody = body.trim().replaceAll(RegExp(r'\s+'), ' ');
    final timestampMs = receivedAt?.millisecondsSinceEpoch ?? 0;
    final payload = '$normalizedSender|$normalizedBody|$timestampMs';
    return sha256.convert(utf8.encode(payload)).toString();
  }

  /// Parses an Indian bank or UPI SMS locally. Returns `null` if the SMS is
  /// an OTP, promotional message, failed/declined alert, mandate reminder,
  /// balance-only alert, or lacks a valid transaction amount/direction.
  static ParsedSmsResult? parse({
    required String sender,
    required String body,
    DateTime? receivedAt,
  }) {
    final cleanBody = body.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (cleanBody.length < 12) return null;

    if (_otpPattern.hasMatch(cleanBody)) return null;
    if (_failedPattern.hasMatch(cleanBody)) return null;
    if (_promoPattern.hasMatch(cleanBody)) return null;
    if (_mandateOrReminderPattern.hasMatch(cleanBody)) return null;

    final type = _classifyType(cleanBody);
    if (type == null) return null;

    final amountPaise = _extractAmountPaise(cleanBody);
    if (amountPaise == null || amountPaise <= 0) return null;

    final accountLastFour = _extractAccountLastFour(cleanBody);
    final upiRef = _extractUpiRef(cleanBody);
    final merchant = _extractMerchant(cleanBody);
    final paymentMethod = _detectPaymentMethod(sender, cleanBody);
    final bankHint = _detectBankHint(sender, cleanBody);

    return ParsedSmsResult(
      type: type,
      amountPaise: amountPaise,
      merchant: merchant,
      accountLastFour: accountLastFour,
      upiRef: upiRef,
      paymentMethod: paymentMethod,
      bankHint: bankHint,
      smsHash: computeSmsHash(
        sender: sender,
        body: cleanBody,
        receivedAt: receivedAt,
      ),
    );
  }

  static String? _classifyType(String body) {
    final hasDebit = _debitKeywords.hasMatch(body);
    final hasCredit = _creditKeywords.hasMatch(body);

    if (!hasDebit && !hasCredit) {
      // Balance-only alert or unrelated message.
      if (_balanceOnlyVerbPattern.hasMatch(body)) return null;
      return null;
    }

    if (hasDebit && hasCredit) {
      // Common Indian SMS: "A/c XX1234 debited for Rs.500; credited to VPA ..."
      if (_explicitAccountDebitPattern.hasMatch(body) &&
          !_explicitAccountCreditPattern.hasMatch(body)) {
        return TransactionTypes.expense;
      }
      if (_explicitAccountCreditPattern.hasMatch(body) &&
          !_explicitAccountDebitPattern.hasMatch(body)) {
        return TransactionTypes.income;
      }
      final debitIdx = _debitKeywords.firstMatch(body)!.start;
      final creditIdx = _creditKeywords.firstMatch(body)!.start;
      return debitIdx <= creditIdx
          ? TransactionTypes.expense
          : TransactionTypes.income;
    }

    return hasDebit ? TransactionTypes.expense : TransactionTypes.income;
  }

  static int? _extractAmountPaise(String body) {
    // Strip "Avl Bal Rs. XXXX" tail before matching so balance isn't mistaken for txn amount.
    final balMatch = _balanceOnlyVerbPattern.firstMatch(body);
    final searchTarget =
        balMatch != null && balMatch.start > 10 ? body.substring(0, balMatch.start) : body;

    var match = _amountPattern.firstMatch(searchTarget);
    match ??= _postAmountCurrencyPattern.firstMatch(searchTarget);
    match ??= _amountPattern.firstMatch(body);
    if (match == null) return null;

    final rawNumber = match.group(1)!.replaceAll(',', '').trim();
    return _decimalStringToPaise(rawNumber);
  }

  static int? _decimalStringToPaise(String raw) {
    if (raw.isEmpty) return null;
    final parts = raw.split('.');
    if (parts.length > 2) return null;
    final rupees = int.tryParse(parts[0]);
    if (rupees == null || rupees < 0) return null;

    var paise = 0;
    if (parts.length == 2 && parts[1].isNotEmpty) {
      final frac = parts[1].padRight(2, '0').substring(0, 2);
      final parsedFrac = int.tryParse(frac);
      if (parsedFrac == null) return null;
      paise = parsedFrac;
    }

    return (rupees * 100) + paise;
  }

  static String? _extractAccountLastFour(String body) {
    for (final pattern in _accountPatterns) {
      final match = pattern.firstMatch(body);
      if (match != null) {
        final digits = match.group(1);
        if (digits != null && digits.length == 4) {
          return digits;
        }
      }
    }
    return null;
  }

  static String? _extractUpiRef(String body) {
    final match = _upiRefPattern.firstMatch(body);
    if (match == null) return null;
    final candidate = match.group(1)?.trim();
    if (candidate == null || candidate.length < 8) return null;
    // Ensure it contains at least one digit so plain words aren't captured.
    if (!RegExp(r'\d').hasMatch(candidate)) return null;
    return candidate;
  }

  static String? _extractMerchant(String body) {
    for (final pattern in _merchantPatterns) {
      final match = pattern.firstMatch(body);
      if (match == null) continue;
      final raw = match.group(1);
      if (raw == null) continue;
      final cleaned = _cleanMerchant(raw);
      if (cleaned != null) return cleaned;
    }
    return null;
  }

  static String? _cleanMerchant(String raw) {
    var value = raw
        .replaceAll(RegExp(r'^(vpa|merchant|payee|a/c|acct|account)\s+', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\s.;:,-]+$'), '')
        .trim();

    if (value.isEmpty || value.length < 2) return null;

    final lower = value.toLowerCase();
    const stopWords = <String>{
      'your',
      'a/c',
      'acct',
      'account',
      'bank',
      'rs',
      'inr',
      'upi',
      'card',
      'credit card',
      'debit card',
      'you',
      'customer',
    };
    if (stopWords.contains(lower)) return null;
    if (RegExp(r'^(?:xx+|\*+)[0-9]{2,4}$', caseSensitive: false).hasMatch(value)) {
      return null;
    }

    if (value.length > 40) {
      value = value.substring(0, 40).trim();
    }
    return value;
  }

  static String _detectPaymentMethod(String sender, String body) {
    final combined = '$sender $body';
    if (_upiIndicatorPattern.hasMatch(combined)) return 'upi';
    if (_cardIndicatorPattern.hasMatch(combined)) return 'card';
    return 'bank';
  }

  static String? _detectBankHint(String sender, String body) {
    final senderUpper = sender.toUpperCase();
    for (final entry in _bankHints.entries) {
      if (senderUpper.contains(entry.key)) {
        return entry.value;
      }
    }
    final bodyUpper = body.toUpperCase();
    String? earliestHint;
    var earliestIndex = bodyUpper.length + 1;
    for (final entry in _bankHints.entries) {
      final idx = bodyUpper.indexOf(entry.key);
      if (idx != -1 && idx < earliestIndex) {
        earliestIndex = idx;
        earliestHint = entry.value;
      }
    }
    return earliestHint;
  }
}
