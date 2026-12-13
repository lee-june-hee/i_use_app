import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:i_use_app/models/spending_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ExchangeRateResult {
  final Map<CurrencyType, double> rates;
  final bool isOfflineCache;
  final String? updatedAt;

  ExchangeRateResult({
    required this.rates,
    required this.isOfflineCache,
    this.updatedAt,
  });
}

class ExchangeRateService {
  static const String _cacheRatesKey = 'cached_exchange_rates';
  static const String _cacheUpdatedKey = 'cached_exchange_updated';

  static Map<CurrencyType, double> get defaultRates => {
    CurrencyType.krw: 1.0,
    CurrencyType.usd: 1400.0,
    CurrencyType.jpy: 9.2,
    CurrencyType.eur: 1500.0,
  };

  /// 실시간 환율 조회 (실패 시 오프라인 캐시 -> 기본값 순으로 자동 폴백)
  Future<ExchangeRateResult> fetchRates() async {
    try {
      const url = 'https://open.er-api.com/v6/latest/KRW';
      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 6));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final rawRates = data['rates'] as Map<String, dynamic>?;

        if (rawRates != null) {
          final usdPerKrw = (rawRates['USD'] as num?)?.toDouble();
          final jpyPerKrw = (rawRates['JPY'] as num?)?.toDouble();
          final eurPerKrw = (rawRates['EUR'] as num?)?.toDouble();

          if (usdPerKrw != null &&
              jpyPerKrw != null &&
              eurPerKrw != null &&
              usdPerKrw > 0 &&
              jpyPerKrw > 0 &&
              eurPerKrw > 0) {
            // 1 외화당 원화 가격 계산 (예: 1 USD = 1 / usdPerKrw KRW)
            final liveRates = <CurrencyType, double>{
              CurrencyType.krw: 1.0,
              CurrencyType.usd: 1.0 / usdPerKrw,
              CurrencyType.jpy: 1.0 / jpyPerKrw,
              CurrencyType.eur: 1.0 / eurPerKrw,
            };

            final now = DateTime.now();
            final updatedAt =
                '${now.month}/${now.day} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

            await _saveCache(liveRates, updatedAt);

            return ExchangeRateResult(
              rates: liveRates,
              isOfflineCache: false,
              updatedAt: updatedAt,
            );
          }
        }
      }
    } catch (_) {
      // 네트워크 오류 시 아래 오프라인 캐시 로드
    }

    return await _loadCache();
  }

  Future<void> _saveCache(
    Map<CurrencyType, double> rates,
    String updatedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final mapToSave = {
      'USD': rates[CurrencyType.usd],
      'JPY': rates[CurrencyType.jpy],
      'EUR': rates[CurrencyType.eur],
    };
    await prefs.setString(_cacheRatesKey, jsonEncode(mapToSave));
    await prefs.setString(_cacheUpdatedKey, updatedAt);
  }

  Future<ExchangeRateResult> _loadCache() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_cacheRatesKey);
    final updatedAt = prefs.getString(_cacheUpdatedKey);

    if (saved != null) {
      final decoded = jsonDecode(saved) as Map<String, dynamic>;
      return ExchangeRateResult(
        rates: {
          CurrencyType.krw: 1.0,
          CurrencyType.usd:
              (decoded['USD'] as num?)?.toDouble() ??
              defaultRates[CurrencyType.usd]!,
          CurrencyType.jpy:
              (decoded['JPY'] as num?)?.toDouble() ??
              defaultRates[CurrencyType.jpy]!,
          CurrencyType.eur:
              (decoded['EUR'] as num?)?.toDouble() ??
              defaultRates[CurrencyType.eur]!,
        },
        isOfflineCache: true,
        updatedAt: updatedAt,
      );
    }

    return ExchangeRateResult(
      rates: defaultRates,
      isOfflineCache: true,
      updatedAt: null,
    );
  }
}
