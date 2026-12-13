import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:i_use_app/models/focus_feed_models.dart';

class YoutubeRssService {
  static const Map<String, String> _headers = {
    'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36',
    'Accept-Language': 'ko-KR,ko;q=0.9,en-US;q=0.8,en;q=0.7',
  };

  /// 채널 링크 또는 @핸들명을 입력받아 채널 정보 + 최신 영상 목록 반환
  Future<YoutubeChannel?> resolveAndFetchChannel(String rawInput) async {
    final trimmed = rawInput.trim();
    if (trimmed.isEmpty) return null;

    final channelId = await _resolveChannelId(trimmed);
    if (channelId == null) return null;

    return fetchChannelFeed(channelId: channelId, inputUrl: trimmed);
  }

  /// 이미 등록된 채널의 최신 영상 목록 갱신
  Future<YoutubeChannel?> fetchChannelFeed({
    required String channelId,
    required String inputUrl,
    String? fallbackName,
  }) async {
    try {
      final feedUri = Uri.parse(
        'https://www.youtube.com/feeds/videos.xml?channel_id=$channelId',
      );
      final resp = await http
          .get(feedUri, headers: _headers)
          .timeout(const Duration(seconds: 10));

      if (resp.statusCode != 200) return null;

      final xml = utf8.decode(resp.bodyBytes, allowMalformed: true);

      // 채널 이름 추출 (feed 직계 <title> 또는 <author><name>)
      final authorNameMatch = RegExp(
        r'<author>\s*<name>([\s\S]*?)</name>',
        caseSensitive: false,
      ).firstMatch(xml);
      final feedTitleMatch = RegExp(
        r'<title>([\s\S]*?)</title>',
        caseSensitive: false,
      ).firstMatch(xml);

      final channelName = _decodeXml(
        authorNameMatch?.group(1) ??
            feedTitleMatch?.group(1) ??
            fallbackName ??
            '유튜브 채널',
      ).trim();

      // 각 <entry>에서 최신 영상 정보 추출
      final videos = <YoutubeVideo>[];
      final entryMatches = RegExp(
        r'<entry>([\s\S]*?)</entry>',
        caseSensitive: false,
      ).allMatches(xml);

      for (final m in entryMatches) {
        final entry = m.group(1) ?? '';

        final videoId = RegExp(r'<yt:videoId>([^<]+)</yt:videoId>')
            .firstMatch(entry)
            ?.group(1)
            ?.trim();
        if (videoId == null || videoId.isEmpty) continue;

        final title = _decodeXml(
          RegExp(r'<title>([\s\S]*?)</title>').firstMatch(entry)?.group(1) ??
              '제목 없음',
        ).trim();

        final linkHref = RegExp(r'<link[^>]+rel="alternate"[^>]+href="([^"]+)"')
            .firstMatch(entry)
            ?.group(1);

        final publishedRaw = RegExp(r'<published>([^<]+)</published>')
            .firstMatch(entry)
            ?.group(1)
            ?.trim();

        final url = linkHref ?? 'https://www.youtube.com/watch?v=$videoId';
        final isShorts = url.contains('/shorts/');

        videos.add(
          YoutubeVideo(
            id: videoId,
            title: title,
            url: url,
            thumbnailUrl: 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
            publishedAt: publishedRaw != null
                ? DateTime.tryParse(publishedRaw)
                : null,
            isShorts: isShorts,
          ),
        );
      }

      return YoutubeChannel(
        channelId: channelId,
        name: channelName,
        inputUrl: inputUrl,
        videos: videos,
        lastUpdatedAt: DateTime.now(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<String?> _resolveChannelId(String input) async {
    // 1. 채널 ID(UC...)를 직접 입력한 경우
    if (RegExp(r'^UC[a-zA-Z0-9_-]{20,}$').hasMatch(input)) {
      return input;
    }

    // 2. URL 안에 /channel/UC...가 포함된 경우
    final directMatch = RegExp(r'/channel/(UC[a-zA-Z0-9_-]{20,})')
        .firstMatch(input);
    if (directMatch != null) {
      return directMatch.group(1);
    }

    // 3. @핸들명 또는 유튜브 채널 URL 정규화 후 HTML에서 채널 ID 추출
    String url = input;
    if (url.startsWith('@')) {
      url = 'https://www.youtube.com/$url';
    } else if (!url.startsWith('http://') && !url.startsWith('https://')) {
      if (url.contains('youtube.com') || url.contains('youtu.be')) {
        url = 'https://$url';
      } else {
        url = 'https://www.youtube.com/@$url';
      }
    }

    try {
      final resp = await http
          .get(Uri.parse(url), headers: _headers)
          .timeout(const Duration(seconds: 10));
      if (resp.statusCode != 200) return null;

      final html = utf8.decode(resp.bodyBytes, allowMalformed: true);

      final patterns = [
        RegExp(r'"externalId"\s*:\s*"(UC[a-zA-Z0-9_-]{20,})"'),
        RegExp(r'"channelId"\s*:\s*"(UC[a-zA-Z0-9_-]{20,})"'),
        RegExp(
          r'<meta[^>]+itemprop="identifier"[^>]+content="(UC[a-zA-Z0-9_-]{20,})"',
        ),
        RegExp(r'https://www\.youtube\.com/channel/(UC[a-zA-Z0-9_-]{20,})'),
      ];

      for (final p in patterns) {
        final match = p.firstMatch(html);
        if (match != null) return match.group(1);
      }
    } catch (_) {}

    return null;
  }

  String _decodeXml(String input) {
    return input
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');
  }
}
