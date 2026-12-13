import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:i_use_app/models/focus_feed_models.dart';
import 'package:i_use_app/responsive/breakpoint.dart';
import 'package:i_use_app/responsive/responsive_center.dart';
import 'package:i_use_app/screens/feed_webview_screen.dart';
import 'package:i_use_app/screens/offline_reader_screen.dart';
import 'package:i_use_app/services/offline_page_service.dart';
import 'package:i_use_app/services/youtube_rss_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

enum _FeedTabMode { online, offline, youtube }

class FocusFeedScreen extends StatefulWidget {
  const FocusFeedScreen({super.key});

  @override
  State<FocusFeedScreen> createState() => _FocusFeedScreenState();
}

class _FocusFeedScreenState extends State<FocusFeedScreen> {
  static const String _onlineCategoriesKey = 'focus_online_categories';
  static const String _onlineItemsKey = 'focus_online_items';
  static const String _offlineCategoriesKey = 'focus_offline_categories';
  static const String _offlineItemsKey = 'focus_offline_items';
  static const String _offlineCopiedAtKey = 'focus_offline_copied_at';
  static const String _dashboardCountKey = 'dashboard_focus_count';
  static const String _syncDeleteKey = 'focus_sync_delete_offline';
  static const String _youtubeChannelsKey = 'focus_youtube_channels';

  static const List<String> _defaultCategories = ['게임', 'IT', '음악', '뉴스'];

  final OfflinePageService _offlinePageService = OfflinePageService();
  final YoutubeRssService _youtubeService = YoutubeRssService();

  String? _copyingItemId;
  bool _isRefreshingYoutube = false;

  _FeedTabMode _mode = _FeedTabMode.online;

  // 온라인 글 삭제 시 오프라인 저장본 연동 삭제 여부 (기본값 OFF)
  bool _syncDeleteToOffline = false;

  // 안 읽음만 보기 필터
  bool _onlyUnread = false;

  // 온라인 상태
  List<String> _onlineCategories = List.from(_defaultCategories);
  List<FocusFeedItem> _onlineItems = [];

  // 오프라인 상태 (개별 복사된 독립 사본)
  List<String> _offlineCategories = List.from(_defaultCategories);
  List<FocusFeedItem> _offlineItems = [];
  String? _offlineCopiedAt;

  // 유튜브 등록 채널 목록
  List<YoutubeChannel> _youtubeChannels = [];

  // 현재 선택된 카테고리 필터
  String _selectedCategory = '전체';

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();

    final savedOnlineCats = prefs.getStringList(_onlineCategoriesKey);
    final savedOnlineItems = prefs.getString(_onlineItemsKey);
    final savedOfflineCats = prefs.getStringList(_offlineCategoriesKey);
    final savedOfflineItems = prefs.getString(_offlineItemsKey);
    final savedCopiedAt = prefs.getString(_offlineCopiedAtKey);
    final savedSyncDelete = prefs.getBool(_syncDeleteKey) ?? false;
    final savedYoutube = prefs.getString(_youtubeChannelsKey);

    if (!mounted) return;
    setState(() {
      if (savedOnlineCats != null && savedOnlineCats.isNotEmpty) {
        _onlineCategories = savedOnlineCats;
      }
      if (savedOnlineItems != null) {
        final decoded = jsonDecode(savedOnlineItems) as List<dynamic>;
        _onlineItems = decoded
            .map((e) => FocusFeedItem.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (savedOfflineCats != null && savedOfflineCats.isNotEmpty) {
        _offlineCategories = savedOfflineCats;
      }
      if (savedOfflineItems != null) {
        final decoded = jsonDecode(savedOfflineItems) as List<dynamic>;
        _offlineItems = decoded
            .map((e) => FocusFeedItem.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      if (savedYoutube != null) {
        final decoded = jsonDecode(savedYoutube) as List<dynamic>;
        _youtubeChannels = decoded
            .map((e) => YoutubeChannel.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      _offlineCopiedAt = savedCopiedAt;
      _syncDeleteToOffline = savedSyncDelete;
    });
  }

  Future<void> _saveOnlineData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_onlineCategoriesKey, _onlineCategories);
    await prefs.setString(
      _onlineItemsKey,
      jsonEncode(_onlineItems.map((e) => e.toJson()).toList()),
    );
    await prefs.setInt(_dashboardCountKey, _onlineItems.length);
  }

  Future<void> _saveOfflineData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_offlineCategoriesKey, _offlineCategories);
    await prefs.setString(
      _offlineItemsKey,
      jsonEncode(_offlineItems.map((e) => e.toJson()).toList()),
    );
    if (_offlineCopiedAt != null) {
      await prefs.setString(_offlineCopiedAtKey, _offlineCopiedAt!);
    }
  }

  Future<void> _saveYoutubeData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _youtubeChannelsKey,
      jsonEncode(_youtubeChannels.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _saveSyncDeleteSetting(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_syncDeleteKey, value);
  }

  // 포커스 피드 설정 다이얼로그
  void _showSettingsDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('포커스 피드 설정'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade100,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline, size: 18, color: Colors.teal),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '기본 동작: 오프라인에서 글을 삭제해도 온라인 원본은 삭제되지 않습니다.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.black87,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      '온라인 삭제 시 오프라인 연동',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    subtitle: Text(
                      _syncDeleteToOffline
                          ? '온라인에서 글을 삭제하면 오프라인 저장본도 함께 삭제됩니다.'
                          : '온라인에서 글을 삭제해도 오프라인 저장본은 유지됩니다. (기본값)',
                      style: const TextStyle(fontSize: 12, height: 1.35),
                    ),
                    value: _syncDeleteToOffline,
                    onChanged: (value) {
                      setState(() {
                        _syncDeleteToOffline = value;
                      });
                      setDialogState(() {});
                      _saveSyncDeleteSetting(value);
                    },
                  ),
                ],
              ),
              actions: [
                FilledButton(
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

  // 선택한 항목 1개만 본문+이미지까지 받아 오프라인 박스로 개별 복사
  Future<void> _copyItemToOffline(FocusFeedItem item) async {
    if (_copyingItemId != null) return;

    final existingIdx = _offlineItems.indexWhere((e) => e.id == item.id);
    if (existingIdx != -1 &&
        (_offlineItems[existingIdx].offlineBlocks.isNotEmpty ||
            _offlineItems[existingIdx].offlineContent.isNotEmpty)) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"${item.title}" 항목은 이미 오프라인에 저장되어 있습니다.'),
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }

    setState(() {
      _copyingItemId = item.id;
    });

    final fetched = await _offlinePageService.fetchOfflineArticle(
      item.id,
      item.url,
    );

    final now = DateTime.now();
    final timeStr =
        '${now.month}/${now.day} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    final offlineCopy = item.copy(
      offlineContent: fetched.content,
      offlineBlocks: fetched.blocks,
    );

    if (!mounted) return;
    setState(() {
      _copyingItemId = null;
      if (!_offlineCategories.contains(item.category)) {
        _offlineCategories.add(item.category);
      }
      if (existingIdx != -1) {
        _offlineItems[existingIdx] = offlineCopy;
      } else {
        _offlineItems.insert(0, offlineCopy);
      }
      _offlineCopiedAt = timeStr;
    });

    await _saveOfflineData();

    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final imgText = fetched.savedImageCount > 0
        ? ' (사진 ${fetched.savedImageCount}장 포함)'
        : '';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(fetched.notice ?? '"${item.title}" 오프라인 저장 완료$imgText'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _switchMode(_FeedTabMode nextMode) {
    setState(() {
      _mode = nextMode;
      if (nextMode != _FeedTabMode.youtube) {
        final targetCats = nextMode == _FeedTabMode.online
            ? _onlineCategories
            : _offlineCategories;
        if (_selectedCategory != '전체' &&
            !targetCats.contains(_selectedCategory)) {
          _selectedCategory = '전체';
        }
      }
    });

    // 유튜브 탭 진입 시 등록 채널 자동 갱신
    if (nextMode == _FeedTabMode.youtube && _youtubeChannels.isNotEmpty) {
      _refreshAllYoutubeChannels(silent: true);
    }
  }

  // 읽음 상태 변경 (온라인/오프라인 각각 독립 유지)
  void _setItemReadState(FocusFeedItem item, bool isRead) {
    final isOnline = _mode == _FeedTabMode.online;
    final list = isOnline ? _onlineItems : _offlineItems;
    final idx = list.indexWhere((e) => e.id == item.id);
    if (idx == -1 || list[idx].isRead == isRead) return;

    setState(() {
      list[idx] = list[idx].copy(isRead: isRead);
    });

    if (isOnline) {
      _saveOnlineData();
    } else {
      _saveOfflineData();
    }
  }

  // 오프라인 리더에서 메모 수정 시 반영
  void _updateOfflineMemo(String itemId, String newMemo) {
    final idx = _offlineItems.indexWhere((e) => e.id == itemId);
    if (idx == -1) return;
    setState(() {
      _offlineItems[idx] = _offlineItems[idx].copy(memo: newMemo);
    });
    _saveOfflineData();
  }

  // 등록된 유튜브 채널 전체 최신 영상 갱신
  Future<void> _refreshAllYoutubeChannels({bool silent = false}) async {
    if (_isRefreshingYoutube || _youtubeChannels.isEmpty) return;
    setState(() => _isRefreshingYoutube = true);

    final updated = <YoutubeChannel>[];
    for (final ch in _youtubeChannels) {
      final fetched = await _youtubeService.fetchChannelFeed(
        channelId: ch.channelId,
        inputUrl: ch.inputUrl,
        fallbackName: ch.name,
      );
      updated.add(fetched ?? ch);
    }

    if (!mounted) return;
    setState(() {
      _youtubeChannels = updated;
      _isRefreshingYoutube = false;
    });
    await _saveYoutubeData();

    if (!silent && mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('유튜브 최신 영상을 갱신했습니다.'),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  // 유튜브 채널 추가 다이얼로그
  void _showAddYoutubeChannelDialog() {
    final controller = TextEditingController();
    bool isLoading = false;
    String? errorMsg;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('유튜브 채널 추가'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    '채널 링크나 @핸들명을 입력하면 최신 영상을 자동으로 불러옵니다.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    enabled: !isLoading,
                    decoration: const InputDecoration(
                      labelText: '채널 주소 또는 @핸들',
                      hintText: '예: https://youtube.com/@침착맨',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (errorMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      errorMsg!,
                      style: const TextStyle(fontSize: 12, color: Colors.red),
                    ),
                  ],
                  if (isLoading) ...[
                    const SizedBox(height: 12),
                    const Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 10),
                        Text(
                          '채널 정보와 최신 영상을 불러오는 중...',
                          style: TextStyle(fontSize: 12),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isLoading ? null : () => Navigator.pop(context),
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: isLoading
                      ? null
                      : () async {
                          final raw = controller.text.trim();
                          if (raw.isEmpty) return;

                          setDialogState(() {
                            isLoading = true;
                            errorMsg = null;
                          });

                          final channel = await _youtubeService
                              .resolveAndFetchChannel(raw);

                          if (!context.mounted) return;

                          if (channel == null) {
                            setDialogState(() {
                              isLoading = false;
                              errorMsg = '채널을 찾지 못했습니다. 유튜브 채널 주소를 다시 확인해 주세요.';
                            });
                            return;
                          }

                          final exists = _youtubeChannels.any(
                            (c) => c.channelId == channel.channelId,
                          );
                          if (exists) {
                            setDialogState(() {
                              isLoading = false;
                              errorMsg = '이미 등록된 채널입니다.';
                            });
                            return;
                          }

                          setState(() {
                            _youtubeChannels.insert(0, channel);
                          });
                          await _saveYoutubeData();
                          if (!context.mounted) return;
                          Navigator.pop(context);
                        },
                  child: const Text('추가'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _deleteYoutubeChannel(YoutubeChannel channel) {
    setState(() {
      _youtubeChannels.removeWhere((c) => c.channelId == channel.channelId);
    });
    _saveYoutubeData();
  }

  // 유튜브 영상 클릭 시 공식 유튜브 앱으로 바로 열기 (실패 시 인앱 웹뷰 폴백)
  Future<void> _openYoutubeVideo(YoutubeVideo video) async {
    final uri = Uri.parse(video.url);
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) return;
    } catch (_) {}

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) =>
            FeedWebViewScreen(title: video.title, url: video.url),
      ),
    );
  }

  // 카테고리 추가 다이얼로그 (온라인 모드)
  void _showAddCategoryDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('카테고리 추가'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: '예: 주식, IT, 웹툰, 쇼핑',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isEmpty ||
                  name == '전체' ||
                  _onlineCategories.contains(name)) {
                return;
              }
              setState(() {
                _onlineCategories.add(name);
                _selectedCategory = name;
              });
              _saveOnlineData();
              Navigator.pop(context);
            },
            child: const Text('추가'),
          ),
        ],
      ),
    );
  }

  // 카테고리 삭제 (온라인/오프라인 각각 독립 삭제)
  void _deleteCategory(String category) {
    final isOnline = _mode == _FeedTabMode.online;
    final targetCats = isOnline ? _onlineCategories : _offlineCategories;
    if (targetCats.length <= 1) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('카테고리는 최소 1개 이상 있어야 합니다.'),
          duration: Duration(seconds: 1),
        ),
      );
      return;
    }

    setState(() {
      targetCats.remove(category);
      if (_selectedCategory == category) {
        _selectedCategory = '전체';
      }
    });

    if (isOnline) {
      _saveOnlineData();
    } else {
      _saveOfflineData();
    }
  }

  // 카테고리 순서 변경 다이얼로그
  void _showReorderCategoryDialog() {
    final isOnline = _mode == _FeedTabMode.online;
    final sourceCats = isOnline ? _onlineCategories : _offlineCategories;
    final tempList = List<String>.from(sourceCats);

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('카테고리 순서 변경'),
              content: SizedBox(
                width: 300,
                height: (tempList.length * 52.0).clamp(120.0, 320.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '우측 손잡이를 드래그해 순서를 바꾸세요. ("전체"는 맨 앞 고정)',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ReorderableListView.builder(
                        buildDefaultDragHandles: false,
                        itemCount: tempList.length,
                        // ignore: deprecated_member_use
                        onReorder: (oldIndex, newIndex) {
                          setDialogState(() {
                            if (newIndex > oldIndex) newIndex -= 1;
                            final moved = tempList.removeAt(oldIndex);
                            tempList.insert(newIndex, moved);
                          });
                        },
                        itemBuilder: (context, index) {
                          final cat = tempList[index];
                          return ListTile(
                            key: ValueKey(cat),
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 4,
                            ),
                            leading: Text(
                              '${index + 1}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.teal,
                              ),
                            ),
                            title: Text(cat),
                            trailing: ReorderableDragStartListener(
                              index: index,
                              child: const Padding(
                                padding: EdgeInsets.all(8.0),
                                child: Icon(Icons.drag_handle),
                              ),
                            ),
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
                  child: const Text('취소'),
                ),
                FilledButton(
                  onPressed: () {
                    setState(() {
                      if (isOnline) {
                        _onlineCategories = tempList;
                      } else {
                        _offlineCategories = tempList;
                      }
                    });
                    if (isOnline) {
                      _saveOnlineData();
                    } else {
                      _saveOfflineData();
                    }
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

  // 소식 등록 다이얼로그 (온라인 모드)
  void _showAddFeedDialog() {
    final titleController = TextEditingController();
    final memoController = TextEditingController();
    final urlController = TextEditingController();

    String selectedCat =
        _selectedCategory != '전체' &&
            _onlineCategories.contains(_selectedCategory)
        ? _selectedCategory
        : _onlineCategories.first;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('새 소식 등록 (온라인)'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '카테고리',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: _onlineCategories.map((cat) {
                        return ChoiceChip(
                          label: Text(cat),
                          visualDensity: VisualDensity.compact,
                          selected: selectedCat == cat,
                          onSelected: (_) {
                            setDialogState(() => selectedCat = cat);
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleController,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: '제목',
                        hintText: '예: 신규 패치 노트 공개',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: memoController,
                      decoration: const InputDecoration(
                        labelText: '메모 (선택)',
                        hintText: '핵심 내용이나 간단한 메모',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: urlController,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: '링크 URL (선택)',
                        hintText: 'https://...',
                        border: OutlineInputBorder(),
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
                    final title = titleController.text.trim();
                    if (title.isEmpty) return;

                    final newItem = FocusFeedItem(
                      id: DateTime.now().millisecondsSinceEpoch.toString(),
                      category: selectedCat,
                      title: title,
                      memo: memoController.text.trim(),
                      url: urlController.text.trim(),
                      createdAt: DateTime.now(),
                    );

                    setState(() {
                      _onlineItems.insert(0, newItem);
                    });
                    _saveOnlineData();
                    Navigator.pop(context);
                  },
                  child: const Text('등록'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // 소식 삭제 (오프라인 이미지 폴더도 함께 정리)
  void _deleteItem(FocusFeedItem item) {
    final isOnline = _mode == _FeedTabMode.online;
    bool alsoDeletedOffline = false;

    setState(() {
      if (isOnline) {
        _onlineItems.remove(item);
        if (_syncDeleteToOffline) {
          final beforeLen = _offlineItems.length;
          _offlineItems.removeWhere((e) => e.id == item.id);
          alsoDeletedOffline = _offlineItems.length < beforeLen;
        }
      } else {
        _offlineItems.remove(item);
      }
    });

    if (isOnline) {
      _saveOnlineData();
      if (alsoDeletedOffline) {
        _saveOfflineData();
        _offlinePageService.deleteOfflineImages(item.id);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"${item.title}" 온라인 및 오프라인 저장본을 함께 삭제했습니다.'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } else {
      _saveOfflineData();
      _offlinePageService.deleteOfflineImages(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOnline = _mode == _FeedTabMode.online;
    final isOffline = _mode == _FeedTabMode.offline;
    final isYoutube = _mode == _FeedTabMode.youtube;

    return Scaffold(
      appBar: AppBar(
        title: const Text('포커스 피드'),
        actions: [
          if (isYoutube)
            IconButton(
              tooltip: '최신 영상 새로고침',
              icon: _isRefreshingYoutube
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh),
              onPressed: _isRefreshingYoutube
                  ? null
                  : () => _refreshAllYoutubeChannels(silent: false),
            ),
          TextButton.icon(
            onPressed: _showSettingsDialog,
            icon: const Icon(Icons.settings_outlined, size: 18),
            label: const Text('설정'),
          ),
        ],
      ),
      body: ResponsiveCenter(
        maxContentWidth: Breakpoint.deskTop,
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. 상단 3분할 모드 박스 ([온라인] [오프라인] [유튜브])
            Row(
              children: [
                Expanded(
                  child: _buildModeBox(
                    isSelected: isOnline,
                    activeColor: Colors.teal,
                    bgColor: Colors.teal.shade50,
                    title: '온라인',
                    subtitle: '${_onlineItems.length}건',
                    icon: Icons.cloud_outlined,
                    onTap: () => _switchMode(_FeedTabMode.online),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildModeBox(
                    isSelected: isOffline,
                    activeColor: Colors.deepOrange,
                    bgColor: Colors.orange.shade50,
                    title: '오프라인',
                    subtitle: '${_offlineItems.length}건',
                    icon: Icons.offline_pin_outlined,
                    onTap: () => _switchMode(_FeedTabMode.offline),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _buildModeBox(
                    isSelected: isYoutube,
                    activeColor: Colors.red.shade700,
                    bgColor: Colors.red.shade50,
                    title: '유튜브',
                    subtitle: '${_youtubeChannels.length}채널',
                    icon: Icons.play_circle_outline,
                    onTap: () => _switchMode(_FeedTabMode.youtube),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // 2. 탭별 본문 영역
            Expanded(
              child: isYoutube
                  ? _buildYoutubeBody()
                  : _buildArticleBody(isOnline: isOnline),
            ),
          ],
        ),
      ),
      floatingActionButton: isOffline
          ? null
          : FloatingActionButton(
              onPressed: isYoutube
                  ? _showAddYoutubeChannelDialog
                  : _showAddFeedDialog,
              tooltip: isYoutube ? '유튜브 채널 추가' : '소식 등록',
              child: const Icon(Icons.add),
            ),
    );
  }

  Widget _buildArticleBody({required bool isOnline}) {
    final activeCategories = isOnline ? _onlineCategories : _offlineCategories;
    final activeItems = isOnline ? _onlineItems : _offlineItems;

    final categoryFiltered = _selectedCategory == '전체'
        ? activeItems
        : activeItems.where((e) => e.category == _selectedCategory).toList();

    final unreadCount = categoryFiltered.where((e) => !e.isRead).length;
    final displayItems = _onlyUnread
        ? categoryFiltered.where((e) => !e.isRead).toList()
        : categoryFiltered;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 카테고리 필터 칩 + 순서 변경 버튼
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text('전체'),
                        selected: _selectedCategory == '전체',
                        onSelected: (_) {
                          setState(() => _selectedCategory = '전체');
                        },
                      ),
                    ),
                    for (final cat in activeCategories)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InputChip(
                          label: Text(cat),
                          selected: _selectedCategory == cat,
                          onSelected: (_) {
                            setState(() => _selectedCategory = cat);
                          },
                          onDeleted: () => _deleteCategory(cat),
                        ),
                      ),
                    if (isOnline)
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 16),
                        label: const Text('추가'),
                        onPressed: _showAddCategoryDialog,
                      ),
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: '카테고리 순서 변경',
              icon: const Icon(Icons.reorder),
              onPressed: _showReorderCategoryDialog,
            ),
          ],
        ),
        const SizedBox(height: 6),

        // 안 읽음만 보기 필터 + 읽음 전환 안내
        Row(
          children: [
            FilterChip(
              label: Text(
                '안 읽음 ($unreadCount)',
                style: const TextStyle(fontSize: 12),
              ),
              visualDensity: VisualDensity.compact,
              selected: _onlyUnread,
              onSelected: (val) {
                setState(() => _onlyUnread = val);
              },
            ),
            const Spacer(),
            const Text(
              '길게 눌러 읽음/안 읽음 전환',
              style: TextStyle(fontSize: 11, color: Colors.black45),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // 기사 리스트
        Expanded(
          child: displayItems.isEmpty
              ? Center(
                  child: Text(
                    _onlyUnread
                        ? '안 읽은 소식이 없습니다.'
                        : isOnline
                        ? '등록된 소식이 없습니다.\n우측 하단 + 버튼으로 추가해 보세요.'
                        : '오프라인에 저장된 소식이 없습니다.\n온라인 목록에서 필요한 항목을 개별 복사해 보세요.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.black54),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 80),
                  itemCount: displayItems.length,
                  itemBuilder: (context, index) {
                    return _buildFeedCard(
                      displayItems[index],
                      isOnline: isOnline,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildYoutubeBody() {
    if (_youtubeChannels.isEmpty) {
      return const Center(
        child: Text(
          '등록된 유튜브 채널이 없습니다.\n우측 하단 + 버튼으로 원하는 채널 링크를 추가해 보세요.\n\n영상 클릭 시 유튜브 앱으로 바로 열려\n프리미엄 혜택이 그대로 적용됩니다.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.black54, height: 1.5),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () => _refreshAllYoutubeChannels(silent: false),
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 80),
        itemCount: _youtubeChannels.length,
        itemBuilder: (context, index) {
          return _buildYoutubeChannelSection(_youtubeChannels[index]);
        },
      ),
    );
  }

  Widget _buildYoutubeChannelSection(YoutubeChannel channel) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.play_circle_filled,
                color: Colors.red.shade700,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  channel.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Text(
                '최신 ${channel.videos.length}개',
                style: const TextStyle(fontSize: 11, color: Colors.black45),
              ),
              IconButton(
                tooltip: '채널 삭제',
                icon: const Icon(Icons.delete_outline, size: 19),
                visualDensity: VisualDensity.compact,
                onPressed: () => _deleteYoutubeChannel(channel),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (channel.videos.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text(
                '불러온 영상이 없습니다. 상단 새로고침을 눌러주세요.',
                style: TextStyle(fontSize: 12, color: Colors.black45),
              ),
            )
          else
            SizedBox(
              height: 176,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: channel.videos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, idx) {
                  return _buildYoutubeVideoCard(channel.videos[idx]);
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildYoutubeVideoCard(YoutubeVideo video) {
    final dateStr = _formatRelativeDate(video.publishedAt);

    return GestureDetector(
      onTap: () => _openYoutubeVideo(video),
      child: SizedBox(
        width: 200,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.network(
                      video.thumbnailUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Container(
                        color: Colors.grey.shade200,
                        child: const Icon(Icons.play_arrow, size: 32),
                      ),
                    ),
                  ),
                ),
                if (video.isShorts)
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black87,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'Shorts',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              video.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.3,
              ),
            ),
            if (dateStr.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                dateStr,
                style: const TextStyle(fontSize: 11, color: Colors.black45),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatRelativeDate(DateTime? dt) {
    if (dt == null) return '';
    final diff = DateTime.now().difference(dt.toLocal());
    if (diff.inMinutes < 60) return '${diff.inMinutes.clamp(1, 59)}분 전';
    if (diff.inHours < 24) return '${diff.inHours}시간 전';
    if (diff.inDays < 7) return '${diff.inDays}일 전';
    final local = dt.toLocal();
    return '${local.year}.${local.month.toString().padLeft(2, '0')}.${local.day.toString().padLeft(2, '0')}';
  }

  Widget _buildModeBox({
    required bool isSelected,
    required Color activeColor,
    required Color bgColor,
    required String title,
    required String subtitle,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? bgColor : Colors.grey.shade100,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? activeColor : Colors.grey.shade300,
            width: isSelected ? 1.8 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: isSelected ? activeColor : Colors.black54,
              size: 20,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: isSelected ? activeColor : Colors.black87,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedCard(FocusFeedItem item, {required bool isOnline}) {
    final hasUrl = item.url.trim().isNotEmpty;
    final isSavedOffline = _offlineItems.any((e) => e.id == item.id);
    final isCopying = _copyingItemId == item.id;
    final isRead = item.isRead;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: isRead ? Colors.grey.shade200 : Colors.white,
      elevation: isRead ? 0 : 1,
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 16, right: 8),
        onLongPress: () {
          final nextRead = !item.isRead;
          _setItemReadState(item, nextRead);
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(nextRead ? '읽음으로 표시했습니다.' : '안 읽음으로 변경했습니다.'),
              duration: const Duration(seconds: 1),
            ),
          );
        },
        onTap: () {
          // 오프라인 모드: 읽음 처리 후 오프라인 리더 열기
          if (!isOnline) {
            _setItemReadState(item, true);
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => OfflineReaderScreen(
                  item: item.copy(isRead: true),
                  onMemoSaved: (newMemo) =>
                      _updateOfflineMemo(item.id, newMemo),
                ),
              ),
            );
            return;
          }

          // 온라인 모드: 읽음 처리 후 실시간 웹페이지 열기
          if (!hasUrl) {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('등록된 링크 주소가 없습니다.'),
                duration: Duration(seconds: 2),
              ),
            );
            return;
          }

          _setItemReadState(item, true);
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) =>
                  FeedWebViewScreen(title: item.title, url: item.url),
            ),
          );
        },
        title: Text(
          '[${item.category}] ${item.title}',
          style: TextStyle(
            fontWeight: isRead ? FontWeight.w500 : FontWeight.bold,
            color: isRead ? Colors.grey.shade600 : Colors.black87,
          ),
        ),
        subtitle: item.memo.isNotEmpty
            ? Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  item.memo,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: isRead ? Colors.grey.shade500 : Colors.black54,
                  ),
                ),
              )
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isOnline)
              isCopying
                  ? const Padding(
                      padding: EdgeInsets.all(12.0),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : IconButton(
                      tooltip: isSavedOffline ? '오프라인 저장됨' : '오프라인에 복사',
                      icon: Icon(
                        isSavedOffline
                            ? Icons.offline_pin
                            : Icons.download_for_offline_outlined,
                        size: 21,
                        color: isSavedOffline ? Colors.deepOrange : Colors.teal,
                      ),
                      onPressed: () => _copyItemToOffline(item),
                    ),
            IconButton(
              tooltip: '삭제',
              icon: Icon(
                Icons.delete_outline,
                size: 20,
                color: isRead ? Colors.grey.shade600 : null,
              ),
              onPressed: () => _deleteItem(item),
            ),
          ],
        ),
      ),
    );
  }
}
