class PackingItem {
  String name;
  bool isChecked;
  bool isDynamic;
  String? reason;

  PackingItem({
    required this.name,
    this.isChecked = false,
    this.isDynamic = false,
    this.reason,
  });

  Map<String, dynamic> toJson() => {'name': name, 'isChecked': isChecked};

  factory PackingItem.fromJson(Map<String, dynamic> json) => PackingItem(
    name: json['name'] as String,
    isChecked: json['isChecked'] as bool? ?? false,
  );
}

class PackingPreset {
  String name;
  List<PackingItem> items;

  PackingPreset({required this.name, required this.items});

  Map<String, dynamic> toJson() => {
    'name': name,
    'items': items.map((e) => e.toJson()).toList(),
  };

  factory PackingPreset.fromJson(Map<String, dynamic> json) => PackingPreset(
    name: json['name'] as String,
    items: (json['items'] as List<dynamic>)
        .map((e) => PackingItem.fromJson(e as Map<String, dynamic>))
        .toList(),
  );
}

class DailyWeather {
  final String dateLabel; // 예: 오늘, 내일, 모레
  final String dateStr; // 예: 11/26
  final double minTemp;
  final double maxTemp;
  final int conditionId; // OpenWeather 날씨 코드
  final String description;
  final bool hasRainOrSnow;

  DailyWeather({
    required this.dateLabel,
    required this.dateStr,
    required this.minTemp,
    required this.maxTemp,
    required this.conditionId,
    required this.description,
    required this.hasRainOrSnow,
  });

  Map<String, dynamic> toJson() => {
    'dateLabel': dateLabel,
    'dateStr': dateStr,
    'minTemp': minTemp,
    'maxTemp': maxTemp,
    'conditionId': conditionId,
    'description': description,
    'hasRainOrSnow': hasRainOrSnow,
  };

  factory DailyWeather.fromJson(Map<String, dynamic> json) => DailyWeather(
    dateLabel: json['dateLabel'] as String,
    dateStr: json['dateStr'] as String,
    minTemp: (json['minTemp'] as num).toDouble(),
    maxTemp: (json['maxTemp'] as num).toDouble(),
    conditionId: json['conditionId'] as int,
    description: json['description'] as String,
    hasRainOrSnow: json['hasRainOrSnow'] as bool,
  );
}

class SavedLocation {
  final String id;
  final String name;
  final double lat;
  final double lon;

  SavedLocation({
    required this.id,
    required this.name,
    required this.lat,
    required this.lon,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lat': lat,
    'lon': lon,
  };

  factory SavedLocation.fromJson(Map<String, dynamic> json) => SavedLocation(
    id: json['id'] as String,
    name: json['name'] as String,
    lat: (json['lat'] as num).toDouble(),
    lon: (json['lon'] as num).toDouble(),
  );
}
