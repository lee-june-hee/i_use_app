enum WageType { hourly, daily, weekly, monthly }

enum CurrencyType { krw, usd, jpy, eur }

extension CurrencyTypeExt on CurrencyType {
  String get code {
    switch (this) {
      case CurrencyType.krw:
        return 'KRW';
      case CurrencyType.usd:
        return 'USD';
      case CurrencyType.jpy:
        return 'JPY';
      case CurrencyType.eur:
        return 'EUR';
    }
  }

  String get label {
    switch (this) {
      case CurrencyType.krw:
        return '원(₩)';
      case CurrencyType.usd:
        return '달러(\$)';
      case CurrencyType.jpy:
        return '엔(¥)';
      case CurrencyType.eur:
        return '유로(€)';
    }
  }

  String get symbol {
    switch (this) {
      case CurrencyType.krw:
        return '₩';
      case CurrencyType.usd:
        return '\$';
      case CurrencyType.jpy:
        return '¥';
      case CurrencyType.eur:
        return '€';
    }
  }

  // 원화 기준 참고 환율 (오프라인 환경에서도 즉시 계산)
  double get toKrwRate {
    switch (this) {
      case CurrencyType.krw:
        return 1.0;
      case CurrencyType.usd:
        return 1400.0;
      case CurrencyType.jpy:
        return 9.2;
      case CurrencyType.eur:
        return 1500.0;
    }
  }

  bool get allowDecimal => this == CurrencyType.usd || this == CurrencyType.eur;

  int convertToKrw(double amount) => (amount * toKrwRate).round();

  String formatOriginal(double amount) {
    final text = allowDecimal && amount % 1 != 0
        ? amount.toStringAsFixed(2)
        : amount.round().toString();
    return '$symbol$text';
  }
}

class WageSettings {
  WageType type;
  int amount; // 입력한 금액 (원)
  double hoursPerDay; // 하루 근무 시간
  double daysPerWeek; // 주 근무 일수 (주급용)
  double daysPerMonth; // 월 근무 일수 (월급용)

  WageSettings({
    this.type = WageType.hourly,
    this.amount = 10030,
    this.hoursPerDay = 8.0,
    this.daysPerWeek = 5.0,
    this.daysPerMonth = 20.0,
  });

  double get effectiveHourlyWage {
    if (amount <= 0) return 10030;
    final safeHours = hoursPerDay <= 0 ? 8.0 : hoursPerDay;
    switch (type) {
      case WageType.hourly:
        return amount.toDouble();
      case WageType.daily:
        return amount / safeHours;
      case WageType.weekly:
        final safeWeekDays = daysPerWeek <= 0 ? 5.0 : daysPerWeek;
        return amount / (safeWeekDays * safeHours);
      case WageType.monthly:
        final safeMonthDays = daysPerMonth <= 0 ? 20.0 : daysPerMonth;
        return amount / (safeMonthDays * safeHours);
    }
  }

  String get typeLabel {
    switch (type) {
      case WageType.hourly:
        return '시급';
      case WageType.daily:
        return '일급';
      case WageType.weekly:
        return '주급';
      case WageType.monthly:
        return '월급';
    }
  }

  String formatLaborTime(int priceKrw) {
    if (priceKrw <= 0) return '0분치 노동';
    final totalMinutes = ((priceKrw / effectiveHourlyWage) * 60).round();
    final totalHours = totalMinutes ~/ 60;
    final mins = totalMinutes % 60;

    final dayHours = (type == WageType.hourly || hoursPerDay <= 0)
        ? 8
        : hoursPerDay.round().clamp(1, 24);

    if (totalHours >= dayHours) {
      final days = totalHours ~/ dayHours;
      final remHours = totalHours % dayHours;
      if (remHours == 0) {
        return '$days일치 노동 (약 $totalHours시간)';
      }
      return '$days일 $remHours시간치 노동 (약 $totalHours시간)';
    }

    if (totalHours == 0) {
      return '$mins분치 노동';
    }
    if (mins == 0) {
      return '$totalHours시간치 노동';
    }
    return '$totalHours시간 $mins분치 노동';
  }

  Map<String, dynamic> toJson() => {
    'type': type.index,
    'amount': amount,
    'hoursPerDay': hoursPerDay,
    'daysPerWeek': daysPerWeek,
    'daysPerMonth': daysPerMonth,
  };

  factory WageSettings.fromJson(Map<String, dynamic> json) => WageSettings(
    type: WageType.values[(json['type'] as int?) ?? 0],
    amount: (json['amount'] as int?) ?? 10030,
    hoursPerDay: ((json['hoursPerDay'] as num?) ?? 8.0).toDouble(),
    daysPerWeek: ((json['daysPerWeek'] as num?) ?? 5.0).toDouble(),
    daysPerMonth: ((json['daysPerMonth'] as num?) ?? 20.0).toDouble(),
  );
}

class SpendingItem {
  final String id;
  final String name;
  final int price; // 원화 환산 금액 (총 방어/포기 금액 합산용)
  final String? originalPriceText; // 외화 입력 시 원본 표기 (예: $50, ¥5000)
  final String laborText;
  final DateTime unlockAt;
  final int cooldownSeconds;
  bool isDefended; // true: 방어(절약) 성공
  bool isBought; // true: 방어 포기(결국 구매함)
  DateTime? resolvedAt; // 방어 완료·구매 확정 시각 (주간/월간 통계 기준)

  SpendingItem({
    required this.id,
    required this.name,
    required this.price,
    this.originalPriceText,
    required this.laborText,
    required this.unlockAt,
    required this.cooldownSeconds,
    this.isDefended = false,
    this.isBought = false,
    this.resolvedAt,
  });

  // 구버전 데이터 호환: resolvedAt이 없으면 unlockAt을 기준 날짜로 사용
  DateTime get statsDate => resolvedAt ?? unlockAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'price': price,
    'originalPriceText': originalPriceText,
    'laborText': laborText,
    'unlockAt': unlockAt.toIso8601String(),
    'cooldownSeconds': cooldownSeconds,
    'isDefended': isDefended,
    'isBought': isBought,
    'resolvedAt': resolvedAt?.toIso8601String(),
  };

  factory SpendingItem.fromJson(Map<String, dynamic> json) => SpendingItem(
    id: json['id'] as String,
    name: json['name'] as String,
    price: json['price'] as int,
    originalPriceText: json['originalPriceText'] as String?,
    laborText: json['laborText'] as String,
    unlockAt: DateTime.parse(json['unlockAt'] as String),
    cooldownSeconds: (json['cooldownSeconds'] as int?) ?? 86400,
    isDefended: (json['isDefended'] as bool?) ?? false,
    isBought: (json['isBought'] as bool?) ?? false,
    resolvedAt: json['resolvedAt'] != null
        ? DateTime.tryParse(json['resolvedAt'] as String)
        : null,
  );
}
