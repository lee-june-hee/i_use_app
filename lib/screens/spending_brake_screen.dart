import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:i_use_app/models/spending_models.dart';
import 'package:i_use_app/responsive/breakpoint.dart';
import 'package:i_use_app/responsive/responsive_center.dart';
import 'package:i_use_app/services/exchange_rate_service.dart';
import 'package:i_use_app/services/receipt_ocr_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SpendingBrakeScreen extends StatefulWidget {
  const SpendingBrakeScreen({super.key});

  @override
  State<SpendingBrakeScreen> createState() => _SpendingBrakeScreenState();
}

class _SpendingBrakeScreenState extends State<SpendingBrakeScreen> {
  static const String _wageKey = 'spending_wage_settings';
  static const String _itemsKey = 'spending_items_list';
  static const String _savedTotalKey = 'dashboard_spending_saved';

  final ReceiptOcrService _ocrService = ReceiptOcrService();
  final ExchangeRateService _exchangeRateService = ExchangeRateService();

  WageSettings _wage = WageSettings();
  List<SpendingItem> _items = [];
  Timer? _ticker;

  // 실시간/캐시 환율 상태
  Map<CurrencyType, double> _exchangeRates = ExchangeRateService.defaultRates;
  bool _isOfflineRate = true;
  String? _rateUpdatedAt;

  @override
  void initState() {
    super.initState();
    _loadData();
    _loadExchangeRates();
    // 0.1초마다 게이지와 잔여 쿨타임을 부드럽게 갱신 (봉인 항목이 있을 때만 화면 리빌드)
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      _checkExpiredCooldowns();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _loadExchangeRates() async {
    final result = await _exchangeRateService.fetchRates();
    if (!mounted) return;
    setState(() {
      _exchangeRates = result.rates;
      _isOfflineRate = result.isOfflineCache;
      _rateUpdatedAt = result.updatedAt;
    });
  }

  int _convertToKrw(CurrencyType currency, double amount) {
    final rate = _exchangeRates[currency] ?? currency.toKrwRate;
    return (amount * rate).round();
  }

  String _formatRateHint(CurrencyType currency) {
    final rate = _exchangeRates[currency] ?? currency.toKrwRate;
    final unitText = currency == CurrencyType.jpy
        ? '100¥ ≈ ${_formatWon((rate * 100).round())}'
        : '1${currency.symbol} ≈ ${_formatWon(rate.round())}';
    final sourceText = _isOfflineRate
        ? (_rateUpdatedAt != null ? '저장 환율 $_rateUpdatedAt' : '기본 환율')
        : '실시간 $_rateUpdatedAt';
    return '$unitText · $sourceText';
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final wageStr = prefs.getString(_wageKey);
    final itemsStr = prefs.getString(_itemsKey);

    if (wageStr != null) {
      _wage = WageSettings.fromJson(
        jsonDecode(wageStr) as Map<String, dynamic>,
      );
    }

    if (itemsStr != null) {
      final decoded = jsonDecode(itemsStr) as List<dynamic>;
      _items = decoded
          .map((e) => SpendingItem.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    _checkExpiredCooldowns(showNotice: false);
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_wageKey, jsonEncode(_wage.toJson()));
    await prefs.setString(
      _itemsKey,
      jsonEncode(_items.map((e) => e.toJson()).toList()),
    );
    await prefs.setInt(_savedTotalKey, _totalDefendedAmount);
  }

  // 총 방어(절약) 금액
  int get _totalDefendedAmount {
    int sum = 0;
    for (final item in _items) {
      if (item.isDefended) sum += item.price;
    }
    return sum;
  }

  // 이번 주(월요일 00:00~) 방어 금액 및 건수
  DateTime get _startOfThisWeek {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return today.subtract(Duration(days: now.weekday - 1));
  }

  // 이번 달(1일 00:00~) 방어 금액 및 건수
  DateTime get _startOfThisMonth {
    final now = DateTime.now();
    return DateTime(now.year, now.month, 1);
  }

  int get _weeklyDefendedAmount {
    final start = _startOfThisWeek;
    int sum = 0;
    for (final item in _items) {
      if (item.isDefended && !item.statsDate.isBefore(start)) {
        sum += item.price;
      }
    }
    return sum;
  }

  int get _weeklyDefendedCount {
    final start = _startOfThisWeek;
    return _items
        .where((item) => item.isDefended && !item.statsDate.isBefore(start))
        .length;
  }

  int get _monthlyDefendedAmount {
    final start = _startOfThisMonth;
    int sum = 0;
    for (final item in _items) {
      if (item.isDefended && !item.statsDate.isBefore(start)) {
        sum += item.price;
      }
    }
    return sum;
  }

  int get _monthlyDefendedCount {
    final start = _startOfThisMonth;
    return _items
        .where((item) => item.isDefended && !item.statsDate.isBefore(start))
        .length;
  }

  // 총 방어 포기(결국 구매) 금액
  int get _totalBoughtAmount {
    int sum = 0;
    for (final item in _items) {
      if (item.isBought) sum += item.price;
    }
    return sum;
  }

  // 쿨타임 만료 시 자동으로 방어(절약) 금액에 합산
  void _checkExpiredCooldowns({bool showNotice = true}) {
    final now = DateTime.now();
    final newlyDefended = <String>[];
    bool hasLockedItems = false;

    for (final item in _items) {
      if (!item.isDefended && !item.isBought) {
        if (!now.isBefore(item.unlockAt)) {
          item.isDefended = true;
          item.resolvedAt = now;
          newlyDefended.add(item.name);
        } else {
          hasLockedItems = true;
        }
      }
    }

    if (newlyDefended.isNotEmpty) {
      _saveData();
      if (showNotice && mounted) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '쿨타임 완료! "${newlyDefended.join(', ')}" 방어 금액에 합산되었습니다.',
            ),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }

    if (mounted && (hasLockedItems || newlyDefended.isNotEmpty)) {
      setState(() {});
    }
  }

  String _formatWon(int value) {
    final str = value.toString();
    final buffer = StringBuffer();
    for (int i = 0; i < str.length; i++) {
      final reverseIdx = str.length - i;
      buffer.write(str[i]);
      if (reverseIdx > 1 && reverseIdx % 3 == 1) {
        buffer.write(',');
      }
    }
    return '${buffer.toString()}원';
  }

  String _formatShortDate(DateTime dt) {
    final local = dt.toLocal();
    return '${local.month}/${local.day}';
  }

  String _formatRemaining(DateTime unlockAt) {
    final diffMs = unlockAt.difference(DateTime.now()).inMilliseconds;
    if (diffMs <= 0) return '00:00:00';
    final totalSecs = (diffMs / 1000).ceil();
    final hours = (totalSecs ~/ 3600).toString().padLeft(2, '0');
    final mins = ((totalSecs % 3600) ~/ 60).toString().padLeft(2, '0');
    final secs = (totalSecs % 60).toString().padLeft(2, '0');
    return '$hours:$mins:$secs 남음';
  }

  // 경과 비율 계산 (0.0 -> 1.0으로 차오름)
  double _calculateCooldownProgress(SpendingItem item) {
    final totalMs = item.cooldownSeconds * 1000;
    if (totalMs <= 0) return 1.0;
    final remainingMs = item.unlockAt.difference(DateTime.now()).inMilliseconds;
    return (1.0 - (remainingMs / totalMs)).clamp(0.0, 1.0);
  }

  String _buildWageSummaryText() {
    final hourlyStr = _formatWon(_wage.effectiveHourlyWage.round());
    switch (_wage.type) {
      case WageType.hourly:
        return '시급 ${_formatWon(_wage.amount)} 기준';
      case WageType.daily:
        return '일급 ${_formatWon(_wage.amount)} (일 ${_wage.hoursPerDay.toStringAsFixed(0)}시간) → 시급 약 $hourlyStr';
      case WageType.weekly:
        return '주급 ${_formatWon(_wage.amount)} (주 ${_wage.daysPerWeek.toStringAsFixed(0)}일·${_wage.hoursPerDay.toStringAsFixed(0)}h) → 시급 약 $hourlyStr';
      case WageType.monthly:
        return '월급 ${_formatWon(_wage.amount)} (월 ${_wage.daysPerMonth.toStringAsFixed(0)}일·${_wage.hoursPerDay.toStringAsFixed(0)}h) → 시급 약 $hourlyStr';
    }
  }

  // 급여 상세 설정 다이얼로그 (시급 / 일급 / 주급 / 월급)
  void _showWageSettingsDialog() {
    WageType selectedType = _wage.type;
    final amountController = TextEditingController(
      text: _wage.amount.toString(),
    );
    final hoursController = TextEditingController(
      text: _wage.hoursPerDay.toStringAsFixed(0),
    );
    final weekDaysController = TextEditingController(
      text: _wage.daysPerWeek.toStringAsFixed(0),
    );
    final monthDaysController = TextEditingController(
      text: _wage.daysPerMonth.toStringAsFixed(0),
    );

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final previewWage = WageSettings(
              type: selectedType,
              amount:
                  int.tryParse(amountController.text.replaceAll(',', '')) ?? 0,
              hoursPerDay: double.tryParse(hoursController.text) ?? 8.0,
              daysPerWeek: double.tryParse(weekDaysController.text) ?? 5.0,
              daysPerMonth: double.tryParse(monthDaysController.text) ?? 20.0,
            );

            return AlertDialog(
              title: const Text('내 급여 상세 설정'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 6,
                      children: WageType.values.map((type) {
                        final label = WageSettings(type: type).typeLabel;
                        return ChoiceChip(
                          label: Text(label),
                          selected: selectedType == type,
                          onSelected: (_) {
                            setDialogState(() => selectedType = type);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: amountController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: '${previewWage.typeLabel} 금액 (원)',
                        hintText: selectedType == WageType.monthly
                            ? '예: 2500000'
                            : '예: 10030',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    if (selectedType == WageType.weekly) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: weekDaysController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setDialogState(() {}),
                        decoration: const InputDecoration(
                          labelText: '일주일에 며칠 일하나요? (일)',
                          hintText: '예: 5',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    if (selectedType == WageType.monthly) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: monthDaysController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setDialogState(() {}),
                        decoration: const InputDecoration(
                          labelText: '한 달에 며칠 일하나요? (일)',
                          hintText: '예: 20',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    if (selectedType != WageType.hourly) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: hoursController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setDialogState(() {}),
                        decoration: const InputDecoration(
                          labelText: '하루에 몇 시간 일하나요? (시간)',
                          hintText: '예: 8',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '환산 시급: 약 ${_formatWon(previewWage.effectiveHourlyWage.round())} / 시간',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.teal,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () {
                    final parsedAmount =
                        int.tryParse(
                          amountController.text.replaceAll(',', ''),
                        ) ??
                        0;
                    if (parsedAmount <= 0) return;

                    setState(() {
                      _wage = WageSettings(
                        type: selectedType,
                        amount: parsedAmount,
                        hoursPerDay:
                            double.tryParse(hoursController.text) ?? 8.0,
                        daysPerWeek:
                            double.tryParse(weekDaysController.text) ?? 5.0,
                        daysPerMonth:
                            double.tryParse(monthDaysController.text) ?? 20.0,
                      );
                    });
                    _saveData();
                    Navigator.pop(context);
                  },
                  child: const Text('저장'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // 물품 봉인 추가 다이얼로그 (직접 입력 + 사진 자동 인식 + 다중 통화 + 실시간 환율)
  void _showAddSpendingDialog() {
    final nameController = TextEditingController();
    final priceController = TextEditingController();
    CurrencyType selectedCurrency = CurrencyType.krw;
    int selectedCooldownSec = 86400; // 기본 24시간
    bool isRecognizing = false;
    String? ocrMessage;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final rawAmount =
                double.tryParse(
                  priceController.text.replaceAll(',', '').trim(),
                ) ??
                0;
            final convertedKrw = _convertToKrw(selectedCurrency, rawAmount);

            Future<void> runOcr(ImageSource source) async {
              setDialogState(() {
                isRecognizing = true;
                ocrMessage = null;
              });

              final result = await _ocrService.pickAndRecognize(source);

              setDialogState(() {
                isRecognizing = false;
                if (result == null) return;
                if (result.errorMessage != null) {
                  ocrMessage = result.errorMessage;
                  return;
                }
                if (result.itemName != null && result.itemName!.isNotEmpty) {
                  nameController.text = result.itemName!;
                }
                if (result.price != null) {
                  selectedCurrency = result.currency;
                  priceController.text =
                      result.currency.allowDecimal && result.price! % 1 != 0
                      ? result.price!.toStringAsFixed(2)
                      : result.price!.round().toString();
                }
                ocrMessage = (result.itemName != null || result.price != null)
                    ? '사진에서 ${result.currency.label} 정보를 추출했습니다.'
                    : '가격이나 물품명을 찾지 못했습니다. 직접 입력해 주세요.';
              });
            }

            return AlertDialog(
              title: const Text('충동구매 금고 봉인'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                            ),
                            onPressed: isRecognizing
                                ? null
                                : () => runOcr(ImageSource.gallery),
                            icon: const Icon(
                              Icons.photo_library_outlined,
                              size: 16,
                            ),
                            label: const Text(
                              '갤러리 선택',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                            ),
                            onPressed: isRecognizing
                                ? null
                                : () => runOcr(ImageSource.camera),
                            icon: const Icon(
                              Icons.camera_alt_outlined,
                              size: 16,
                            ),
                            label: const Text(
                              '가격표 촬영',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (isRecognizing)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: LinearProgressIndicator(),
                      ),
                    if (ocrMessage != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          ocrMessage!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.teal,
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),

                    TextField(
                      controller: nameController,
                      decoration: const InputDecoration(
                        labelText: '물품명',
                        hintText: '예: 무선 헤드폰, 한정판 운동화',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),

                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: CurrencyType.values.map((c) {
                        return ChoiceChip(
                          label: Text(
                            c.label,
                            style: const TextStyle(fontSize: 12),
                          ),
                          visualDensity: VisualDensity.compact,
                          selected: selectedCurrency == c,
                          onSelected: (_) {
                            setDialogState(() => selectedCurrency = c);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),

                    TextField(
                      controller: priceController,
                      keyboardType: TextInputType.numberWithOptions(
                        decimal: selectedCurrency.allowDecimal,
                      ),
                      onChanged: (_) => setDialogState(() {}),
                      decoration: InputDecoration(
                        labelText: '가격 (${selectedCurrency.label})',
                        hintText: selectedCurrency == CurrencyType.krw
                            ? '예: 145000'
                            : selectedCurrency == CurrencyType.jpy
                            ? '예: 5000'
                            : '예: 49.99',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),

                    if (convertedKrw > 0)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.deepOrange.shade200),
                        ),
                        child: Column(
                          children: [
                            if (selectedCurrency != CurrencyType.krw) ...[
                              Text(
                                '약 ${_formatWon(convertedKrw)}',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                              Text(
                                _formatRateHint(selectedCurrency),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.black54,
                                ),
                              ),
                              const SizedBox(height: 4),
                            ],
                            Text(
                              '이 물건은 당신의\n${_wage.formatLaborTime(convertedKrw)}입니다.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.deepOrange,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 12),

                    const Text(
                      '쿨타임 봉인 시간',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      children: [
                        ChoiceChip(
                          label: const Text('24시간'),
                          selected: selectedCooldownSec == 86400,
                          onSelected: (_) =>
                              setDialogState(() => selectedCooldownSec = 86400),
                        ),
                        ChoiceChip(
                          label: const Text('48시간'),
                          selected: selectedCooldownSec == 172800,
                          onSelected: (_) => setDialogState(
                            () => selectedCooldownSec = 172800,
                          ),
                        ),
                        ChoiceChip(
                          label: const Text('3초 (시연)'),
                          selected: selectedCooldownSec == 3,
                          onSelected: (_) =>
                              setDialogState(() => selectedCooldownSec = 3),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () {
                    final name = nameController.text.trim();
                    if (name.isEmpty || convertedKrw <= 0) return;

                    final newItem = SpendingItem(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      name: name,
                      price: convertedKrw,
                      originalPriceText: selectedCurrency == CurrencyType.krw
                          ? null
                          : selectedCurrency.formatOriginal(rawAmount),
                      laborText: _wage.formatLaborTime(convertedKrw),
                      unlockAt: DateTime.now().add(
                        Duration(seconds: selectedCooldownSec),
                      ),
                      cooldownSeconds: selectedCooldownSec,
                    );

                    setState(() {
                      _items.insert(0, newItem);
                    });
                    _saveData();
                    Navigator.pop(context);
                  },
                  child: const Text('금고에 봉인'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // 쿨타임 중 즉시 구매 포기 -> 방어 금액 합산
  void _giveUpNow(SpendingItem item) {
    setState(() {
      item.isDefended = true;
      item.isBought = false;
      item.resolvedAt = DateTime.now();
    });
    _saveData();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"${item.name}" 구매 포기! ${_formatWon(item.price)} 방어 성공!'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // 결국 구매함 -> 총 방어 포기 금액 및 소모 노동 시간에 합산
  void _markAsBought(SpendingItem item) {
    setState(() {
      item.isDefended = false;
      item.isBought = true;
      item.resolvedAt = DateTime.now();
    });
    _saveData();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '"${item.name}" 구매 기록 (${_wage.formatLaborTime(item.price)} 소모)',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  // 기록 완전 삭제
  void _deleteItem(SpendingItem item) {
    setState(() {
      _items.remove(item);
    });
    _saveData();
  }

  @override
  Widget build(BuildContext context) {
    final lockedItems = _items
        .where((e) => !e.isDefended && !e.isBought)
        .toList();
    final defendedItems = _items.where((e) => e.isDefended).toList();
    final boughtItems = _items.where((e) => e.isBought).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('소비 브레이크'),
        actions: [
          TextButton.icon(
            onPressed: _showWageSettingsDialog,
            icon: const Icon(Icons.tune, size: 18),
            label: const Text('급여 설정'),
          ),
        ],
      ),
      body: ResponsiveCenter(
        maxContentWidth: Breakpoint.deskTop,
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. 상단 총 방어(절약) 금액 + 주간·월간 통계 카드
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.teal.shade700,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '총 방어(절약) 금액',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatWon(_totalDefendedAmount),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  // 주간 · 월간 방어 금액 통계 영역
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '이번 주 방어 ($_weeklyDefendedCount건)',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatWon(_weeklyDefendedAmount),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(width: 1, height: 28, color: Colors.white24),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '이번 달 방어 ($_monthlyDefendedCount건)',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 11,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatWon(_monthlyDefendedAmount),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: _showWageSettingsDialog,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _buildWageSummaryText(),
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        const Icon(Icons.edit, size: 14, color: Colors.white70),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // 2. 총 방어 포기(구매) 금액 + 소모한 노동 시간 카드
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.deepOrange.shade50,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.deepOrange.shade200),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '총 방어 포기(구매) 금액',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Colors.deepOrange.shade700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatWon(_totalBoughtAmount),
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Colors.deepOrange.shade900,
                        ),
                      ),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.deepOrange.shade200),
                    ),
                    child: Text(
                      _totalBoughtAmount > 0
                          ? '${_wage.formatLaborTime(_totalBoughtAmount)} 소모'
                          : '소모된 노동 없음',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: _totalBoughtAmount > 0
                            ? Colors.deepOrange
                            : Colors.black45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 3. 봉인 목록 + 방어 성공 기록 + 방어 포기 기록
            Expanded(
              child: _items.isEmpty
                  ? const Center(
                      child: Text(
                        '사고 싶은 물건이 생겼나요?\n우측 하단 + 버튼으로 금고에 봉인해 보세요.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black54),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.only(bottom: 80),
                      children: [
                        if (lockedItems.isNotEmpty) ...[
                          Text(
                            '쿨타임 금고 봉인 중 (${lockedItems.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...lockedItems.map(_buildLockedItemCard),
                          const SizedBox(height: 16),
                        ],
                        if (defendedItems.isNotEmpty) ...[
                          Text(
                            '방어 성공 기록 (${defendedItems.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: Colors.teal,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...defendedItems.map(_buildDefendedItemCard),
                          const SizedBox(height: 16),
                        ],
                        if (boughtItems.isNotEmpty) ...[
                          Text(
                            '방어 포기 (구매) 기록 (${boughtItems.length})',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: Colors.deepOrange,
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...boughtItems.map(_buildBoughtItemCard),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddSpendingDialog,
        tooltip: '물품 봉인 추가',
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildLockedItemCard(SpendingItem item) {
    final progress = _calculateCooldownProgress(item);
    final currentLaborText = _wage.formatLaborTime(item.price);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(14.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        item.name,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      item.originalPriceText != null
                          ? '${_formatWon(item.price)} (${item.originalPriceText})'
                          : _formatWon(item.price),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      currentLaborText,
                      style: const TextStyle(
                        color: Colors.deepOrange,
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _formatRemaining(item.unlockAt),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.deepOrange,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: () => _markAsBought(item),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: Colors.deepOrange.shade50,
                        foregroundColor: Colors.deepOrange,
                        side: BorderSide(color: Colors.deepOrange.shade200),
                      ),
                      child: const Text('구매'),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      onPressed: () => _giveUpNow(item),
                      child: const Text('포기'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          LinearProgressIndicator(
            value: progress,
            minHeight: 4,
            backgroundColor: Colors.orange.shade50,
            valueColor: const AlwaysStoppedAnimation<Color>(Colors.deepOrange),
          ),
        ],
      ),
    );
  }

  Widget _buildDefendedItemCard(SpendingItem item) {
    final priceLabel = item.originalPriceText != null
        ? '${_formatWon(item.price)} (${item.originalPriceText})'
        : _formatWon(item.price);
    final currentLaborText = _wage.formatLaborTime(item.price);
    final dateStr = _formatShortDate(item.statsDate);

    return Card(
      color: Colors.teal.shade50,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(Icons.verified_outlined, color: Colors.teal),
        title: Text(
          item.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$dateStr · $priceLabel 방어 완료'),
            const SizedBox(height: 2),
            Text(
              currentLaborText,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Colors.teal.shade800,
              ),
            ),
          ],
        ),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline, size: 20),
          onPressed: () => _deleteItem(item),
        ),
      ),
    );
  }

  Widget _buildBoughtItemCard(SpendingItem item) {
    final priceLabel = item.originalPriceText != null
        ? '${_formatWon(item.price)} (${item.originalPriceText})'
        : _formatWon(item.price);
    final currentLaborText = _wage.formatLaborTime(item.price);
    final dateStr = _formatShortDate(item.statsDate);

    return Card(
      color: Colors.orange.shade50,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: const Icon(
          Icons.shopping_bag_outlined,
          color: Colors.deepOrange,
        ),
        title: Text(
          item.name,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$dateStr · $priceLabel 구매'),
            const SizedBox(height: 2),
            Text(
              '$currentLaborText 소모',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Colors.deepOrange.shade700,
              ),
            ),
          ],
        ),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline, size: 20),
          onPressed: () => _deleteItem(item),
        ),
      ),
    );
  }
}
