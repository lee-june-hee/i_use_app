import 'dart:io';

import 'package:flutter/material.dart';
import 'package:i_use_app/models/focus_feed_models.dart';
import 'package:i_use_app/responsive/breakpoint.dart';
import 'package:i_use_app/responsive/responsive_center.dart';
import 'package:i_use_app/screens/feed_webview_screen.dart';

class OfflineReaderScreen extends StatefulWidget {
  final FocusFeedItem item;
  final ValueChanged<String>? onMemoSaved;

  const OfflineReaderScreen({super.key, required this.item, this.onMemoSaved});

  @override
  State<OfflineReaderScreen> createState() => _OfflineReaderScreenState();
}

class _OfflineReaderScreenState extends State<OfflineReaderScreen> {
  final ScrollController _scrollController = ScrollController();
  double _fontSize = 15.5;
  late String _memo;
  bool _showFloatingMemo = false;

  @override
  void initState() {
    super.initState();
    _memo = widget.item.memo;
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _onScroll() {
    // 상단 원래 메모 박스가 화면 위로 넘어가면 플로팅 버튼 표시
    final shouldShow =
        _scrollController.hasClients && _scrollController.offset > 160;
    if (shouldShow != _showFloatingMemo) {
      setState(() {
        _showFloatingMemo = shouldShow;
      });
    }
  }

  // 읽던 위치를 유지한 채 아래에서 올라오는 메모 작성/수정 시트
  void _showMemoSheet() {
    final controller = TextEditingController(text: _memo);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) {
        return Padding(
          padding: EdgeInsets.only(
            left: 16,
            right: 16,
            top: 16,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.edit_note, color: Colors.teal),
                      SizedBox(width: 6),
                      Text(
                        '내 메모',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => Navigator.pop(sheetContext),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: controller,
                autofocus: true,
                maxLines: 5,
                minLines: 3,
                decoration: const InputDecoration(
                  hintText: '글을 읽으며 기억해 둘 핵심 내용이나 생각을 남겨보세요.',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    child: const Text('취소'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    onPressed: () {
                      final updated = controller.text.trim();
                      setState(() {
                        _memo = updated;
                      });
                      widget.onMemoSaved?.call(updated);
                      Navigator.pop(sheetContext);
                      ScaffoldMessenger.of(context).hideCurrentSnackBar();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('메모를 저장했습니다.'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    },
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('저장'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final hasBlocks = item.offlineBlocks.isNotEmpty;
    final hasLegacyContent = item.offlineContent.trim().isNotEmpty;
    final hasUrl = item.url.trim().isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('오프라인 읽기'),
        actions: [
          IconButton(
            tooltip: '글자 작게',
            icon: const Icon(Icons.text_decrease),
            onPressed: () {
              setState(() {
                _fontSize = (_fontSize - 1.5).clamp(12.0, 24.0);
              });
            },
          ),
          IconButton(
            tooltip: '글자 크게',
            icon: const Icon(Icons.text_increase),
            onPressed: () {
              setState(() {
                _fontSize = (_fontSize + 1.5).clamp(12.0, 24.0);
              });
            },
          ),
          if (hasUrl)
            IconButton(
              tooltip: '원본 웹페이지 열기 (온라인 시)',
              icon: const Icon(Icons.open_in_browser),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) =>
                        FeedWebViewScreen(title: item.title, url: item.url),
                  ),
                );
              },
            ),
        ],
      ),
      body: Stack(
        children: [
          ResponsiveCenter(
            maxContentWidth: Breakpoint.deskTop,
            padding: const EdgeInsets.all(16.0),
            child: SingleChildScrollView(
              controller: _scrollController,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 오프라인 배지 + 카테고리
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.orange.shade50,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: Colors.deepOrange.shade200),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.offline_pin,
                              size: 14,
                              color: Colors.deepOrange,
                            ),
                            SizedBox(width: 4),
                            Text(
                              '오프라인 저장본',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.deepOrange,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Chip(
                        label: Text(
                          item.category,
                          style: const TextStyle(fontSize: 12),
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 제목
                  SelectableText(
                    item.title,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 내 메모 (최상단 고정 카드)
                  Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 8, 12),
                    decoration: BoxDecoration(
                      color: Colors.teal.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.teal.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              '내 메모',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.teal,
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _showMemoSheet,
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 15),
                              label: Text(
                                _memo.isEmpty ? '작성' : '수정',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        if (_memo.isNotEmpty)
                          SelectableText(
                            _memo,
                            style: const TextStyle(fontSize: 14, height: 1.45),
                          )
                        else
                          const Text(
                            '기사를 읽으며 중요한 내용이나 생각을 메모로 남겨보세요.',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.black45,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  const Divider(),
                  const SizedBox(height: 12),

                  // 저장된 본문 (문단 + 이미지 순서 유지)
                  if (hasBlocks)
                    ..._buildBlockWidgets(item.offlineBlocks)
                  else if (hasLegacyContent)
                    SelectableText(
                      item.offlineContent,
                      style: TextStyle(
                        fontSize: _fontSize,
                        height: 1.7,
                        color: Colors.black87,
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        '저장된 웹 본문이 없습니다.\n온라인 상태에서 복사 버튼을 다시 눌러 본문을 저장하거나, 상단 브라우저 아이콘으로 원본 링크를 열어주세요.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black54, height: 1.5),
                      ),
                    ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),

          // 스크롤 시 상단 중앙에 떠다니는 플로팅 메모 버튼
          Positioned(
            top: 10,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: !_showFloatingMemo,
              child: AnimatedSlide(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                offset: _showFloatingMemo ? Offset.zero : const Offset(0, -1.2),
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 200),
                  opacity: _showFloatingMemo ? 1.0 : 0.0,
                  child: Center(
                    child: Material(
                      elevation: 4,
                      color: Colors.teal.shade700,
                      shape: const StadiumBorder(),
                      child: InkWell(
                        customBorder: const StadiumBorder(),
                        onTap: _showMemoSheet,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.edit_note,
                                size: 17,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _memo.isEmpty ? '메모 작성' : '내 메모',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildBlockWidgets(List<OfflineBlock> blocks) {
    final widgets = <Widget>[];

    for (final block in blocks) {
      if (block.type == 'image') {
        final file = File(block.content);
        if (!file.existsSync()) continue;
        widgets.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.file(
                    file,
                    fit: BoxFit.scaleDown,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        );
      } else if (block.type == 'heading') {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 8),
            child: SelectableText(
              block.content,
              style: TextStyle(
                fontSize: _fontSize + 2.5,
                fontWeight: FontWeight.bold,
                height: 1.4,
                color: Colors.black,
              ),
            ),
          ),
        );
      } else {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SelectableText(
              block.content,
              style: TextStyle(
                fontSize: _fontSize,
                height: 1.7,
                color: Colors.black87,
              ),
            ),
          ),
        );
      }
    }

    return widgets;
  }
}
