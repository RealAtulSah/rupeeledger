import 'package:flutter/material.dart';
import 'package:rupeeledger/core/database/tables.dart';

/// Named Material icon registry for categories and accounts.
///
/// Maps persisted string keys (including all seeded IDs in `seed_data.dart`)
/// to flat Material icons without external icon packages.
class AppIconRegistry {
  AppIconRegistry._();

  static const Map<String, IconData> _icons = {
    // Accounts
    'payments': Icons.payments_outlined,
    'account_balance': Icons.account_balance_outlined,
    'account_balance_wallet': Icons.account_balance_wallet_outlined,
    'credit_card': Icons.credit_card_outlined,
    'qr_code_2': Icons.qr_code_2_outlined,
    'savings': Icons.savings_outlined,
    'wallet': Icons.wallet_outlined,
    // Expense categories
    'restaurant': Icons.restaurant_outlined,
    'shopping_basket': Icons.shopping_basket_outlined,
    'directions_car': Icons.directions_car_outlined,
    'home': Icons.home_outlined,
    'receipt_long': Icons.receipt_long_outlined,
    'shopping_bag': Icons.shopping_bag_outlined,
    'medical_services': Icons.medical_services_outlined,
    'school': Icons.school_outlined,
    'credit_score': Icons.credit_score_outlined,
    'movie': Icons.movie_outlined,
    'redeem': Icons.redeem_outlined,
    'more_horiz': Icons.more_horiz_outlined,
    // Income categories
    'work': Icons.work_outlined,
    'storefront': Icons.storefront_outlined,
    'trending_up': Icons.trending_up_outlined,
    'currency_rupee': Icons.currency_rupee_outlined,
    'card_giftcard': Icons.card_giftcard_outlined,
    'add_circle_outline': Icons.add_circle_outline,
    // Additional flat icons for user-created categories
    'local_cafe': Icons.local_cafe_outlined,
    'flight': Icons.flight_outlined,
    'fitness_center': Icons.fitness_center_outlined,
    'pets': Icons.pets_outlined,
    'bolt': Icons.bolt_outlined,
    'wifi': Icons.wifi_outlined,
    'phone_android': Icons.phone_android_outlined,
    'build': Icons.build_outlined,
    'commute': Icons.commute_outlined,
    'local_gas_station': Icons.local_gas_station_outlined,
    'subscriptions': Icons.subscriptions_outlined,
    'child_care': Icons.child_care_outlined,
    'volunteer_activism': Icons.volunteer_activism_outlined,
    'category': Icons.category_outlined,
  };

  static const List<String> selectableCategoryIcons = [
    'restaurant',
    'shopping_basket',
    'directions_car',
    'home',
    'receipt_long',
    'shopping_bag',
    'medical_services',
    'school',
    'credit_score',
    'movie',
    'redeem',
    'local_cafe',
    'flight',
    'fitness_center',
    'pets',
    'bolt',
    'wifi',
    'phone_android',
    'build',
    'commute',
    'local_gas_station',
    'subscriptions',
    'child_care',
    'volunteer_activism',
    'work',
    'storefront',
    'trending_up',
    'currency_rupee',
    'card_giftcard',
    'savings',
    'category',
    'more_horiz',
  ];

  static const List<String> selectableAccountIcons = [
    'account_balance',
    'qr_code_2',
    'payments',
    'credit_card',
    'account_balance_wallet',
    'savings',
    'wallet',
  ];

  static IconData resolve(String? name, {IconData fallback = Icons.category_outlined}) {
    if (name == null || name.isEmpty) return fallback;
    return _icons[name] ?? fallback;
  }

  static String defaultIconForAccountType(String type) {
    switch (type) {
      case AccountTypes.cash:
        return 'payments';
      case AccountTypes.bank:
        return 'account_balance';
      case AccountTypes.upi:
        return 'qr_code_2';
      case AccountTypes.creditCard:
        return 'credit_card';
      case AccountTypes.wallet:
        return 'account_balance_wallet';
      default:
        return 'account_balance_wallet';
    }
  }

  static String labelForAccountType(String type) {
    switch (type) {
      case AccountTypes.cash:
        return 'Cash';
      case AccountTypes.bank:
        return 'Bank';
      case AccountTypes.upi:
        return 'UPI';
      case AccountTypes.creditCard:
        return 'Credit Card';
      case AccountTypes.wallet:
        return 'Wallet';
      default:
        return type;
    }
  }
}
