class OfflineBlock {
  /// 'heading' | 'text' | 'image'
  final String type;
  final String content;

  const OfflineBlock({required this.type, required this.content});

  Map<String, dynamic> toJson() => {'type': type, 'content': content};

  factory OfflineBlock.fromJson(Map<String, dynamic> json) => OfflineBlock(
    type: (json['type'] as String?) ?? 'text',
    content: (json['content'] as String?) ?? '',
  );
}

class FocusFeedItem {
  final String id;
  final String category;
  final String title;
  final String memo;
  final String url;
  final String offlineContent; // 구버전 호환 및 텍스트 폴백
  final List<OfflineBlock> offlineBlocks; // 문단 + 이미지 순서 유지 블록
  final bool isRead; // 읽음/안 읽음 상태
  final DateTime createdAt;

  FocusFeedItem({
    required this.id,
    required this.category,
    required this.title,
    this.memo = '',
    this.url = '',
    this.offlineContent = '',
    this.offlineBlocks = const [],
    this.isRead = false,
    required this.createdAt,
  });

  FocusFeedItem copy({
    String? memo,
    String? offlineContent,
    List<OfflineBlock>? offlineBlocks,
    bool? isRead,
  }) => FocusFeedItem(
    id: id,
    category: category,
    title: title,
    memo: memo ?? this.memo,
    url: url,
    offlineContent: offlineContent ?? this.offlineContent,
    offlineBlocks: offlineBlocks ?? this.offlineBlocks,
    isRead: isRead ?? this.isRead,
    createdAt: createdAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'category': category,
    'title': title,
    'memo': memo,
    'url': url,
    'offlineContent': offlineContent,
    'offlineBlocks': offlineBlocks.map((e) => e.toJson()).toList(),
    'isRead': isRead,
    'createdAt': createdAt.toIso8601String(),
  };

  factory FocusFeedItem.fromJson(Map<String, dynamic> json) {
    final rawBlocks = json['offlineBlocks'] as List<dynamic>?;
    return FocusFeedItem(
      id: json['id'] as String,
      category: json['category'] as String,
      title: json['title'] as String,
      memo: (json['memo'] as String?) ?? '',
      url: (json['url'] as String?) ?? '',
      offlineContent: (json['offlineContent'] as String?) ?? '',
      offlineBlocks: rawBlocks == null
          ? const []
          : rawBlocks
                .map((e) => OfflineBlock.fromJson(e as Map<String, dynamic>))
                .toList(),
      isRead: (json['isRead'] as bool?) ?? false,
      createdAt: DateTime.parse(json['createdAt'] as String),
    );
  }
}

class YoutubeVideo {
  final String id;
  final String title;
  final String url;
  final String thumbnailUrl;
  final DateTime? publishedAt;
  final bool isShorts;

  const YoutubeVideo({
    required this.id,
    required this.title,
    required this.url,
    required this.thumbnailUrl,
    this.publishedAt,
    this.isShorts = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'url': url,
    'thumbnailUrl': thumbnailUrl,
    'publishedAt': publishedAt?.toIso8601String(),
    'isShorts': isShorts,
  };

  factory YoutubeVideo.fromJson(Map<String, dynamic> json) => YoutubeVideo(
    id: (json['id'] as String?) ?? '',
    title: (json['title'] as String?) ?? '',
    url: (json['url'] as String?) ?? '',
    thumbnailUrl: (json['thumbnailUrl'] as String?) ?? '',
    publishedAt: json['publishedAt'] != null
        ? DateTime.tryParse(json['publishedAt'] as String)
        : null,
    isShorts: (json['isShorts'] as bool?) ?? false,
  );
}

class YoutubeChannel {
  final String channelId;
  final String name;
  final String inputUrl;
  final List<YoutubeVideo> videos;
  final DateTime? lastUpdatedAt;

  const YoutubeChannel({
    required this.channelId,
    required this.name,
    required this.inputUrl,
    this.videos = const [],
    this.lastUpdatedAt,
  });

  YoutubeChannel copyWith({
    String? name,
    List<YoutubeVideo>? videos,
    DateTime? lastUpdatedAt,
  }) => YoutubeChannel(
    channelId: channelId,
    name: name ?? this.name,
    inputUrl: inputUrl,
    videos: videos ?? this.videos,
    lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
  );

  Map<String, dynamic> toJson() => {
    'channelId': channelId,
    'name': name,
    'inputUrl': inputUrl,
    'videos': videos.map((e) => e.toJson()).toList(),
    'lastUpdatedAt': lastUpdatedAt?.toIso8601String(),
  };

  factory YoutubeChannel.fromJson(Map<String, dynamic> json) {
    final rawVideos = json['videos'] as List<dynamic>?;
    return YoutubeChannel(
      channelId: (json['channelId'] as String?) ?? '',
      name: (json['name'] as String?) ?? '',
      inputUrl: (json['inputUrl'] as String?) ?? '',
      videos: rawVideos == null
          ? const []
          : rawVideos
                .map((e) => YoutubeVideo.fromJson(e as Map<String, dynamic>))
                .toList(),
      lastUpdatedAt: json['lastUpdatedAt'] != null
          ? DateTime.tryParse(json['lastUpdatedAt'] as String)
          : null,
    );
  }
}
