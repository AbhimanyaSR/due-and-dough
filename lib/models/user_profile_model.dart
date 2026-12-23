/// Supported currencies in Due and Dough (INR default).
const List<String> kSupportedCurrencies = [
  'INR',
  'USD',
  'EUR',
  'GBP',
  'AED',
  'SGD',
  'CAD',
  'AUD',
];

const List<String> kSupportedLanguages = [
  'English',
  'Hindi',
  'Tamil',
  'Telugu',
  'Kannada',
  'Marathi',
  'Bengali',
];

const List<String> kSupportedCountries = [
  'India',
  'United States',
  'United Kingdom',
  'United Arab Emirates',
  'Singapore',
  'Canada',
  'Australia',
  'Other',
];

/// Represents an authenticated user's profile stored in `public.profiles`.
class UserProfile {
  final String id;
  final String userId;
  final String fullName;
  final String email;
  final String mobileNumber;
  final DateTime? dateOfBirth;
  final String country;
  final String currency;
  final String language;
  final String? avatarUrl;
  final String? avatarPath;
  final bool onboardingCompleted;

  const UserProfile({
    required this.id,
    required this.userId,
    required this.fullName,
    required this.email,
    this.mobileNumber = '',
    this.dateOfBirth,
    this.country = 'India',
    this.currency = 'INR',
    this.language = 'English',
    this.avatarUrl,
    this.avatarPath,
    this.onboardingCompleted = false,
  });

  String get initials {
    final clean = fullName.trim();
    if (clean.isEmpty) {
      return email.isNotEmpty ? email[0].toUpperCase() : 'D';
    }
    final parts = clean.split(RegExp(r'\s+'));
    if (parts.length == 1) return parts[0][0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  UserProfile copyWith({
    String? id,
    String? userId,
    String? fullName,
    String? email,
    String? mobileNumber,
    DateTime? dateOfBirth,
    bool clearDateOfBirth = false,
    String? country,
    String? currency,
    String? language,
    String? avatarUrl,
    String? avatarPath,
    bool clearAvatar = false,
    bool? onboardingCompleted,
  }) {
    return UserProfile(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      fullName: fullName ?? this.fullName,
      email: email ?? this.email,
      mobileNumber: mobileNumber ?? this.mobileNumber,
      dateOfBirth: clearDateOfBirth ? null : (dateOfBirth ?? this.dateOfBirth),
      country: country ?? this.country,
      currency: currency ?? this.currency,
      language: language ?? this.language,
      avatarUrl: clearAvatar ? null : (avatarUrl ?? this.avatarUrl),
      avatarPath: clearAvatar ? null : (avatarPath ?? this.avatarPath),
      onboardingCompleted: onboardingCompleted ?? this.onboardingCompleted,
    );
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawDob = json['date_of_birth']?.toString() ?? '';
    return UserProfile(
      id: json['id']?.toString() ?? '',
      userId: json['user_id']?.toString() ?? json['id']?.toString() ?? '',
      fullName: json['full_name']?.toString() ?? '',
      email: json['email']?.toString() ?? '',
      mobileNumber: json['mobile_number']?.toString() ?? '',
      dateOfBirth: rawDob.isNotEmpty ? DateTime.tryParse(rawDob) : null,
      country: (json['country']?.toString().trim().isNotEmpty ?? false)
          ? json['country'].toString()
          : 'India',
      currency: (json['currency']?.toString().trim().isNotEmpty ?? false)
          ? json['currency'].toString()
          : 'INR',
      language: (json['language']?.toString().trim().isNotEmpty ?? false)
          ? json['language'].toString()
          : 'English',
      avatarUrl: json['avatar_url']?.toString(),
      avatarPath: json['avatar_path']?.toString(),
      onboardingCompleted: json['onboarding_completed'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toUpdateJson() => {
    'full_name': fullName.trim(),
    'email': email.trim(),
    'mobile_number': mobileNumber.trim(),
    'date_of_birth': dateOfBirth != null
        ? '${dateOfBirth!.year.toString().padLeft(4, '0')}-${dateOfBirth!.month.toString().padLeft(2, '0')}-${dateOfBirth!.day.toString().padLeft(2, '0')}'
        : null,
    'country': country.trim(),
    'currency': currency.trim(),
    'language': language.trim(),
    'avatar_url': avatarUrl,
    'avatar_path': avatarPath,
    'onboarding_completed': onboardingCompleted,
  };
}

enum WalletType { cash, bank, upi, card, other }

extension WalletTypeX on WalletType {
  String get dbValue => name;

  String get label {
    switch (this) {
      case WalletType.cash:
        return 'Cash Wallet';
      case WalletType.bank:
        return 'Bank Account';
      case WalletType.upi:
        return 'UPI';
      case WalletType.card:
        return 'Card';
      case WalletType.other:
        return 'Other';
    }
  }
}

class WalletSetupItem {
  final String name;
  final WalletType type;
  final double openingBalance;

  const WalletSetupItem({
    required this.name,
    required this.type,
    this.openingBalance = 0.0,
  });
}

class OnboardingSetupData {
  final List<WalletSetupItem> wallets;
  final double? monthlyIncomeTarget;
  final double? monthlyBudgetLimit;
  final String? savingsGoalTitle;
  final double? savingsGoalTarget;
  final String currency;

  const OnboardingSetupData({
    this.wallets = const [],
    this.monthlyIncomeTarget,
    this.monthlyBudgetLimit,
    this.savingsGoalTitle,
    this.savingsGoalTarget,
    this.currency = 'INR',
  });
}
