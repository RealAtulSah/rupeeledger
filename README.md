<p align="center">
  <img src="assets/images/rupeeledger_logo.png" width="220" alt="₹ledger Logo" />
</p>

# ₹ledger

A production-ready, **100% offline-first Personal Expense Tracker Android app** built with Flutter, Drift (SQLite), Riverpod, and native Kotlin Android integrations.

₹ledger tracks multi-account income, expenses, transfers, categories & sub-categories, recurring bills/EMIs, lending & borrowing settlements, monthly budgets, savings goals, and analytics—paired with **on-device Indian bank/UPI SMS detection**, **on-device ML Kit receipt OCR**, an **Android home-screen quick-add widget**, **biometric/PIN security with screenshot protection**, and **JSON/CSV/PDF backup & export**.

---

## Privacy & Offline-First Guarantee

- **Zero Network Access:** `android/app/src/main/AndroidManifest.xml` intentionally declares **no** `android.permission.INTERNET`.
- **100% On-Device SMS Parsing:** Incoming and inbox bank/UPI SMS messages are parsed locally using pure-Dart regex rules and stored in SQLite. Nothing ever leaves the device.
- **Exact Integer Paise Accounting:** Every monetary amount is stored in SQLite as integer **paise** (`100 paise = ₹1.00`) and mutated inside ACID `db.transaction(...)` blocks to prevent floating-point rounding drift.

---

## Design System (Clean Minimalist — Zero Gradients)

RupeeLedger enforces a flat, high-contrast UI across every Flutter screen, `fl_chart` visualization, PDF export, and native Android XML widget:

- **Zero Gradients:** No `LinearGradient`, `RadialGradient`, `SweepGradient`, or shaded gloss effects anywhere in Dart or Android XML resources.
- **Flat Surface Hierarchy:** `elevation: 0`, `scrolledUnderElevation: 0`, crisp `1px` borders (`outlineVariant`), `12px` card radius, and `16px` horizontal page padding.
- **Theme Support:** System Default, Light, and Dark modes persisted in SQLite (`AppSettings`).
- **Color Palette:**
  - **Light Mode:** Background `#FAFAFA`, Card/Surface `#FFFFFF`, Border `#E5E7EB`, Primary Text/Accent `#111827`, Secondary Text `#6B7280`.
  - **Dark Mode:** Background `#0E1013`, Card/Surface `#171A1F`, Border `#262A31`, Primary Text/Accent `#F3F4F6`, Secondary Text `#9CA3AF`.
  - **Semantic Flat Colors (Solid + Muted Badge Tints):**
    - **Income:** `#15803D` (`#DCFCE7` light / `#142E1F` dark)
    - **Expense:** `#B91C1C` (`#FEE2E2` light / `#331717` dark)
    - **Transfer / Info:** `#1D4ED8` (`#DBEAFE` light / `#17253B` dark)
    - **Warning / Budget Alert:** `#B45309` (`#FEF3C7` light / `#332614` dark)
- **Typography & Currency:** Defaults strictly to **INR (`₹`)** formatted with the Indian numbering system (`en_IN` via `intl`, e.g. `₹1,25,000.00`) and `FontFeature.tabularFigures()` applied to all balances, amounts, and chart labels.

---

## Features

| Module | Capabilities |
|---|---|
| **Dashboard (`Home`)** | Net worth overview (assets minus credit card balances), monthly income/expense summary, pending SMS review banner, upcoming bills/EMIs strip, quick actions (`+ Expense`, `+ Income`, `Transfer`, `SMS Queue`), and recent activity. |
| **Accounts** | Multi-account CRUD for **Cash**, **Bank**, **UPI**, **Credit Card**, and **Wallet**; optional last-4-digit mask (`lastFour`) for SMS matching, institution name, net-worth inclusion toggle, archive toggle, per-account ledger, and balance reconciliation. |
| **Transactions (`Ledger`)** | Fast add/edit for **Income**, **Expense**, and **Transfer** with optional **Sub-Categories**; search across title, merchant, note, and tags; multi-filter sheet (type, account, category, date range, tags); grouped daily totals; local receipt photo attachment (`image_picker` stored in app documents), **on-device ML Kit receipt OCR** (`google_mlkit_text_recognition`), and full-screen receipt viewer. |
| **Categories & Sub-Categories** | Customizable Income and Expense categories with Indian default **Sub-Categories** (Food Delivery, Dining Out, Fuel, Cab & Auto, Mobile/Electricity/Internet, etc.), flat Material icons, and safe archiving that preserves historical transactions. |
| **Recurring Bills & EMIs (`Plan`)** | Recurring income, bills, and EMIs (`daily`, `weekly`, `monthly`, `yearly`), installment counter (`completed / total`), reminder window, 1-tap **Post Now**, and automatic background posting via `workmanager` + `RecurringProcessor`. |
| **Debts (`Plan`)** | Lending (`lent`) and Borrowing (`borrowed`) tracker grouped by person, partial or full settlements atomically linked to account balances (`LedgerService.recordDebtSettlement`), and settlement history. |
| **Budgets & Goals (`Plan`)** | Monthly per-category budgets (`YYYY-MM`) with threshold (`80%` default) and over-limit visual/notification alerts; Savings Goals with target dates, linked accounts, progress bars, and contribution tracking. |
| **Analytics** | Solid-color `fl_chart` visualizations: Expense Category Donut (`PieChart`), Income vs Expense Grouped Bar (`BarChart`), and Cashflow Trend (`LineChart` without area gradient fills), plus top categories/merchants and `Daily` / `Weekly` / `Monthly` / `Custom` filters. |
| **Local SMS Detection (`SMS Inbox`)** | Native Kotlin `BroadcastReceiver` + `ContentResolver` (`content://sms/inbox`) paired with instant background WorkManager dispatch, high-importance local notifications (`rupeeledger://sms-inbox`), and `IndianSmsParser` for major Indian banks & UPI apps. Filters out OTPs, promos, balance-only alerts, and failed/declined messages; deduplicates via SHA-256 `smsHash`; supports 1-tap approval or dismissal. |
| **Security** | Fingerprint/Face Unlock (`local_auth`) + 4–6 digit PIN stored as salted SHA-256 hash (`flutter_secure_storage`), configurable auto-lock timeout (`Immediate`, `30s`, `1m`, `5m`, `Never`), and Android `FLAG_SECURE` screenshot protection toggle. |
| **Backup & Export** | Full 13-table **JSON Backup & Restore** (schema v2 with backward-compatible v1 restore, sanitizes sensitive lock flags), filtered **CSV Ledger Export**, and flat minimalist **₹ledger Financial Report** PDF via `pdf` + `printing` / `share_plus`. |
| **Home-Screen Widget** | Flat `1dp`-bordered native Android widget (`QuickAddWidgetProvider`) displaying Net Worth, Today's Spend, and Month's Spend with `+ Expense` and `+ Income` shortcuts launching `rupeeledger://quick-add`. |

---

## Tech Stack

- **Flutter / Dart:** Flutter `3.50.x` / Dart `^3.14.0` (strict null-safety, Feature-First Clean Architecture)
- **State Management:** `flutter_riverpod` (`^3.5.0`)
- **Database:** `drift` (`^2.35.4`), `drift_flutter` (`^0.3.1`), `sqlite3_flutter_libs` (`^0.6.0+eol`), `path` (`^1.9.1`)
- **Routing & Deep Links:** `go_router` (`^18.1.4`)
- **Charts:** `fl_chart` (`^1.3.2`)
- **Security & Hashing:** `local_auth` (`^3.0.2`), `flutter_secure_storage` (`^11.2.0`), `crypto` (`^3.0.8`)
- **Backup, Media, OCR & Export:** `csv` (`^8.0.0`), `pdf` (`^3.13.1`), `printing` (`^5.15.1`), `share_plus` (`^13.3.1`), `file_picker` (`^13.4.1`), `path_provider` (`^2.1.6`), `image_picker` (`^1.2.4`), `google_mlkit_text_recognition` (`^1.0.3`)
- **Scheduling, Notifications & Widget:** `flutter_local_notifications` (`^23.0.4`), `workmanager` (`^0.10.10`), `home_widget` (`^0.10.0`)
- **Utilities & Codegen:** `intl` (`^0.20.3`), `uuid` (`^4.6.0`), `build_runner` (`^2.17.1`), `drift_dev` (`^2.35.3`), `flutter_lints` (`^6.0.0`)

---

## Project Structure

```text
rupeeledger/
├── lib/
│   ├── main.dart
│   ├── core/
│   │   ├── database/
│   │   │   ├── app_database.dart        # Drift DB + PRAGMA foreign_keys = ON
│   │   │   ├── app_database.g.dart      # Generated Drift code
│   │   │   ├── database_provider.dart   # Riverpod DB, LedgerService & stream providers
│   │   │   ├── ledger_service.dart      # ACID transactional ledger mutations
│   │   │   ├── seed_data.dart           # Initial Indian categories, sub-categories & accounts
│   │   │   └── tables.dart              # 13 relational Drift tables
│   │   ├── router/
│   │   │   ├── app_router.dart          # 4-tab StatefulShellRoute + More drawer + deep links
│   │   │   └── shell_scope.dart         # InheritedWidget for top-right More drawer access
│   │   ├── theme/
│   │   │   ├── app_theme.dart           # Zero-gradient Light & Dark ThemeData
│   │   │   └── rupee_colors.dart        # Exact flat color & semantic ThemeExtension
│   │   ├── utils/
│   │   │   ├── currency_formatter.dart  # en_IN ₹ paise formatter & tabularFigures
│   │   │   ├── date_helpers.dart        # Month keys, ranges & friendly labels
│   │   │   └── security_hash.dart       # Salted SHA-256 PIN hashing & verification
│   │   └── widgets/                     # FlatCard, SemanticBadge, MoneyText, EmptyStateCard
│   ├── features/
│   │   ├── accounts/
│   │   ├── analytics/
│   │   ├── backup_export/
│   │   ├── budgets_goals/
│   │   ├── categories/
│   │   ├── dashboard/
│   │   ├── debts/
│   │   ├── more/
│   │   ├── plan/
│   │   ├── recurring/
│   │   ├── security/
│   │   ├── sms_inbox/
│   │   └── transactions/
│   └── services/
│       ├── background_worker.dart       # Workmanager callback & HomeWidgetSyncService
│       └── notification_service.dart    # Local notifications for EMIs, budgets & SMS
├── android/app/src/main/
│   ├── AndroidManifest.xml              # No INTERNET permission; SMS, biometric & widget setup
│   ├── kotlin/com/rupeeledger/app/
│   │   ├── MainActivity.kt              # FlutterFragmentActivity + SMS/Security channels
│   │   ├── SmsReceiver.kt               # Local PDU receiver & SharedPreferences buffer
│   │   └── QuickAddWidgetProvider.kt    # Flat Android home-screen widget provider
│   └── res/
│       ├── layout/quick_add_widget.xml
│       ├── drawable/widget_bg.xml & widget_btn_outline.xml
│       └── xml/quick_add_widget_info.xml
└── test/
    ├── core/
    │   ├── currency_formatter_test.dart
    │   ├── design_audit_test.dart
    │   └── ledger_service_test.dart
    ├── features/
    │   ├── backup_export_test.dart
    │   └── indian_sms_parser_test.dart
    └── widget_test.dart
```

---

## Database Schema (Drift SQLite)

`AppDatabase` (`schemaVersion = 2`) enables `PRAGMA foreign_keys = ON` and manages 13 tables:

1. `Accounts` — `id`, `name`, `type`, `openingBalancePaise`, `currentBalancePaise`, `institution`, `lastFour`, `includeInNetWorth`, `isArchived`, `sortOrder`
2. `Categories` — `id`, `name`, `type` (`income`/`expense`), `iconName`, `colorHex`, `isDefault`, `isArchived`
3. `SubCategories` — `id`, `categoryId` (FK → `Categories.id` cascade), `name`, `isDefault`, `isArchived`, `sortOrder`, `createdAt`
4. `Transactions` — `id`, `type` (`income`/`expense`/`transfer`), `amountPaise`, `accountId`, `toAccountId`, `categoryId`, `subCategoryId`, `title`, `note`, `merchant`, `paymentMethod`, `receiptPath`, `occurredAt`, `recurringRuleId`, `smsQueueId`
5. `TransactionTags` — normalized tag rows linked via cascading FK to `Transactions`
6. `RecurringRules` — `frequency`, `intervalCount`, `nextDueAt`, `totalInstallments`, `completedInstallments`, `autoPost`, `reminderDaysBefore`, `isActive`, `subCategoryId`
7. `Debts` — `personName`, `personPhone`, `direction` (`lent`/`borrowed`), `principalPaise`, `remainingPaise`, `dueAt`, `status`
8. `DebtSettlements` — partial/full settlement records linked to `Debts`, `Accounts`, and `Transactions`
9. `Budgets` — unique `(categoryId, monthKey)` monthly spending caps with `alertThresholdPercent`
10. `SavingsGoals` — `name`, `targetPaise`, `savedPaise`, `linkedAccountId`, `targetDate`, `isCompleted`
11. `GoalContributions` — goal contribution history linked to `SavingsGoals`, `Accounts`, and `Transactions`
12. `SmsQueue` — `sender`, `rawBody`, `receivedAt`, `parsedType`, `parsedAmountPaise`, `parsedMerchant`, `parsedAccountLastFour`, `subCategoryId`, `status`, `smsHash` (unique)
13. `AppSettings` — singleton (`id = 1`) persisting `themeMode`, `defaultAccountId`, `pinEnabled`, `biometricEnabled`, `autoLockSeconds`, `screenshotProtection`, `smsAutoDetectEnabled`, `budgetAlertsEnabled`, and `recurringRemindersEnabled`

---

## Native Android Architecture

- **`applicationId` / Namespace:** `com.rupeeledger.app` (`minSdk = 24`, `compileSdk = 37`, Java 17 + Core Library Desugaring enabled).
- **`MainActivity.kt`:** Extends `FlutterFragmentActivity` (required for `local_auth`) and exposes:
  - `MethodChannel("com.rupeeledger.app/sms_methods")`: `hasSmsPermission`, `requestSmsPermission`, `scanInbox`, `drainPendingBackgroundSms`
  - `EventChannel("com.rupeeledger.app/sms_events")`: streams live incoming SMS events while the app is open
  - `MethodChannel("com.rupeeledger.app/security")`: `setScreenshotProtection(enabled)` toggling `WindowManager.LayoutParams.FLAG_SECURE`
- **`SmsReceiver.kt`:** Captures `Telephony.SMS_RECEIVED` broadcasts, applies a local financial-keyword pre-filter, forwards live to Flutter or buffers into `SharedPreferences("rupeeledger_sms_buffer")` when the app is closed.
- **Deep Links:** `rupeeledger://quick-add?type=expense|income|transfer` routes directly into `QuickAddScreen` (passing through `LockScreen` first if PIN/biometric lock is enabled).

---

## Getting Started

### Prerequisites
- Flutter SDK `3.50+` (Dart `3.14+`)
- Android Studio / Android SDK (`minSdk 24`, `compileSdk 37`)
- Java 17+ (bundled with Android Studio JBR works out of the box)

### Install Dependencies & Generate Drift Code
```powershell
cd "c:\Users\Atul\Desktop\App Developmnt\rupeeledger"
flutter pub get
dart run build_runner build --delete-conflicting-outputs
```

### Run on Emulator or Physical Device
```powershell
flutter devices
flutter run -d <device_id>
```

---

## Verification & Builds

Run static analysis, all 58 unit/widget/audit tests, and APK builds:

```powershell
# Static analyzer (0 errors, 0 warnings)
flutter analyze --no-fatal-infos

# Unit, widget & design/manifest audit tests (58 tests across 6 suites)
flutter test

# Build Debug APK -> build\app\outputs\flutter-apk\app-debug.apk
flutter build apk --debug

# Build Release APK -> build\app\outputs\flutter-apk\app-release.apk
flutter build apk --release
```

### Install Release APK on a Connected Android Phone
```powershell
adb install -r "build\app\outputs\flutter-apk\app-release.apk"
```

### Simulating Bank/UPI SMS on an Android Emulator
Open the emulator's **Extended Controls (`...`) → Phone → Send Message** (or run `adb emu sms send`):
```text
Rs.450.00 debited from A/c XX1234 on 28-11-26 via UPI to SWIGGY. Ref No 412345678901. Avl Bal Rs.12,400.00
```
Then open **SMS Inbox** inside the app to approve or dismiss the detected transaction.
