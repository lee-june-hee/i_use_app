import 'dart:convert';

import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:i_use_app/models/packing_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class WeatherResult {
  final List<DailyWeather> forecasts;
  final String cityName;
  final bool isOfflineCache;
  final String? updatedAt;

  WeatherResult({
    required this.forecasts,
    required this.cityName,
    required this.isOfflineCache,
    this.updatedAt,
  });
}

class CitySearchItem {
  final String displayName;
  final String subtitle;
  final double lat;
  final double lon;

  CitySearchItem({
    required this.displayName,
    required this.subtitle,
    required this.lat,
    required this.lon,
  });
}

class WeatherService {
  // 여기에 본인의 OpenWeatherMap API 키를 다시 붙여 넣으세요.
  static const String apiKey = '86a462af80301f9fd309f9a8a357c7fe';

  // 위치 실패 시 기본 좌표 (안양)
  static const double _defaultLat = 37.3793;
  static const double _defaultLon = 126.9282;

  /// 한글/영어 도시명 검색 (OpenWeatherMap Geocoding API)
  Future<List<CitySearchItem>> searchCities(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return [];

    try {
      final encoded = Uri.encodeComponent(trimmed);
      final url =
          'https://api.openweathermap.org/geo/1.0/direct?q=$encoded&limit=5&appid=$apiKey';

      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 7));

      if (response.statusCode == 200) {
        final list = jsonDecode(response.body) as List<dynamic>;
        return list.map((raw) {
          final map = raw as Map<String, dynamic>;
          final localNames = map['local_names'] as Map<String, dynamic>?;
          final koName = localNames?['ko'] as String?;
          final defaultName = map['name'] as String? ?? trimmed;
          final state = map['state'] as String?;
          final country = map['country'] as String? ?? '';

          final subtitleParts = <String>[
            if (state != null && state.isNotEmpty) state,
            if (country.isNotEmpty) country,
          ];

          return CitySearchItem(
            displayName: (koName != null && koName.isNotEmpty)
                ? koName
                : defaultName,
            subtitle: subtitleParts.join(', '),
            lat: (map['lat'] as num).toDouble(),
            lon: (map['lon'] as num).toDouble(),
          );
        }).toList();
      }
    } catch (_) {
      // 네트워크 오류 시 빈 목록 반환
    }
    return [];
  }

  /// 특정 위치(또는 내 위치)의 3일치 날씨 조회 + 도시별 오프라인 캐싱
  Future<WeatherResult?> fetch3DayWeather({SavedLocation? location}) async {
    final cacheId = location?.id ?? 'current';

    try {
      final (double lat, double lon) pos = location != null
          ? (location.lat, location.lon)
          : await _getSafePosition();

      final url =
          'https://api.openweathermap.org/data/2.5/forecast?lat=${pos.$1}&lon=${pos.$2}&appid=$apiKey&units=metric&lang=kr';

      final response = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 7));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final apiCityName = (data['city']?['name'] as String?) ?? '현재 위치';
        final cityName = location?.name ?? apiCityName;
        final list = data['list'] as List<dynamic>;

        final forecasts = _parse3Days(list);
        final now = DateTime.now();
        final updatedAt =
            '${now.month}/${now.day} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

        await _saveCache(cacheId, forecasts, cityName, updatedAt);

        return WeatherResult(
          forecasts: forecasts,
          cityName: cityName,
          isOfflineCache: false,
          updatedAt: updatedAt,
        );
      }
    } catch (_) {
      // 네트워크 오류 시 아래 오프라인 캐시 로드 실행
    }

    return await loadCachedWeather(cacheId: cacheId);
  }

  Future<(double, double)> _getSafePosition() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        return (_defaultLat, _defaultLon);
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return (_defaultLat, _defaultLon);
      }

      // 1. 기기(에뮬레이터)에 저장된 최근 위치를 우선 사용해 8초 대기 제거
      final lastPos = await Geolocator.getLastKnownPosition();
      if (lastPos != null) {
        return (lastPos.latitude, lastPos.longitude);
      }

      // 2. 최근 위치가 없을 때만 도시 단위(low) + 3초 제한으로 조회
      try {
        final position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.low,
            timeLimit: Duration(seconds: 3),
          ),
        );
        return (position.latitude, position.longitude);
      } catch (_) {
        return (_defaultLat, _defaultLon);
      }
    } catch (_) {
      return (_defaultLat, _defaultLon);
    }
  }

  List<DailyWeather> _parse3Days(List<dynamic> rawList) {
    final Map<String, List> grouped = {};

    for (final item in rawList) {
      final map = item as Map<String, dynamic>;
      final dtTxt = map['dt_txt'] as String;
      final dateKey = dtTxt.substring(0, 10);
      grouped.putIfAbsent(dateKey, () => []).add(map);
    }

    final sortedKeys = grouped.keys.toList()..sort();
    final targetKeys = sortedKeys.take(3).toList();
    const labels = ['오늘', '내일', '모레'];

    final List<DailyWeather> result = [];

    for (int i = 0; i < targetKeys.length; i++) {
      final key = targetKeys[i];
      final entries = grouped[key]!;

      double minTemp = double.infinity;
      double maxTemp = double.negativeInfinity;
      bool hasRainOrSnow = false;
      int representativeId = 800;
      String representativeDesc = '맑음';

      for (final e in entries) {
        final main = e['main'] as Map<String, dynamic>;
        final tMin = (main['temp_min'] as num).toDouble();
        final tMax = (main['temp_max'] as num).toDouble();
        if (tMin < minTemp) minTemp = tMin;
        if (tMax > maxTemp) maxTemp = tMax;

        final weather =
            (e['weather'] as List<dynamic>).first as Map<String, dynamic>;
        final id = weather['id'] as int;
        final desc = weather['description'] as String;

        if (id >= 200 && id < 700) {
          hasRainOrSnow = true;
          representativeId = id;
          representativeDesc = desc;
        } else if (!hasRainOrSnow && e == entries[entries.length ~/ 2]) {
          representativeId = id;
          representativeDesc = desc;
        }
      }

      final parts = key.split('-');
      final shortDate = '${int.parse(parts[1])}/${int.parse(parts[2])}';

      result.add(
        DailyWeather(
          dateLabel: i < labels.length ? labels[i] : shortDate,
          dateStr: shortDate,
          minTemp: minTemp,
          maxTemp: maxTemp,
          conditionId: representativeId,
          description: representativeDesc,
          hasRainOrSnow: hasRainOrSnow,
        ),
      );
    }

    return result;
  }

  Future<void> _saveCache(
    String cacheId,
    List<DailyWeather> forecasts,
    String cityName,
    String updatedAt,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(forecasts.map((e) => e.toJson()).toList());
    await prefs.setString('cached_3day_weather_$cacheId', jsonStr);
    await prefs.setString('cached_weather_city_$cacheId', cityName);
    await prefs.setString('cached_weather_updated_$cacheId', updatedAt);
  }

  Future<WeatherResult?> loadCachedWeather({String cacheId = 'current'}) async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = prefs.getString('cached_3day_weather_$cacheId');
    if (jsonStr == null) return null;

    final decoded = jsonDecode(jsonStr) as List<dynamic>;
    final forecasts = decoded
        .map((e) => DailyWeather.fromJson(e as Map<String, dynamic>))
        .toList();

    return WeatherResult(
      forecasts: forecasts,
      cityName: prefs.getString('cached_weather_city_$cacheId') ?? '저장된 위치',
      isOfflineCache: true,
      updatedAt: prefs.getString('cached_weather_updated_$cacheId'),
    );
  }
}
