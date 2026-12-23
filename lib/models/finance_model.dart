class IncomeEntry {
  final String id;
  final String title;
  final double amount;
  final DateTime date;
  final String? walletId;
  final String? walletName;

  IncomeEntry({
    required this.id,
    required this.title,
    required this.amount,
    required this.date,
    this.walletId,
    this.walletName,
  });

  factory IncomeEntry.fromJson(Map<String, dynamic> json) => IncomeEntry(
    id: json['id'] ?? '',
    title: json['title'] ?? 'Income',
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    date: DateTime.tryParse(json['date'] ?? '') ?? DateTime.now(),
    walletId: json['walletId']?.toString(),
    walletName: json['walletName']?.toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'amount': amount,
    'date': date.toIso8601String(),
    if (walletId != null) 'walletId': walletId,
    if (walletName != null) 'walletName': walletName,
  };
}

class ExpenseEntry {
  final String id;
  final String title;
  final String category;
  final double amount;
  final DateTime date;
  final String? walletId;
  final String? walletName;

  ExpenseEntry({
    required this.id,
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    this.walletId,
    this.walletName,
  });

  factory ExpenseEntry.fromJson(Map<String, dynamic> json) => ExpenseEntry(
    id: json['id'] ?? '',
    title: json['title'] ?? 'Expense',
    category: json['category'] ?? 'Other',
    amount: (json['amount'] as num?)?.toDouble() ?? 0,
    date: DateTime.tryParse(json['date'] ?? '') ?? DateTime.now(),
    walletId: json['walletId']?.toString(),
    walletName: json['walletName']?.toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'category': category,
    'amount': amount,
    'date': date.toIso8601String(),
    if (walletId != null) 'walletId': walletId,
    if (walletName != null) 'walletName': walletName,
  };
}
