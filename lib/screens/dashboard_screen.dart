import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:i_use_app/models/focus_feed_models.dart';
import 'package:i_use_app/models/spending_models.dart';
import 'package:i_use_app/responsive/breakpoint.dart';
import 'package:i_use_app/responsive/responsive_center.dart';
import 'package:i_use_app/screens/emotion_trash_screen.dart';
import 'package:i_use_app/screens/focus_feed_screen.dart';
import 'package:i_use_app/screens/smart_packing_screen.dart';
import 'package:i_use_app/screens/spending_brake_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  int _focusCount = 0;
  int _unreadFocusCount = 0;
  String _packingSummary = '외출 준비물 체크';
  double? _packingProgress;
  String? _packingProgressLabel;

  int _spendingSaved = 0;
  int _weeklyDefendedAmount = 0;
  int _monthlyDefendedAmount = 0;

  List<SpendingItem> _allSpendingItems = [];
  int _lockedCount = 0;
  int _lockedAmount = 0;
  DateTime? _nearestUnlockAt;

  Timer? _cooldownTimer;

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadDashboardData() async {
    final prefs = await SharedPreferences.getInstance();
    final savedFocusCount = prefs.getInt('dashboard_focus_count') ?? 0;
    final onlineItemsStr = prefs.getString('focus_online_items');
    final savedPacking = prefs.getString('dashboard_packing_summary');
    final savedPackingChecked = prefs.getInt('dashboard_packing_checked');
    final savedPackingTotal = prefs.getInt('dashboard_packing_total');
    final savedSpending = prefs.getInt('dashboard_spending_saved') ?? 0;
    final spendingItemsStr = prefs.getString('spending_items_list');

    int focusCount = savedFocusCount;
    int unreadCount = 0;
    if (onlineItemsStr != null) {
      try {
        final decoded = jsonDecode(onlineItemsStr) as List<dynamic>;
        final items = decoded
            .map((e) => FocusFeedItem.fromJson(e as Map<String, dynamic>))
            .toList();
        focusCount = items.length;
        unreadCount = items.where((e) => !e.isRead).length;
      } catch (_) {}
    }

    List<SpendingItem> spendingItems = [];
    if (spendingItemsStr != null) {
      try {
        final decoded = jsonDecode(spendingItemsStr) as List<dynamic>;
        spendingItems = decoded
            .map((e) => SpendingItem.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _focusCount = focusCount;
      _unreadFocusCount = unreadCount;
      if (savedPacking != null && savedPacking.isNotEmpty) {
        _packingSummary = savedPacking;
      }
      if (savedPackingChecked != null &&
          savedPackingTotal != null &&
          savedPackingTotal > 0) {
        final ratio = (savedPackingChecked / savedPackingTotal).clamp(0.0, 1.0);
        _packingProgress = ratio;
        _packingProgressLabel =
            '준비율 ${(ratio * 100).round()}% ($savedPackingChecked/$savedPackingTotal)';
      } else if (savedPacking != null && savedPacking.isNotEmpty) {
        final parsed = _parsePackingProgress(savedPacking);
        _packingProgress = parsed;
        _packingProgressLabel = parsed != null
            ? '준비율 ${(parsed * 100).round()}%'
            : null;
      } else {
        _packingProgress = null;
        _packingProgressLabel = null;
      }
      _spendingSaved = savedSpending;
      _allSpendingItems = spendingItems;
      _recomputeSpendingSummary(fallbackSaved: savedSpending);
    });

    _syncCooldownTimer();
  }

  double? _parsePackingProgress(String summary) {
    final match = RegExp(r'\((\d+)\s*/\s*(\d+)\)').firstMatch(summary);
    if (match == null) return null;
    final checked = int.tryParse(match.group(1) ?? '');
    final total = int.tryParse(match.group(2) ?? '');
    if (checked == null || total == null || total <= 0) return null;
    return (checked / total).clamp(0.0, 1.0);
  }

  void _recomputeSpendingSummary({int? fallbackSaved}) {
    if (_allSpendingItems.isEmpty) {
      _lockedCount = 0;
      _lockedAmount = 0;
      _nearestUnlockAt = null;
      _weeklyDefendedAmount = 0;
      _monthlyDefendedAmount = 0;
      if (fallbackSaved != null) _spendingSaved = fallbackSaved;
      return;
    }

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startOfWeek = today.subtract(Duration(days: now.weekday - 1));
    final startOfMonth = DateTime(now.year, now.month, 1);

    int defendedSum = 0;
    int weeklySum = 0;
    int monthlySum = 0;
    int lockedCnt = 0;
    int lockedSum = 0;
    DateTime? nearest;

    for (final item in _allSpendingItems) {
      final isExpiredDefended =
          !item.isDefended && !item.isBought && !now.isBefore(item.unlockAt);

      if (item.isDefended || isExpiredDefended) {
        defendedSum += item.price;
        final statsDate = item.statsDate;
        if (!statsDate.isBefore(startOfWeek)) {
          weeklySum += item.price;
        }
        if (!statsDate.isBefore(startOfMonth)) {
          monthlySum += item.price;
        }
      } else if (!item.isBought) {
        lockedCnt++;
        lockedSum += item.price;
        if (nearest == null || item.unlockAt.isBefore(nearest)) {
          nearest = item.unlockAt;
        }
      }
    }

    _spendingSaved = defendedSum;
    _weeklyDefendedAmount = weeklySum;
    _monthlyDefendedAmount = monthlySum;
    _lockedCount = lockedCnt;
    _lockedAmount = lockedSum;
    _nearestUnlockAt = nearest;
  }

  void _syncCooldownTimer() {
    _cooldownTimer?.cancel();
    if (_lockedCount == 0) return;

    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _recomputeSpendingSummary();
      });
      if (_lockedCount == 0) {
        _cooldownTimer?.cancel();
      }
    });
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

  String _formatRemaining(DateTime unlockAt) {
    final diffSec = unlockAt.difference(DateTime.now()).inSeconds;
    if (diffSec <= 0) return '곧 완료';
    final hours = (diffSec ~/ 3600).toString().padLeft(2, '0');
    final mins = ((diffSec % 3600) ~/ 60).toString().padLeft(2, '0');
    final secs = (diffSec % 60).toString().padLeft(2, '0');
    return '$hours:$mins:$secs';
  }

  Future<void> _openSpendingBrake() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const SpendingBrakeScreen()),
    );
    _loadDashboardData();
  }

  @override
  Widget build(BuildContext context) {
    final focusSubtitle = _focusCount == 0
        ? '관심 소식을 등록해 보세요'
        : _unreadFocusCount > 0
        ? '미확인 소식이 있어요'
        : '모든 소식 확인 완료';

    return Scaffold(
      appBar: AppBar(title: const Text('내가 쓰려고 만드는 앱'), centerTitle: true),
      body: SafeArea(
        child: ResponsiveCenter(
          maxContentWidth: Breakpoint.deskTop,
          padding: const EdgeInsets.all(16.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 소비 브레이크 1줄 요약 배너 (진행 중 쿨타임 or 이번 주/달 방어)
              _buildCooldownBanner(),
              const SizedBox(height: 14),

              // 상단 1행 (1. 포커스 피드 / 2. 소비 브레이크)
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: _buildDashboardCard(
                        icon: Icons.bookmarks_outlined,
                        title: '1. 포커스 피드',
                        subtitle: focusSubtitle,
                        badgeText: _unreadFocusCount > 0
                            ? '안 읽은 소식 $_unreadFocusCount건'
                            : null,
                        badgeBgColor: Colors.teal.shade50,
                        badgeBorderColor: Colors.teal.shade200,
                        badgeTextColor: Colors.teal.shade800,
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const FocusFeedScreen(),
                            ),
                          );
                          _loadDashboardData();
                        },
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: _buildDashboardCard(
                        icon: Icons.savings_outlined,
                        title: '2. 소비 브레이크',
                        subtitle: '누적 방어 ${_formatWon(_spendingSaved)}',
                        badgeText: _lockedCount > 0
                            ? '쿨타임 $_lockedCount건 · ${_formatWon(_lockedAmount)}'
                            : null,
                        onTap: _openSpendingBrake,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // 하단 2행 (3. 스마트 짐 체커 / 4. 감정 쓰레기통)
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: _buildDashboardCard(
                        icon: Icons.backpack_outlined,
                        title: '3. 스마트 짐 체커',
                        subtitle: _packingSummary,
                        progressValue: _packingProgress,
                        progressLabel: _packingProgressLabel,
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const SmartPackingScreen(),
                            ),
                          );
                          _loadDashboardData();
                        },
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: _buildDashboardCard(
                        icon: Icons.delete_outline,
                        title: '4. 감정 쓰레기통',
                        subtitle: '글·음성으로 스트레스 비우기',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const EmotionTrashScreen(),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCooldownBanner() {
    final hasCooldown = _lockedCount > 0;

    return GestureDetector(
      onTap: _openSpendingBrake,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: hasCooldown ? Colors.orange.shade50 : Colors.teal.shade50,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: hasCooldown
                ? Colors.deepOrange.shade200
                : Colors.teal.shade200,
          ),
        ),
        child: Row(
          children: [
            Icon(
              hasCooldown ? Icons.timer_outlined : Icons.insights_outlined,
              size: 18,
              color: hasCooldown ? Colors.deepOrange : Colors.teal.shade700,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                hasCooldown
                    ? '쿨타임 $_lockedCount건 진행 중 · 보류 ${_formatWon(_lockedAmount)}'
                    : '이번 주 ${_formatWon(_weeklyDefendedAmount)} · 이번 달 ${_formatWon(_monthlyDefendedAmount)} 방어',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: hasCooldown
                      ? Colors.deepOrange.shade800
                      : Colors.teal.shade900,
                ),
              ),
            ),
            if (hasCooldown && _nearestUnlockAt != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.deepOrange,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  _formatRemaining(_nearestUnlockAt!),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              )
            else
              Icon(Icons.chevron_right, size: 18, color: Colors.teal.shade700),
          ],
        ),
      ),
    );
  }

  Widget _buildDashboardCard({
    required IconData icon,
    required String title,
    required String subtitle,
    String? badgeText,
    Color? badgeBgColor,
    Color? badgeBorderColor,
    Color? badgeTextColor,
    double? progressValue,
    String? progressLabel,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.grey[100],
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade300),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 36, color: Colors.black87),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, color: Colors.black54),
            ),
            if (badgeText != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBgColor ?? Colors.orange.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: badgeBorderColor ?? Colors.deepOrange.shade200,
                  ),
                ),
                child: Text(
                  badgeText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: badgeTextColor ?? Colors.deepOrange,
                  ),
                ),
              ),
            ],
            if (progressValue != null) ...[
              const SizedBox(height: 10),
              if (progressLabel != null) ...[
                Text(
                  progressLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: progressValue >= 1.0
                        ? Colors.teal.shade700
                        : Colors.teal.shade600,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progressValue,
                  minHeight: 5,
                  backgroundColor: Colors.grey.shade300,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    progressValue >= 1.0 ? Colors.teal : Colors.teal.shade400,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
