import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rupeeledger/core/database/app_database.dart';
import 'package:rupeeledger/core/database/database_provider.dart';
import 'package:rupeeledger/core/database/tables.dart';
import 'package:rupeeledger/features/sms_inbox/domain/indian_sms_parser.dart';
import 'package:rupeeledger/services/notification_service.dart';
import 'package:uuid/uuid.dart';

/// Raw SMS payload bridged from Android `MethodChannel` / `EventChannel`.
class RawSmsMessage {
  const RawSmsMessage({
    required this.sender,
    required this.body,
    required this.receivedAt,
  });

  factory RawSmsMessage.fromMap(Map<Object?, Object?> map) {
    final sender = (map['sender'] ?? '').toString();
    final body = (map['body'] ?? '').toString();
    final rawMs = map['receivedAtMs'];
    final epochMs = rawMs is int
        ? rawMs
        : int.tryParse(rawMs?.toString() ?? '') ??
            DateTime.now().millisecondsSinceEpoch;
    return RawSmsMessage(
      sender: sender,
      body: body,
      receivedAt: DateTime.fromMillisecondsSinceEpoch(epochMs),
    );
  }

  final String sender;
  final String body;
  final DateTime receivedAt;
}

/// Platform bridge for on-device Android SMS reading, live event listening,
/// account/category matching, and deduplicated `SmsQueue` ingestion.
class SmsPlatformService {
  SmsPlatformService(this._db, {Uuid? uuid}) : _uuid = uuid ?? const Uuid();

  static const MethodChannel _methodChannel =
      MethodChannel('com.rupeeledger.app/sms_methods');
  static const EventChannel _eventChannel =
      EventChannel('com.rupeeledger.app/sms_events');

  final AppDatabase _db;
  final Uuid _uuid;

  Stream<RawSmsMessage>? _cachedLiveStream;

  /// Checks whether `READ_SMS` and `RECEIVE_SMS` permissions are granted.
  Future<bool> hasSmsPermission() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>('hasSmsPermission');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Requests Android runtime SMS permissions.
  Future<bool> requestSmsPermission() async {
    try {
      final result =
          await _methodChannel.invokeMethod<bool>('requestSmsPermission');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Reads SMS inbox messages on-device since [since] (defaults to last 30 days).
  Future<List<RawSmsMessage>> scanInbox({DateTime? since}) async {
    try {
      final sinceMs = (since ?? DateTime.now().subtract(const Duration(days: 30)))
          .millisecondsSinceEpoch;
      final rows = await _methodChannel.invokeListMethod<dynamic>(
        'scanInbox',
        <String, dynamic>{'sinceEpochMs': sinceMs},
      );
      if (rows == null) return const <RawSmsMessage>[];
      return rows
          .whereType<Map<Object?, Object?>>()
          .map(RawSmsMessage.fromMap)
          .where((m) => m.body.trim().isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const <RawSmsMessage>[];
    } on PlatformException {
      return const <RawSmsMessage>[];
    }
  }

  /// Drains SMS buffered by the native `SmsReceiver` while Flutter was inactive.
  Future<List<RawSmsMessage>> drainPendingBackgroundSms() async {
    try {
      final rows = await _methodChannel
          .invokeListMethod<dynamic>('drainPendingBackgroundSms');
      if (rows == null) return const <RawSmsMessage>[];
      return rows
          .whereType<Map<Object?, Object?>>()
          .map(RawSmsMessage.fromMap)
          .where((m) => m.body.trim().isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const <RawSmsMessage>[];
    } on PlatformException {
      return const <RawSmsMessage>[];
    }
  }

  /// Stream of live incoming SMS messages forwarded from Android `SmsReceiver`.
  Stream<RawSmsMessage> get liveSmsStream {
    return _cachedLiveStream ??= _eventChannel
        .receiveBroadcastStream()
        .where((event) => event is Map<Object?, Object?>)
        .map((event) => RawSmsMessage.fromMap(event as Map<Object?, Object?>))
        .asBroadcastStream();
  }

  /// Scans inbox + drains native buffer and inserts newly detected items.
  Future<int> scanAndIngest({DateTime? since}) async {
    final buffered = await drainPendingBackgroundSms();
    final inbox = await scanInbox(since: since);
    return ingestRawMessages(<RawSmsMessage>[...buffered, ...inbox]);
  }

  /// Parses [messages] locally via [IndianSmsParser], resolves suggested
  /// account & category, and inserts into `SmsQueue` using `insertOrIgnore`.
  ///
  /// Returns the count of newly inserted rows.
  Future<int> ingestRawMessages(List<RawSmsMessage> messages) async {
    final ids = await ingestRawMessagesReturningIds(messages);
    return ids.length;
  }

  /// Parses [messages] locally via [IndianSmsParser], resolves suggested
  /// account & category, and inserts into `SmsQueue` using `insertOrIgnore`.
  ///
  /// Returns the IDs of newly inserted rows.
  Future<List<String>> ingestRawMessagesReturningIds(
    List<RawSmsMessage> messages,
  ) async {
    if (messages.isEmpty) return const <String>[];

    final accounts = await (_db.select(_db.accounts)
          ..where((a) => a.isArchived.equals(false))
          ..orderBy([(a) => OrderingTerm.asc(a.sortOrder)]))
        .get();
    final categories = await (_db.select(_db.categories)
          ..where((c) => c.isArchived.equals(false)))
        .get();
    final settings = await (_db.select(_db.appSettings)
          ..where((s) => s.id.equals(1)))
        .getSingleOrNull();

    final validCategoryIds = categories.map((c) => c.id).toSet();
    final existingHashes = (await _db.select(_db.smsQueue).get())
        .map((row) => row.smsHash)
        .toSet();

    final companions = <SmsQueueCompanion>[];
    final insertedIds = <String>[];
    final seenHashesInBatch = <String>{};
    final now = DateTime.now();

    for (final raw in messages) {
      final parsed = IndianSmsParser.parse(
        sender: raw.sender,
        body: raw.body,
        receivedAt: raw.receivedAt,
      );
      if (parsed == null) continue;
      if (existingHashes.contains(parsed.smsHash) ||
          !seenHashesInBatch.add(parsed.smsHash)) {
        continue;
      }

      final suggestedAccountId = _matchAccountId(
        parsed: parsed,
        accounts: accounts,
        defaultAccountId: settings?.defaultAccountId,
      );
      final suggestedCategoryId = _guessCategoryId(
        parsed: parsed,
        rawBody: raw.body,
        validCategoryIds: validCategoryIds,
      );

      final id = _uuid.v4();
      insertedIds.add(id);
      companions.add(
        SmsQueueCompanion.insert(
          id: id,
          sender: raw.sender,
          rawBody: raw.body,
          receivedAt: raw.receivedAt,
          parsedType: parsed.type,
          parsedAmountPaise: parsed.amountPaise,
          parsedMerchant: Value(parsed.merchant),
          parsedAccountLastFour: Value(parsed.accountLastFour),
          suggestedAccountId: Value(suggestedAccountId),
          suggestedCategoryId: Value(suggestedCategoryId),
          status: const Value(SmsStatuses.pending),
          smsHash: parsed.smsHash,
          createdAt: now,
        ),
      );
    }

    if (companions.isEmpty) return const <String>[];

    await _db.batch((batch) {
      batch.insertAll(
        _db.smsQueue,
        companions,
        mode: InsertMode.insertOrIgnore,
      );
    });

    return insertedIds;
  }

  /// Marks a pending SMS item as dismissed.
  Future<void> dismissSmsItem(String smsQueueId) async {
    await (_db.update(_db.smsQueue)..where((s) => s.id.equals(smsQueueId)))
        .write(const SmsQueueCompanion(status: Value(SmsStatuses.dismissed)));
  }

  /// Restores a dismissed SMS item back to pending queue.
  Future<void> restoreSmsItem(String smsQueueId) async {
    await (_db.update(_db.smsQueue)..where((s) => s.id.equals(smsQueueId)))
        .write(const SmsQueueCompanion(status: Value(SmsStatuses.pending)));
  }

  String? _matchAccountId({
    required ParsedSmsResult parsed,
    required List<Account> accounts,
    required String? defaultAccountId,
  }) {
    if (accounts.isEmpty) return null;

    if (parsed.accountLastFour != null) {
      for (final account in accounts) {
        if (account.lastFour != null &&
            account.lastFour!.trim() == parsed.accountLastFour) {
          return account.id;
        }
      }
    }

    if (parsed.bankHint != null) {
      final hintLower = parsed.bankHint!.toLowerCase();
      for (final account in accounts) {
        final nameLower = account.name.toLowerCase();
        final instLower = (account.institution ?? '').toLowerCase();
        if (nameLower.contains(hintLower) || instLower.contains(hintLower)) {
          return account.id;
        }
      }
    }

    if (parsed.paymentMethod == 'card') {
      for (final account in accounts) {
        if (account.type == AccountTypes.creditCard) {
          return account.id;
        }
      }
    }

    if (defaultAccountId != null &&
        accounts.any((a) => a.id == defaultAccountId)) {
      return defaultAccountId;
    }

    for (final account in accounts) {
      if (account.type == AccountTypes.upi || account.type == AccountTypes.bank) {
        return account.id;
      }
    }
    return accounts.first.id;
  }

  String? _guessCategoryId({
    required ParsedSmsResult parsed,
    required String rawBody,
    required Set<String> validCategoryIds,
  }) {
    final text = '${parsed.merchant ?? ''} $rawBody'.toLowerCase();

    if (parsed.type == TransactionTypes.income) {
      final candidate = _matchKeywordCategory(text, _incomeKeywordMap) ??
          'cat_inc_other';
      return validCategoryIds.contains(candidate) ? candidate : null;
    }

    final candidate =
        _matchKeywordCategory(text, _expenseKeywordMap) ?? 'cat_exp_other';
    return validCategoryIds.contains(candidate) ? candidate : null;
  }

  String? _matchKeywordCategory(
    String text,
    List<({List<String> keywords, String categoryId})> rules,
  ) {
    for (final rule in rules) {
      for (final kw in rule.keywords) {
        if (text.contains(kw)) return rule.categoryId;
      }
    }
    return null;
  }

  static const List<({List<String> keywords, String categoryId})>
      _expenseKeywordMap = [
    (
      keywords: [
        'swiggy',
        'zomato',
        'dominos',
        'mcdonald',
        'kfc',
        'starbucks',
        'cafe',
        'restaurant',
        'biryani',
        'pizza',
        'eats',
        'chai',
        'bakery',
        'food',
      ],
      categoryId: 'cat_exp_food',
    ),
    (
      keywords: [
        'blinkit',
        'zepto',
        'instamart',
        'bigbasket',
        'dmart',
        'jiomart',
        'grofer',
        'kirana',
        'supermarket',
        'dairy',
        'milk',
        'grocery',
      ],
      categoryId: 'cat_exp_groceries',
    ),
    (
      keywords: [
        'uber',
        'ola',
        'rapido',
        'irctc',
        'metro',
        'petrol',
        'diesel',
        'fuel',
        'hpcl',
        'bpcl',
        'iocl',
        'indian oil',
        'shell',
        'fastag',
        'indigo',
        'makemytrip',
        'redbus',
      ],
      categoryId: 'cat_exp_transport',
    ),
    (
      keywords: ['rent', 'nobroker', 'housing', 'maintenance', 'society'],
      categoryId: 'cat_exp_rent',
    ),
    (
      keywords: [
        'jio',
        'airtel',
        'vodafone',
        'vi ',
        'bsnl',
        'electricity',
        'bescom',
        'tatapower',
        'adani',
        'gas',
        'indane',
        'bharatgas',
        'water',
        'broadband',
        'act fibernet',
        'recharge',
        'dth',
        'tata play',
        'billdesk',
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
        'decathlon',
        'zara',
        'h&m',
      ],
      categoryId: 'cat_exp_shopping',
    ),
    (
      keywords: [
        'apollo',
        'pharmeasy',
        '1mg',
        'netmeds',
        'practo',
        'hospital',
        'clinic',
        'pharmacy',
        'medical',
        'diagnostics',
        'lal path',
        'medplus',
      ],
      categoryId: 'cat_exp_health',
    ),
    (
      keywords: [
        'emi',
        'loan',
        'bajaj finserv',
        'credit card bill',
        'cred ',
        'slice',
        'simpl',
      ],
      categoryId: 'cat_exp_emi',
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
        'sony liv',
        'zee5',
        'steam',
        'playstation',
      ],
      categoryId: 'cat_exp_entertainment',
    ),
    (
      keywords: ['udemy', 'coursera', 'byju', 'unacademy', 'school', 'college', 'tuition'],
      categoryId: 'cat_exp_education',
    ),
  ];

  static const List<({List<String> keywords, String categoryId})>
      _incomeKeywordMap = [
    (
      keywords: ['salary', 'payroll', 'stipend'],
      categoryId: 'cat_inc_salary',
    ),
    (
      keywords: ['interest', 'int.pd', 'dividend', 'sb int'],
      categoryId: 'cat_inc_interest',
    ),
    (
      keywords: ['cashback', 'refund', 'reversal', 'reward'],
      categoryId: 'cat_inc_cashback',
    ),
    (
      keywords: ['bonus', 'gift'],
      categoryId: 'cat_inc_gift',
    ),
    (
      keywords: ['invoice', 'freelance', 'settlement', 'payout'],
      categoryId: 'cat_inc_business',
    ),
  ];
}

final smsPlatformServiceProvider = Provider<SmsPlatformService>((ref) {
  return SmsPlatformService(ref.watch(appDatabaseProvider));
});

/// Reactive stream of pending SMS queue items (newest first).
final pendingSmsQueueProvider = StreamProvider<List<SmsQueueData>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.smsQueue)
        ..where((s) => s.status.equals(SmsStatuses.pending))
        ..orderBy([(s) => OrderingTerm.desc(s.receivedAt)]))
      .watch();
});

/// Reactive stream of processed (approved / dismissed) SMS queue items.
final processedSmsQueueProvider = StreamProvider<List<SmsQueueData>>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (db.select(db.smsQueue)
        ..where((s) => s.status.equals(SmsStatuses.pending).not())
        ..orderBy([(s) => OrderingTerm.desc(s.receivedAt)])
        ..limit(100))
      .watch();
});

@immutable
class SmsInboxState {
  const SmsInboxState({
    this.hasPermission = false,
    this.isCheckingPermission = true,
    this.isScanning = false,
    this.lastScanCount,
    this.errorMessage,
  });

  final bool hasPermission;
  final bool isCheckingPermission;
  final bool isScanning;
  final int? lastScanCount;
  final String? errorMessage;

  SmsInboxState copyWith({
    bool? hasPermission,
    bool? isCheckingPermission,
    bool? isScanning,
    int? lastScanCount,
    bool clearLastScanCount = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return SmsInboxState(
      hasPermission: hasPermission ?? this.hasPermission,
      isCheckingPermission: isCheckingPermission ?? this.isCheckingPermission,
      isScanning: isScanning ?? this.isScanning,
      lastScanCount:
          clearLastScanCount ? null : (lastScanCount ?? this.lastScanCount),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class SmsInboxController extends Notifier<SmsInboxState> {
  StreamSubscription<RawSmsMessage>? _liveSub;

  @override
  SmsInboxState build() {
    ref.onDispose(() {
      _liveSub?.cancel();
      _liveSub = null;
    });
    Future.microtask(_initialize);
    return const SmsInboxState();
  }

  SmsPlatformService get _service => ref.read(smsPlatformServiceProvider);

  Future<void> _initialize() async {
    final granted = await _service.hasSmsPermission();
    state = state.copyWith(
      hasPermission: granted,
      isCheckingPermission: false,
    );
    if (granted) {
      _startLiveListening();
      await drainBackgroundBuffer();
    }
  }

  Future<bool> requestPermission() async {
    final granted = await _service.requestSmsPermission();
    state = state.copyWith(
      hasPermission: granted,
      isCheckingPermission: false,
      clearError: true,
    );
    if (granted) {
      _startLiveListening();
      await scanInbox();
    }
    return granted;
  }

  Future<void> refreshPermission() async {
    final granted = await _service.hasSmsPermission();
    state = state.copyWith(
      hasPermission: granted,
      isCheckingPermission: false,
    );
    if (granted) {
      _startLiveListening();
    }
  }

  Future<int> drainBackgroundBuffer() async {
    try {
      final buffered = await _service.drainPendingBackgroundSms();
      return await _service.ingestRawMessages(buffered);
    } catch (_) {
      return 0;
    }
  }

  Future<int> scanInbox({int lookbackDays = 30}) async {
    if (state.isScanning) return 0;
    state = state.copyWith(isScanning: true, clearError: true);
    try {
      final hasPerm = await _service.hasSmsPermission();
      if (!hasPerm) {
        state = state.copyWith(
          hasPermission: false,
          isScanning: false,
          errorMessage: 'SMS permission is required to scan your inbox.',
        );
        return 0;
      }
      final since = DateTime.now().subtract(Duration(days: lookbackDays));
      final added = await _service.scanAndIngest(since: since);
      state = state.copyWith(
        hasPermission: true,
        isScanning: false,
        lastScanCount: added,
      );
      return added;
    } catch (e) {
      state = state.copyWith(
        isScanning: false,
        errorMessage: 'Unable to scan SMS inbox: $e',
      );
      return 0;
    }
  }

  void _startLiveListening() {
    if (_liveSub != null) return;
    _liveSub = _service.liveSmsStream.listen(
      (message) async {
        final db = ref.read(appDatabaseProvider);
        final settings = await (db.select(db.appSettings)
              ..where((s) => s.id.equals(1)))
            .getSingleOrNull();
        if (!(settings?.smsAutoDetectEnabled ?? true)) return;

        final insertedIds = await _service.ingestRawMessagesReturningIds(
          <RawSmsMessage>[message],
        );
        if (insertedIds.isEmpty) return;

        final latest = await (db.select(db.smsQueue)
              ..where((s) => s.id.isIn(insertedIds))
              ..orderBy([(s) => OrderingTerm.desc(s.receivedAt)])
              ..limit(1))
            .getSingleOrNull();
        if (latest != null) {
          await ref.read(notificationServiceProvider).showDetectedSmsAlert(
                smsQueueId: latest.id,
                type: latest.parsedType,
                amountPaise: latest.parsedAmountPaise,
                merchant: latest.parsedMerchant,
              );
        }
      },
      onError: (_) {},
    );
  }
}

final smsInboxControllerProvider =
    NotifierProvider<SmsInboxController, SmsInboxState>(
  SmsInboxController.new,
);
