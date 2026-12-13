import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:i_use_app/models/packing_models.dart';
import 'package:i_use_app/responsive/breakpoint.dart';
import 'package:i_use_app/responsive/responsive_center.dart';
import 'package:i_use_app/services/weather_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SmartPackingScreen extends StatefulWidget {
  const SmartPackingScreen({super.key});

  @override
  State<SmartPackingScreen> createState() => _SmartPackingScreenState();
}

class _SmartPackingScreenState extends State<SmartPackingScreen> {
  static const String _presetsKey = 'saved_packing_presets';
  static const String _lastDateKey = 'last_packing_date';
  static const String _dynamicCheckedKey = 'saved_dynamic_checked';
  static const String _summaryKey = 'dashboard_packing_summary';
  static const String _checkedCountKey = 'dashboard_packing_checked';
  static const String _totalCountKey = 'dashboard_packing_total';
  static const String _locationsKey = 'saved_weather_locations';
  static const String _activeLocationsKey = 'active_weather_location_ids';

  final WeatherService _weatherService = WeatherService();

  List<PackingPreset> _presets = [];
  int _selectedPresetIndex = 0;

  // 저장된 도시 목록 & 현재 동시에 표시 중인 도시 ID 집합 ('current' = 내 위치)
  List<SavedLocation> _savedLocations = [];
  Set<String> _activeLocationIds = {'current'};

  // 도시 ID별 3일치 날씨 결과 맵
  final Map<String, WeatherResult> _weatherMap = {};
  bool _isLoadingWeather = true;
  int _selectedDayIndex = 0;

  // 시연용 날씨 모드 ('real', 'rain', 'cold', 'hot')
  String _demoMode = 'real';

  // 자동 추가 물품 체크 여부 저장 (물품명 -> 체크 여부)
  final Map<String, bool> _dynamicChecked = {};

  @override
  void initState() {
    super.initState();
    _initScreen();
  }

  Future<void> _initScreen() async {
    await _loadPresets();
    await _loadSavedLocations();
    await _loadAllActiveWeather();
  }

  List<PackingPreset> _defaultPresets() => [
    PackingPreset(
      name: '기본 외출',
      items: [
        PackingItem(name: '지갑'),
        PackingItem(name: '스마트폰 충전기'),
        PackingItem(name: '이어폰'),
      ],
    ),
    PackingPreset(
      name: '학교',
      items: [
        PackingItem(name: '노트북'),
        PackingItem(name: '노트북 충전기'),
        PackingItem(name: '전공 교재'),
        PackingItem(name: '필기구'),
      ],
    ),
    PackingPreset(
      name: '단기 여행',
      items: [
        PackingItem(name: '여벌 옷'),
        PackingItem(name: '세면도구'),
        PackingItem(name: '보조배터리'),
        PackingItem(name: '충전기'),
      ],
    ),
  ];

  Future<void> _loadPresets() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_presetsKey);
    final savedDynamic = prefs.getString(_dynamicCheckedKey);
    final lastDate = prefs.getString(_lastDateKey);

    final now = DateTime.now();
    final todayStr = '${now.year}-${now.month}-${now.day}';
    final isNewDay = lastDate != todayStr;

    List<PackingPreset> loadedPresets;
    if (saved != null) {
      final decoded = jsonDecode(saved) as List<dynamic>;
      loadedPresets = decoded
          .map((e) => PackingPreset.fromJson(e as Map<String, dynamic>))
          .toList();

      if (isNewDay) {
        for (final preset in loadedPresets) {
          for (final item in preset.items) {
            item.isChecked = false;
          }
        }
      }
    } else {
      loadedPresets = _defaultPresets();
    }

    _dynamicChecked.clear();
    if (!isNewDay && savedDynamic != null) {
      final decodedMap = jsonDecode(savedDynamic) as Map<String, dynamic>;
      decodedMap.forEach((key, value) {
        _dynamicChecked[key] = value as bool? ?? false;
      });
    }

    if (!mounted) return;
    setState(() {
      _presets = loadedPresets;
    });

    if (isNewDay) {
      await prefs.setString(_lastDateKey, todayStr);
      await _savePresets();
      await _saveDynamicChecked();
    }
  }

  Future<void> _loadSavedLocations() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_locationsKey);
    final activeIds = prefs.getStringList(_activeLocationsKey);

    List<SavedLocation> locations = [];
    if (saved != null) {
      final decoded = jsonDecode(saved) as List<dynamic>;
      locations = decoded
          .map((e) => SavedLocation.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    final validIds = {'current', ...locations.map((e) => e.id)};
    Set<String> restoredActive = {'current'};
    if (activeIds != null && activeIds.isNotEmpty) {
      final filtered = activeIds.where((id) => validIds.contains(id)).toSet();
      if (filtered.isNotEmpty) {
        restoredActive = filtered;
      }
    }

    if (!mounted) return;
    setState(() {
      _savedLocations = locations;
      _activeLocationIds = restoredActive;
    });
  }

  Future<void> _saveLocations() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(_savedLocations.map((e) => e.toJson()).toList());
    await prefs.setString(_locationsKey, jsonStr);
    await prefs.setStringList(_activeLocationsKey, _activeLocationIds.toList());
  }

  Future<void> _savePresets() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonStr = jsonEncode(_presets.map((e) => e.toJson()).toList());
    await prefs.setString(_presetsKey, jsonStr);
  }

  Future<void> _saveDynamicChecked() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_dynamicCheckedKey, jsonEncode(_dynamicChecked));
  }

  // 캐시 우선 표시 후 백그라운드에서 모든 활성 도시 날씨를 병렬 갱신
  Future<void> _loadAllActiveWeather() async {
    for (final id in _activeLocationIds) {
      if (!_weatherMap.containsKey(id)) {
        final cached = await _weatherService.loadCachedWeather(cacheId: id);
        if (cached != null) {
          _weatherMap[id] = cached;
        }
      }
    }

    if (mounted) {
      setState(() {
        _isLoadingWeather = _getActiveWeatherResults().isEmpty;
      });
    }

    final futures = <Future<void>>[];

    for (final id in _activeLocationIds) {
      if (id == 'current') {
        futures.add(
          _weatherService.fetch3DayWeather().then((res) {
            if (res != null) _weatherMap['current'] = res;
          }),
        );
      } else {
        final idx = _savedLocations.indexWhere((e) => e.id == id);
        if (idx != -1) {
          final loc = _savedLocations[idx];
          futures.add(
            _weatherService.fetch3DayWeather(location: loc).then((res) {
              if (res != null) _weatherMap[loc.id] = res;
            }),
          );
        }
      }
    }

    await Future.wait(futures);
    if (!mounted) return;

    setState(() {
      _isLoadingWeather = false;
    });
    await _saveDashboardSummary();
  }

  // 현재 활성화된 도시들의 WeatherResult 목록 (내 위치 우선, 이후 추가 순)
  List<WeatherResult> _getActiveWeatherResults() {
    final results = <WeatherResult>[];
    if (_activeLocationIds.contains('current') &&
        _weatherMap.containsKey('current')) {
      results.add(_weatherMap['current']!);
    }
    for (final loc in _savedLocations) {
      if (_activeLocationIds.contains(loc.id) &&
          _weatherMap.containsKey(loc.id)) {
        results.add(_weatherMap[loc.id]!);
      }
    }
    return results;
  }

  // 시연 모드용 날씨 반환
  DailyWeather? _getDemoWeather() {
    if (_demoMode == 'rain') {
      return DailyWeather(
        dateLabel: '시연',
        dateStr: '비 예보',
        minTemp: 12,
        maxTemp: 18,
        conditionId: 500,
        description: '비 예보',
        hasRainOrSnow: true,
      );
    } else if (_demoMode == 'cold') {
      return DailyWeather(
        dateLabel: '시연',
        dateStr: '한파',
        minTemp: -4,
        maxTemp: 2,
        conditionId: 600,
        description: '한파·눈',
        hasRainOrSnow: true,
      );
    } else if (_demoMode == 'hot') {
      return DailyWeather(
        dateLabel: '시연',
        dateStr: '폭염',
        minTemp: 24,
        maxTemp: 33,
        conditionId: 800,
        description: '폭염·맑음',
        hasRainOrSnow: false,
      );
    }
    return null;
  }

  // 선택된 모든 도시의 날씨를 합산해 자동 추가 물품 + 도시별 사유 생성
  List<PackingItem> _getDynamicItems() {
    if (_demoMode != 'real') {
      final demo = _getDemoWeather()!;
      return _buildDynamicListFromEntries([(city: '시연', weather: demo)]);
    }

    final activeResults = _getActiveWeatherResults();
    if (activeResults.isEmpty) return [];

    final entries = <({String city, DailyWeather weather})>[];
    for (final res in activeResults) {
      if (_selectedDayIndex < res.forecasts.length) {
        entries.add((
          city: res.cityName,
          weather: res.forecasts[_selectedDayIndex],
        ));
      }
    }

    return _buildDynamicListFromEntries(entries);
  }

  List<PackingItem> _buildDynamicListFromEntries(
    List<({String city, DailyWeather weather})> entries,
  ) {
    final rainCities = <String>[];
    final coldCities = <String>[];
    final hotCities = <String>[];

    for (final entry in entries) {
      if (entry.weather.hasRainOrSnow) rainCities.add(entry.city);
      if (entry.weather.minTemp <= 5) coldCities.add(entry.city);
      if (entry.weather.maxTemp >= 28) hotCities.add(entry.city);
    }

    final List<PackingItem> dynamicList = [];

    if (rainCities.isNotEmpty) {
      dynamicList.add(
        PackingItem(
          name: '우산',
          isChecked: _dynamicChecked['우산'] ?? false,
          isDynamic: true,
          reason: '${rainCities.join('·')} 비/눈 예보',
        ),
      );
    }
    if (coldCities.isNotEmpty) {
      final reasonText = '${coldCities.join('·')} 기온 5℃ 이하';
      dynamicList.add(
        PackingItem(
          name: '핫팩',
          isChecked: _dynamicChecked['핫팩'] ?? false,
          isDynamic: true,
          reason: reasonText,
        ),
      );
      dynamicList.add(
        PackingItem(
          name: '장갑',
          isChecked: _dynamicChecked['장갑'] ?? false,
          isDynamic: true,
          reason: reasonText,
        ),
      );
    }
    if (hotCities.isNotEmpty) {
      dynamicList.add(
        PackingItem(
          name: '선크림 or 양산/모자',
          isChecked: _dynamicChecked['선크림 or 양산/모자'] ?? false,
          isDynamic: true,
          reason: '${hotCities.join('·')} 기온 28℃ 이상',
        ),
      );
    }

    return dynamicList;
  }

  Future<void> _saveDashboardSummary() async {
    if (_presets.isEmpty) return;

    final currentPreset = _presets[_selectedPresetIndex];
    final dynamicItems = _getDynamicItems();
    final allItems = [...dynamicItems, ...currentPreset.items];
    final checkedCount = allItems.where((e) => e.isChecked).length;
    final activeResults = _getActiveWeatherResults();

    String summary;
    if (allItems.isNotEmpty && checkedCount == allItems.length) {
      summary = '외출 준비 완료! ($checkedCount/${allItems.length})';
    } else if (dynamicItems.isNotEmpty) {
      final names = dynamicItems.map((e) => e.name).join('·');
      final firstReason = dynamicItems.first.reason ?? '';
      summary = '$firstReason · $names 추가';
    } else if (activeResults.isNotEmpty) {
      final cityNames = activeResults.map((e) => e.cityName).join('·');
      summary = '$cityNames 체크 중 ($checkedCount/${allItems.length})';
    } else {
      summary = '외출 준비물 체크 ($checkedCount/${allItems.length})';
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_summaryKey, summary);
    await prefs.setInt(_checkedCountKey, checkedCount);
    await prefs.setInt(_totalCountKey, allItems.length);
  }

  // 도시 칩 토글 (다중 선택)
  Future<void> _toggleLocation(String id) async {
    setState(() {
      _demoMode = 'real';
      if (_activeLocationIds.contains(id)) {
        if (_activeLocationIds.length > 1) {
          _activeLocationIds.remove(id);
        }
      } else {
        _activeLocationIds.add(id);
      }
    });
    await _saveLocations();

    // 새로 켜진 도시의 날씨 데이터가 아직 없으면 불러오기
    if (_activeLocationIds.contains(id) && !_weatherMap.containsKey(id)) {
      await _loadAllActiveWeather();
    } else {
      await _saveDashboardSummary();
    }
  }

  void _deleteLocation(int savedListIndex) {
    final removed = _savedLocations[savedListIndex];

    setState(() {
      _savedLocations.removeAt(savedListIndex);
      _activeLocationIds.remove(removed.id);
      _weatherMap.remove(removed.id);
      if (_activeLocationIds.isEmpty) {
        _activeLocationIds.add('current');
      }
    });
    _saveLocations();

    if (!_weatherMap.containsKey('current') &&
        _activeLocationIds.contains('current')) {
      _loadAllActiveWeather();
    } else {
      _saveDashboardSummary();
    }
  }

  // 도시 추가 검색 다이얼로그
  void _showAddCityDialog() {
    final searchController = TextEditingController();
    List<CitySearchItem> searchResults = [];
    bool isSearching = false;
    bool hasSearched = false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Future<void> runSearch() async {
              final query = searchController.text.trim();
              if (query.isEmpty) return;

              setDialogState(() {
                isSearching = true;
                hasSearched = true;
              });

              final results = await _weatherService.searchCities(query);

              setDialogState(() {
                searchResults = results;
                isSearching = false;
              });
            }

            return AlertDialog(
              title: const Text('도시 / 동네 추가'),
              content: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: searchController,
                            autofocus: true,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => runSearch(),
                            decoration: const InputDecoration(
                              hintText: '예: 부산, 제주, 강릉, Tokyo',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: isSearching ? null : runSearch,
                          child: const Text('검색'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (isSearching)
                      const Padding(
                        padding: EdgeInsets.all(16.0),
                        child: CircularProgressIndicator(),
                      )
                    else if (hasSearched && searchResults.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(12.0),
                        child: Text(
                          '검색 결과가 없습니다.\n시/군 단위(예: 수원, 강릉, 제주)로 입력해보세요.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: Colors.black54),
                        ),
                      )
                    else if (searchResults.isNotEmpty)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 220),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: searchResults.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) {
                            final city = searchResults[index];
                            return ListTile(
                              dense: true,
                              leading: const Icon(Icons.location_on_outlined),
                              title: Text(city.displayName),
                              subtitle: city.subtitle.isNotEmpty
                                  ? Text(city.subtitle)
                                  : null,
                              onTap: () {
                                final newLoc = SavedLocation(
                                  id: '${city.lat.toStringAsFixed(2)}_${city.lon.toStringAsFixed(2)}',
                                  name: city.displayName,
                                  lat: city.lat,
                                  lon: city.lon,
                                );

                                final exists = _savedLocations.any(
                                  (e) => e.id == newLoc.id,
                                );

                                setState(() {
                                  _demoMode = 'real';
                                  if (!exists) {
                                    _savedLocations.add(newLoc);
                                  }
                                  // 새 도시를 기존 선택에 함께 추가해서 한눈에 비교
                                  _activeLocationIds.add(newLoc.id);
                                });
                                _saveLocations();
                                Navigator.pop(context);
                                _loadAllActiveWeather();
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('닫기'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _checkCompletionFeedback(bool wasCompletedBefore) {
    final currentPreset = _presets[_selectedPresetIndex];
    final allItems = [..._getDynamicItems(), ...currentPreset.items];
    final isCompletedNow =
        allItems.isNotEmpty && allItems.every((e) => e.isChecked);

    if (!wasCompletedBefore && isCompletedNow) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('외출 준비 완료! 빠뜨린 물건이 없습니다.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _resetCurrentChecks() async {
    setState(() {
      for (final item in _presets[_selectedPresetIndex].items) {
        item.isChecked = false;
      }
      _dynamicChecked.clear();
    });
    await _savePresets();
    await _saveDynamicChecked();
    await _saveDashboardSummary();

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('체크리스트를 초기화했습니다.'),
        duration: Duration(seconds: 1),
      ),
    );
  }

  IconData _getWeatherIcon(int conditionId) {
    if (conditionId < 300) return Icons.thunderstorm_outlined;
    if (conditionId < 600) return Icons.umbrella_outlined;
    if (conditionId < 700) return Icons.ac_unit;
    if (conditionId < 800) return Icons.cloud_outlined;
    if (conditionId == 800) return Icons.wb_sunny_outlined;
    return Icons.cloud_queue;
  }

  bool _hasWeatherAlert(DailyWeather w) {
    return w.hasRainOrSnow || w.minTemp <= 5 || w.maxTemp >= 28;
  }

  void _showAddPresetDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('새 프리셋 추가'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '예: 알바, 헬스장, 본가'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isNotEmpty) {
                setState(() {
                  _presets.add(PackingPreset(name: text, items: []));
                  _selectedPresetIndex = _presets.length - 1;
                });
                _savePresets();
                _saveDashboardSummary();
                Navigator.pop(context);
              }
            },
            child: const Text('추가'),
          ),
        ],
      ),
    );
  }

  void _showEditPresetDialog() {
    final current = _presets[_selectedPresetIndex];
    final controller = TextEditingController(text: current.name);

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('프리셋 편집'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: '프리셋 이름'),
        ),
        actions: [
          if (_presets.length > 1)
            TextButton(
              onPressed: () {
                setState(() {
                  _presets.removeAt(_selectedPresetIndex);
                  if (_selectedPresetIndex >= _presets.length) {
                    _selectedPresetIndex = _presets.length - 1;
                  }
                });
                _savePresets();
                _saveDashboardSummary();
                Navigator.pop(context);
              },
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: const Text('삭제'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isNotEmpty) {
                setState(() {
                  current.name = text;
                });
                _savePresets();
                Navigator.pop(context);
              }
            },
            child: const Text('저장'),
          ),
        ],
      ),
    );
  }

  void _showAddItemDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('준비물 추가'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: '챙길 물건을 입력하세요'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final text = controller.text.trim();
              if (text.isNotEmpty) {
                setState(() {
                  _presets[_selectedPresetIndex].items.add(
                    PackingItem(name: text),
                  );
                });
                _savePresets();
                _saveDashboardSummary();
                Navigator.pop(context);
              }
            },
            child: const Text('추가'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_presets.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final currentPreset = _presets[_selectedPresetIndex];
    final dynamicItems = _getDynamicItems();
    final allItems = [...dynamicItems, ...currentPreset.items];

    final checkedCount = allItems.where((e) => e.isChecked).length;
    final progress = allItems.isEmpty ? 0.0 : checkedCount / allItems.length;
    final isAllCompleted =
        allItems.isNotEmpty && checkedCount == allItems.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('스마트 짐 체커'),
        actions: [
          IconButton(
            tooltip: '날씨 새로고침',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(() => _demoMode = 'real');
              _loadAllActiveWeather();
            },
          ),
          PopupMenuButton<String>(
            tooltip: '시연용 날씨 테스트',
            icon: Icon(
              Icons.science_outlined,
              color: _demoMode == 'real' ? null : Colors.deepOrange,
            ),
            onSelected: (value) {
              setState(() => _demoMode = value);
              _saveDashboardSummary();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'real', child: Text('실제 날씨 적용')),
              PopupMenuItem(value: 'rain', child: Text('시연: 비 예보 (우산)')),
              PopupMenuItem(value: 'cold', child: Text('시연: 한파·눈 (핫팩/장갑/우산)')),
              PopupMenuItem(value: 'hot', child: Text('시연: 폭염 (선크림/양산)')),
            ],
          ),
        ],
      ),
      body: ResponsiveCenter(
        maxContentWidth: Breakpoint.deskTop,
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. 프리셋 선택 영역
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (int i = 0; i < _presets.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(right: 8.0),
                            child: ChoiceChip(
                              label: Text(_presets[i].name),
                              selected: _selectedPresetIndex == i,
                              onSelected: (_) {
                                setState(() => _selectedPresetIndex = i);
                                _saveDashboardSummary();
                              },
                            ),
                          ),
                        ActionChip(
                          avatar: const Icon(Icons.add, size: 18),
                          label: const Text('추가'),
                          onPressed: _showAddPresetDialog,
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '현재 프리셋 수정/삭제',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: _showEditPresetDialog,
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 2. 선택된 모든 도시의 날씨 한눈에 보기 + 하단 다중 선택 도시 칩
            _buildWeatherSection(),
            const SizedBox(height: 10),
            _buildLocationChips(),
            const SizedBox(height: 14),

            // 3. 준비 진행률 바 + 수동 초기화 버튼
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  isAllCompleted
                      ? '외출 준비 완료! (100%)'
                      : '준비 진행률 (${(progress * 100).round()}%)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: isAllCompleted ? Colors.teal : null,
                  ),
                ),
                Row(
                  children: [
                    Text('$checkedCount / ${allItems.length}'),
                    const SizedBox(width: 8),
                    TextButton(
                      onPressed: checkedCount > 0 ? _resetCurrentChecks : null,
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 30),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('초기화'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
            ),
            const SizedBox(height: 14),

            // 4. 체크리스트
            Expanded(
              child: allItems.isEmpty
                  ? const Center(child: Text('우측 하단 + 버튼으로 준비물을 추가해보세요.'))
                  : ListView.builder(
                      padding: const EdgeInsets.only(bottom: 80),
                      itemCount: allItems.length,
                      itemBuilder: (context, index) {
                        final item = allItems[index];

                        if (item.isDynamic) {
                          return Card(
                            color: Colors.orange.shade50,
                            margin: const EdgeInsets.only(bottom: 8),
                            child: CheckboxListTile(
                              value: item.isChecked,
                              onChanged: (val) {
                                final wasCompleted = isAllCompleted;
                                setState(() {
                                  _dynamicChecked[item.name] = val ?? false;
                                });
                                _saveDynamicChecked();
                                _saveDashboardSummary();
                                _checkCompletionFeedback(wasCompleted);
                              },
                              title: Text(
                                item.name,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  decoration: item.isChecked
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              subtitle: Text('자동 추가 (${item.reason})'),
                              secondary: const Icon(
                                Icons.auto_awesome,
                                color: Colors.deepOrange,
                              ),
                            ),
                          );
                        }

                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: CheckboxListTile(
                            value: item.isChecked,
                            onChanged: (val) {
                              final wasCompleted = isAllCompleted;
                              setState(() {
                                item.isChecked = val ?? false;
                              });
                              _savePresets();
                              _saveDashboardSummary();
                              _checkCompletionFeedback(wasCompleted);
                            },
                            title: Text(
                              item.name,
                              style: TextStyle(
                                decoration: item.isChecked
                                    ? TextDecoration.lineThrough
                                    : null,
                              ),
                            ),
                            secondary: IconButton(
                              icon: const Icon(Icons.delete_outline, size: 20),
                              onPressed: () {
                                setState(() {
                                  currentPreset.items.remove(item);
                                });
                                _savePresets();
                                _saveDashboardSummary();
                              },
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _showAddItemDialog,
        tooltip: '준비물 추가',
        child: const Icon(Icons.add),
      ),
    );
  }

  // 다중 선택 가능한 도시 칩
  Widget _buildLocationChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6.0),
            child: FilterChip(
              avatar: const Icon(Icons.my_location, size: 16),
              label: const Text('내 위치'),
              selected:
                  _demoMode == 'real' && _activeLocationIds.contains('current'),
              onSelected: (_) => _toggleLocation('current'),
            ),
          ),
          for (int i = 0; i < _savedLocations.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 6.0),
              child: InputChip(
                label: Text(_savedLocations[i].name),
                selected:
                    _demoMode == 'real' &&
                    _activeLocationIds.contains(_savedLocations[i].id),
                onSelected: (_) => _toggleLocation(_savedLocations[i].id),
                onDeleted: () => _deleteLocation(i),
              ),
            ),
          ActionChip(
            avatar: const Icon(Icons.add_location_alt_outlined, size: 16),
            label: const Text('도시 추가'),
            onPressed: _showAddCityDialog,
          ),
        ],
      ),
    );
  }

  // 선택된 모든 도시의 3일치 날씨를 한눈에 보여주는 표 형태 통합 영역
  Widget _buildWeatherSection() {
    if (_demoMode != 'real') {
      final demoWeather = _getDemoWeather()!;
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.orange.shade50,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.deepOrange.shade200),
        ),
        child: Row(
          children: [
            Icon(
              _getWeatherIcon(demoWeather.conditionId),
              color: Colors.deepOrange,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                '${demoWeather.description} (시연)  |  ${demoWeather.minTemp.round()}℃ ~ ${demoWeather.maxTemp.round()}℃',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            TextButton(
              onPressed: () {
                setState(() => _demoMode = 'real');
                _saveDashboardSummary();
              },
              child: const Text('해제'),
            ),
          ],
        ),
      );
    }

    if (_isLoadingWeather) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: CircularProgressIndicator()),
      );
    }

    final activeResults = _getActiveWeatherResults();
    if (activeResults.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Text(
          '날씨 정보를 불러오지 못했습니다. (API 키 확인 또는 우측 상단 시연 버튼 사용)',
          style: TextStyle(fontSize: 13),
        ),
      );
    }

    final dayTabs = activeResults.first.forecasts;
    final hasOffline = activeResults.any((e) => e.isOfflineCache);
    final updatedAt = activeResults.first.updatedAt ?? '';

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.grey.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 상단 날짜 헤더 (오늘 / 내일 / 모레 - 터치 시 자동 추가 기준 날짜 변경)
          Row(
            children: [
              SizedBox(
                width: 72,
                child: Text(
                  hasOffline ? '오프라인' : updatedAt,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: hasOffline ? Colors.deepOrange : Colors.black45,
                  ),
                ),
              ),
              for (int i = 0; i < dayTabs.length; i++)
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      setState(() => _selectedDayIndex = i);
                      _saveDashboardSummary();
                    },
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _selectedDayIndex == i
                            ? Colors.teal
                            : Colors.grey.shade200,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${dayTabs[i].dateLabel} (${dayTabs[i].dateStr})',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: _selectedDayIndex == i
                              ? Colors.white
                              : Colors.black87,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // 도시별 3일치 날씨 행 (도시가 많아져도 체크리스트가 안 밀리도록 최대 높이 제한)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 165),
            child: SingleChildScrollView(
              child: Column(
                children: activeResults.map((res) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        // 좌측 도시명
                        SizedBox(
                          width: 72,
                          child: Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Text(
                              res.cityName,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        // 우측 오늘 / 내일 / 모레 3칸 동시 표시
                        for (int i = 0; i < res.forecasts.length; i++)
                          Expanded(
                            child: GestureDetector(
                              onTap: () {
                                setState(() => _selectedDayIndex = i);
                                _saveDashboardSummary();
                              },
                              child: Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 2,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                  horizontal: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _selectedDayIndex == i
                                      ? (_hasWeatherAlert(res.forecasts[i])
                                            ? Colors.orange.shade50
                                            : Colors.teal.shade50)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: _selectedDayIndex == i
                                        ? (_hasWeatherAlert(res.forecasts[i])
                                              ? Colors.deepOrange
                                              : Colors.teal)
                                        : Colors.grey.shade300,
                                    width: _selectedDayIndex == i ? 1.5 : 1,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      _getWeatherIcon(
                                        res.forecasts[i].conditionId,
                                      ),
                                      size: 18,
                                      color: _hasWeatherAlert(res.forecasts[i])
                                          ? Colors.deepOrange
                                          : Colors.teal,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${res.forecasts[i].minTemp.round()}°/${res.forecasts[i].maxTemp.round()}°',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    Text(
                                      res.forecasts[i].description,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color:
                                            _hasWeatherAlert(res.forecasts[i])
                                            ? Colors.deepOrange
                                            : Colors.black54,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
