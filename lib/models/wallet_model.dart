import 'package:todo_app/models/borrowed_money_model.dart';
import 'package:todo_app/models/user_profile_model.dart';

/// Represents a user's wallet or bank account stored in `public.wallets`
/// and cached locally in `GetStorage`.
class WalletAccount {
  final String id;
  final String? userId;
  final String name;
  final WalletType type;
  final double openingBalance;
  final double currentBalance;
  final String currency;
  final bool isPrimary;
  final DateTime createdAt;
  final DateTime updatedAt;
  final bool pendingSync;

  WalletAccount({
    required this.id,
    this.userId,
    required this.name,
    required this.type,
    this.openingBalance = 0.0,
    double? currentBalance,
    this.currency = 'INR',
    this.isPrimary = false,
    DateTime? createdAt,
    DateTime? updatedAt,
    this.pendingSync = false,
  }) : currentBalance = roundCurrency(currentBalance ?? openingBalance),
       createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  /// Normalized key used to avoid duplicate wallets across onboarding retries.
  String get dedupeKey => '${name.trim().toLowerCase()}::${type.dbValue}';

  WalletAccount copyWith({
    String? id,
    String? userId,
    String? name,
    WalletType? type,
    double? openingBalance,
    double? currentBalance,
    String? currency,
    bool? isPrimary,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool? pendingSync,
  }) {
    return WalletAccount(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      name: name ?? this.name,
      type: type ?? this.type,
      openingBalance: openingBalance != null
          ? roundCurrency(openingBalance)
          : this.openingBalance,
      currentBalance: currentBalance != null
          ? roundCurrency(currentBalance)
          : this.currentBalance,
      currency: currency ?? this.currency,
      isPrimary: isPrimary ?? this.isPrimary,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      pendingSync: pendingSync ?? this.pendingSync,
    );
  }

  static WalletType parseWalletType(dynamic raw) {
    final value = raw?.toString().trim().toLowerCase() ?? 'cash';
    return WalletType.values.firstWhere(
      (t) => t.dbValue == value,
      orElse: () => WalletType.other,
    );
  }

  factory WalletAccount.fromJson(Map<String, dynamic> json) {
    final opening = roundCurrency(
      (json['opening_balance'] as num?)?.toDouble() ??
          (json['openingBalance'] as num?)?.toDouble() ??
          0.0,
    );
    final current = roundCurrency(
      (json['current_balance'] as num?)?.toDouble() ??
          (json['currentBalance'] as num?)?.toDouble() ??
          opening,
    );

    return WalletAccount(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? json['userId']?.toString(),
      name: json['name']?.toString() ?? 'Wallet',
      type: parseWalletType(json['wallet_type'] ?? json['type']),
      openingBalance: opening,
      currentBalance: current,
      currency: (json['currency']?.toString().trim().isNotEmpty ?? false)
          ? json['currency'].toString()
          : 'INR',
      isPrimary:
          (json['is_primary'] as bool?) ??
          (json['isPrimary'] as bool?) ??
          false,
      createdAt:
          DateTime.tryParse(
            (json['created_at'] ?? json['createdAt'])?.toString() ?? '',
          ) ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(
            (json['updated_at'] ?? json['updatedAt'])?.toString() ?? '',
          ) ??
          DateTime.now(),
      pendingSync: json['pendingSync'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'name': name.trim(),
    'wallet_type': type.dbValue,
    'opening_balance': roundCurrency(openingBalance),
    'current_balance': roundCurrency(currentBalance),
    'currency': currency,
    'is_primary': isPrimary,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'pendingSync': pendingSync,
  };

  Map<String, dynamic> toSupabaseUpsertJson(String ownerUserId) {
    final map = <String, dynamic>{
      'user_id': ownerUserId,
      'name': name.trim(),
      'wallet_type': type.dbValue,
      'opening_balance': roundCurrency(openingBalance),
      'current_balance': roundCurrency(currentBalance),
      'currency': currency,
      'is_primary': isPrimary,
    };
    if (_isUuid(id)) {
      map['id'] = id;
    }
    return map;
  }

  static bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);
}
