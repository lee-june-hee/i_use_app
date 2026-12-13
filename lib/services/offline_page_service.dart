import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:i_use_app/models/focus_feed_models.dart';
import 'package:path_provider/path_provider.dart';

class OfflineFetchResult {
  final String content;
  final List<OfflineBlock> blocks;
  final int savedImageCount;
  final bool isSuccess;
  final String? notice;

  OfflineFetchResult({
    required this.content,
    required this.blocks,
    this.savedImageCount = 0,
    required this.isSuccess,
    this.notice,
  });
}

class OfflinePageService {
  // HTML class/id 속성 이름으로 댓글·공유·추천·광고 영역 식별 (한글 본문 단어 미사용)
  static final RegExp _noiseAttrPattern = RegExp(
    r'(?:^|[\s_-])('
    r'comment|comments|reply|replies|cbox|u_cbox|'
    r'share|sns|social|bookmark|scrap|like|reaction|emotion|empathy|'
    r'related|recommend|popular|ranking|trending|hotnews|more_news|'
    r'banner|advert|adsense|ad_wrap|ad_box|sponsor|'
    r'popup|modal|layer|toast|tooltip|dimmed|'
    r'breadcrumb|copyright|footer|header|gnb|lnb|snb|sidebar|widget|'
    r'login|member|toolbar|util|subscribe|newsletter|print|copy_url'
    r')(?:$|[\s_-])',
    caseSensitive: false,
  );

  // 아이콘·버튼·트래킹 픽셀 등 본문과 무관한 이미지 URL 제외 패턴
  static final RegExp _noiseImageUrlPattern = RegExp(
    r'(icon|logo|btn_|button|avatar|profile|emoji|emoticon|blank|spacer|pixel|loading|spinner|badge|banner_ad|\.svg(\?|$)|^data:)',
    caseSensitive: false,
  );

  static const Map<String, String> _baseHeaders = {
    'User-Agent': 'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'ko-KR,ko;q=0.9,en-US;q=0.8,en;q=0.7',
  };

  String _normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return 'https://$trimmed';
  }

  /// URL에서 본문 텍스트 + 이미지를 순서대로 추출해 로컬에 저장
  Future<OfflineFetchResult> fetchOfflineArticle(
    String itemId,
    String rawUrl,
  ) async {
    if (rawUrl.trim().isEmpty) {
      return OfflineFetchResult(
        content: '',
        blocks: const [],
        isSuccess: true,
        notice: '링크가 없어 제목과 메모만 오프라인에 저장했습니다.',
      );
    }

    try {
      final pageUri = Uri.parse(_normalizeUrl(rawUrl));
      final response = await http
          .get(pageUri, headers: _baseHeaders)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) {
        return OfflineFetchResult(
          content: '',
          blocks: const [],
          isSuccess: false,
          notice: '페이지 응답 오류(${response.statusCode})로 메모만 저장했습니다.',
        );
      }

      final html = utf8.decode(response.bodyBytes, allowMalformed: true);
      final rawBlocks = _extractRawBlocks(html, pageUri);

      if (rawBlocks.isEmpty) {
        return OfflineFetchResult(
          content: '',
          blocks: const [],
          isSuccess: false,
          notice: '본문 추출이 제한된 사이트여서 제목과 메모만 저장했습니다.',
        );
      }

      // 이미지 블록 다운로드 후 로컬 경로로 치환 (최대 10장)
      final finalBlocks = <OfflineBlock>[];
      final downloadedUrls = <String>{};
      int savedImages = 0;
      const int maxImages = 10;

      Directory? imageDir;

      for (final block in rawBlocks) {
        if (block.type != 'image') {
          finalBlocks.add(block);
          continue;
        }

        if (savedImages >= maxImages) continue;
        if (downloadedUrls.contains(block.content)) continue;
        downloadedUrls.add(block.content);

        imageDir ??= await _prepareItemImageDir(itemId);
        final localPath = await _downloadImage(
          imageUrl: block.content,
          refererOrigin: pageUri.origin,
          targetDir: imageDir,
          index: savedImages,
        );

        if (localPath != null) {
          finalBlocks.add(OfflineBlock(type: 'image', content: localPath));
          savedImages++;
        }
      }

      final plainText = finalBlocks
          .where((b) => b.type != 'image')
          .map((b) => b.content)
          .join('\n\n');

      return OfflineFetchResult(
        content: _limitLength(plainText),
        blocks: finalBlocks,
        savedImageCount: savedImages,
        isSuccess: true,
      );
    } catch (_) {
      return OfflineFetchResult(
        content: '',
        blocks: const [],
        isSuccess: false,
        notice: '네트워크 오류로 본문을 가져오지 못해 제목과 메모만 저장했습니다.',
      );
    }
  }

  /// 오프라인 글 삭제 시 저장된 이미지 폴더 정리
  Future<void> deleteOfflineImages(String itemId) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDir.path}/offline_images/$itemId');
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<Directory> _prepareItemImageDir(String itemId) async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/offline_images/$itemId');
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    await dir.create(recursive: true);
    return dir;
  }

  Future<String?> _downloadImage({
    required String imageUrl,
    required String refererOrigin,
    required Directory targetDir,
    required int index,
  }) async {
    try {
      final uri = Uri.parse(imageUrl);
      final resp = await http
          .get(
            uri,
            headers: {
              'User-Agent': _baseHeaders['User-Agent']!,
              'Referer': '$refererOrigin/',
              'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 5));

      if (resp.statusCode != 200) return null;

      final bytes = resp.bodyBytes;
      // 4KB 미만(트래킹 픽셀/작은 아이콘) 또는 5MB 초과 제외
      if (bytes.length < 4096 || bytes.length > 5 * 1024 * 1024) return null;

      final contentType = (resp.headers['content-type'] ?? '').toLowerCase();
      if (contentType.isNotEmpty &&
          !contentType.contains('image/') &&
          !contentType.contains('octet-stream')) {
        return null;
      }

      String ext = 'jpg';
      if (contentType.contains('png')) {
        ext = 'png';
      } else if (contentType.contains('webp')) {
        ext = 'webp';
      } else if (contentType.contains('gif')) {
        ext = 'gif';
      }

      final file = File('${targetDir.path}/img_$index.$ext');
      await file.writeAsBytes(bytes, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  List<OfflineBlock> _extractRawBlocks(String html, Uri pageUri) {
    final ogDesc =
        _extractMetaContent(html, 'og:description') ??
        _extractMetaContent(html, 'description') ??
        '';
    final ogImage = _extractMetaContent(html, 'og:image');

    var cleaned = html
        .replaceAll(RegExp(r'<!--[\s\S]*?-->'), ' ')
        .replaceAll(
          RegExp(r'<script\b[^>]*>[\s\S]*?</script>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<style\b[^>]*>[\s\S]*?</style>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<noscript\b[^>]*>[\s\S]*?</noscript>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<template\b[^>]*>[\s\S]*?</template>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<svg\b[^>]*>[\s\S]*?</svg>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<iframe\b[^>]*>[\s\S]*?</iframe>', caseSensitive: false),
          ' ',
        );

    // 1. 시맨틱 본문 태그(<article>, <main>) 우선 탐색
    String targetChunk = cleaned;
    final articleChunk =
        _extractBestSemanticTag(cleaned, 'article') ??
        _extractBestSemanticTag(cleaned, 'main');

    if (articleChunk != null) {
      targetChunk = articleChunk;
    } else {
      final bodyMatch = RegExp(
        r'<body\b[^>]*>([\s\S]*?)</body>',
        caseSensitive: false,
      ).firstMatch(cleaned);
      if (bodyMatch != null) {
        targetChunk = bodyMatch.group(1) ?? cleaned;
      }
    }

    // 2. 공통 비본문 시맨틱 태그 제거
    targetChunk = targetChunk
        .replaceAll(
          RegExp(r'<header\b[^>]*>[\s\S]*?</header>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<nav\b[^>]*>[\s\S]*?</nav>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<footer\b[^>]*>[\s\S]*?</footer>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<aside\b[^>]*>[\s\S]*?</aside>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<form\b[^>]*>[\s\S]*?</form>', caseSensitive: false),
          ' ',
        )
        .replaceAll(
          RegExp(r'<button\b[^>]*>[\s\S]*?</button>', caseSensitive: false),
          ' ',
        );

    // 3. class/id 속성 기반 잡음 블록 제거 (중첩 태그 안전 처리)
    targetChunk = _stripNoiseContainers(targetChunk);

    // 4. 링크만 잔뜩 모여있는 짧은 메뉴/공유 <ul> 리스트 제거
    targetChunk = _stripLinkHeavyLists(targetChunk);

    // 5. 문단 + 소제목 + 이미지 순서대로 블록화
    var blocks = _parseChunkToBlocks(targetChunk, pageUri);

    // 본문에 이미지가 전혀 없고 대표 이미지(og:image)가 있다면 최상단에 1장 보강
    final hasAnyImage = blocks.any((b) => b.type == 'image');
    if (!hasAnyImage && ogImage != null && ogImage.trim().isNotEmpty) {
      final resolvedOg = _resolveImageUrl(ogImage, pageUri);
      if (resolvedOg != null) {
        blocks.insert(0, OfflineBlock(type: 'image', content: resolvedOg));
      }
    }

    final totalTextLen = blocks
        .where((b) => b.type != 'image')
        .fold<int>(0, (sum, b) => sum + b.content.length);

    if (totalTextLen < 40 && ogDesc.trim().isNotEmpty) {
      blocks = [
        ...blocks.where((b) => b.type == 'image'),
        OfflineBlock(type: 'text', content: _decodeHtmlEntities(ogDesc).trim()),
      ];
    }

    return blocks;
  }

  String? _extractBestSemanticTag(String html, String tagName) {
    final matches = RegExp(
      '<$tagName\\b[^>]*>([\\s\\S]*?)</$tagName>',
      caseSensitive: false,
    ).allMatches(html);

    String? best;
    int bestLen = 0;

    for (final m in matches) {
      final inner = m.group(1) ?? '';
      final textLen = inner.replaceAll(RegExp(r'<[^>]+>'), '').trim().length;
      if (textLen > bestLen) {
        bestLen = textLen;
        best = inner;
      }
    }

    return bestLen >= 120 ? best : null;
  }

  /// class/id에 잡음 키워드가 포함된 컨테이너 블록을 중첩 깊이를 추적해 안전하게 제거
  String _stripNoiseContainers(String html) {
    final totalPlainLen = html
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'\s+'), '')
        .length;
    if (totalPlainLen == 0) return html;

    final openPattern = RegExp(
      r'<(div|section|ul|ol|dl|aside|p|nav)\b([^>]*)>',
      caseSensitive: false,
    );
    final attrExtract = RegExp(
      r'''(?:class|id)\s*=\s*(?:"([^"]*)"|'([^']*)')''',
      caseSensitive: false,
    );

    var result = html;
    int searchFrom = 0;

    while (searchFrom < result.length) {
      final match = openPattern.firstMatch(result.substring(searchFrom));
      if (match == null) break;

      final absStart = searchFrom + match.start;
      final absAfterOpen = searchFrom + match.end;
      final tagName = match.group(1)!.toLowerCase();
      final attrs = match.group(2) ?? '';

      bool isNoise = false;
      for (final a in attrExtract.allMatches(attrs)) {
        final val = (a.group(1) ?? a.group(2) ?? '').trim();
        if (val.isNotEmpty && _noiseAttrPattern.hasMatch(val)) {
          isNoise = true;
          break;
        }
      }

      if (!isNoise) {
        searchFrom = absAfterOpen;
        continue;
      }

      final closeEnd = _findMatchingCloseEnd(result, absAfterOpen, tagName);
      if (closeEnd == -1) {
        searchFrom = absAfterOpen;
        continue;
      }

      // 안전장치: 해당 블록이 페이지 전체 텍스트의 60% 이상을 차지하면 본문 래퍼로 간주하고 유지
      final blockTextLen = result
          .substring(absStart, closeEnd)
          .replaceAll(RegExp(r'<[^>]+>'), '')
          .replaceAll(RegExp(r'\s+'), '')
          .length;

      if (blockTextLen > totalPlainLen * 0.6) {
        searchFrom = absAfterOpen;
        continue;
      }

      result = '${result.substring(0, absStart)} ${result.substring(closeEnd)}';
      searchFrom = absStart;
    }

    return result;
  }

  int _findMatchingCloseEnd(String html, int fromIndex, String tagName) {
    final tagToken = RegExp('<(/?)$tagName\\b[^>]*>', caseSensitive: false);
    int depth = 1;

    for (final m in tagToken.allMatches(html, fromIndex)) {
      final isClosing = m.group(1) == '/';
      if (isClosing) {
        depth--;
        if (depth == 0) {
          return m.end;
        }
      } else {
        final raw = m.group(0) ?? '';
        if (!raw.endsWith('/>')) {
          depth++;
        }
      }
    }
    return -1;
  }

  /// 짧은 링크만 나열된 메뉴/공유/추천 <ul> 블록 제거
  String _stripLinkHeavyLists(String html) {
    return html.replaceAllMapped(
      RegExp(r'<ul\b[^>]*>([\s\S]*?)</ul>', caseSensitive: false),
      (match) {
        final inner = match.group(1) ?? '';
        final aCount = RegExp(
          r'<a\b',
          caseSensitive: false,
        ).allMatches(inner).length;
        final liCount = RegExp(
          r'<li\b',
          caseSensitive: false,
        ).allMatches(inner).length;
        if (liCount >= 3 && aCount >= liCount) {
          final plain = inner
              .replaceAll(RegExp(r'<[^>]+>'), ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          // 항목당 평균 글자 수가 18자 미만이면 버튼/메뉴 리스트로 판단
          if (plain.length / liCount < 18) {
            return ' ';
          }
        }
        return match.group(0) ?? '';
      },
    );
  }

  List<OfflineBlock> _parseChunkToBlocks(String chunk, Uri pageUri) {
    final imageTokens = <String, String>{};
    final headingTokens = <String, String>{};
    int imgCounter = 0;
    int headingCounter = 0;

    // 1. <img> 태그를 순서 보존 토큰으로 치환
    var work = chunk.replaceAllMapped(
      RegExp(r'<img\b[^>]*>', caseSensitive: false),
      (m) {
        final tag = m.group(0) ?? '';
        final rawSrc = _extractImageSrc(tag);
        if (rawSrc == null) return ' ';

        final resolved = _resolveImageUrl(rawSrc, pageUri);
        if (resolved == null) return ' ';

        final token = '__OFFLINE_IMG_${imgCounter++}__';
        imageTokens[token] = resolved;
        return '\n$token\n';
      },
    );

    // 2. <h1>~<h3> 소제목을 토큰으로 치환
    work = work.replaceAllMapped(
      RegExp(r'<h([1-3])\b[^>]*>([\s\S]*?)</h\1>', caseSensitive: false),
      (m) {
        final rawHeading = (m.group(2) ?? '')
            .replaceAll(RegExp(r'<[^>]+>'), ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        final decoded = _decodeHtmlEntities(rawHeading).trim();
        if (decoded.length < 3) return ' ';

        final token = '__OFFLINE_HEAD_${headingCounter++}__';
        headingTokens[token] = decoded;
        return '\n$token\n';
      },
    );

    // 3. 문단 구분 태그를 줄바꿈으로 변환 후 나머지 태그 제거
    work = work
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(
            r'</(?:p|div|h[4-6]|li|tr|blockquote|section|figcaption)>',
            caseSensitive: false,
          ),
          '\n\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ');

    work = _decodeHtmlEntities(work);

    final blocks = <OfflineBlock>[];
    String? prevText;
    int charCount = 0;
    const int maxChars = 15000;

    for (final rawLine in work.split('\n')) {
      final line = rawLine.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (line.isEmpty) continue;

      if (imageTokens.containsKey(line)) {
        blocks.add(OfflineBlock(type: 'image', content: imageTokens[line]!));
        continue;
      }

      if (headingTokens.containsKey(line)) {
        final h = headingTokens[line]!;
        if (h != prevText) {
          blocks.add(OfflineBlock(type: 'heading', content: h));
          prevText = h;
          charCount += h.length;
        }
        continue;
      }

      if (line.length <= 2) continue;
      if (line == prevText) continue;

      if (charCount > maxChars) break;
      blocks.add(OfflineBlock(type: 'text', content: line));
      prevText = line;
      charCount += line.length;
    }

    return blocks;
  }

  String? _extractImageSrc(String imgTag) {
    // 지연 로딩 속성 우선 확인 (data-src, data-original, data-lazy-src -> src)
    const attrs = ['data-src', 'data-original', 'data-lazy-src', 'src'];
    for (final attr in attrs) {
      final match = RegExp(
        '''\\b$attr\\s*=\\s*(?:"([^"]+)"|'([^']+)')''',
        caseSensitive: false,
      ).firstMatch(imgTag);
      final val = (match?.group(1) ?? match?.group(2) ?? '').trim();
      if (val.isNotEmpty && !val.startsWith('data:')) {
        return val;
      }
    }
    return null;
  }

  String? _resolveImageUrl(String rawUrl, Uri pageUri) {
    final decoded = _decodeHtmlEntities(rawUrl).trim();
    if (decoded.isEmpty || _noiseImageUrlPattern.hasMatch(decoded)) {
      return null;
    }
    try {
      final resolved = pageUri.resolve(decoded);
      if (resolved.scheme != 'http' && resolved.scheme != 'https') return null;
      return resolved.toString();
    } catch (_) {
      return null;
    }
  }

  String? _extractMetaContent(String html, String key) {
    final pattern1 = RegExp(
      '<meta[^>]+(?:property|name)=["\']$key["\'][^>]+content=["\']([^"\']+)["\']',
      caseSensitive: false,
    );
    final match1 = pattern1.firstMatch(html);
    if (match1 != null) return match1.group(1);

    final pattern2 = RegExp(
      '<meta[^>]+content=["\']([^"\']+)["\'][^>]+(?:property|name)=["\']$key["\']',
      caseSensitive: false,
    );
    return pattern2.firstMatch(html)?.group(1);
  }

  String _decodeHtmlEntities(String input) {
    var result = input
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&');

    result = result.replaceAllMapped(RegExp(r'&#(\d+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '');
      if (code != null && code > 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return m.group(0) ?? '';
    });

    result = result.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (m) {
      final code = int.tryParse(m.group(1) ?? '', radix: 16);
      if (code != null && code > 0 && code <= 0x10FFFF) {
        return String.fromCharCode(code);
      }
      return m.group(0) ?? '';
    });

    return result;
  }

  String _limitLength(String text) {
    const maxChars = 15000;
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars)}\n\n... (이하 생략)';
  }
}
