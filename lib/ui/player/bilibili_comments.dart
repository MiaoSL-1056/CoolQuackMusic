import 'package:flutter/material.dart';
import 'package:shiyin_music/ui/theme/squircle.dart';

/// B站播放页评论区：标题 + 总数 + 刷新、首屏错误/重试、空态、加载更多。
///
/// 评论数据仍来自 B站 `x/v2/reply`（经 [BilibiliSource.commentsPage] 归一化），
/// 这里只做展示，不再把「加载失败」伪装成「暂无评论」。
class BilibiliCommentsView extends StatelessWidget {
  const BilibiliCommentsView({
    super.key,
    required this.items,
    required this.isLoading,
    required this.isLoadingMore,
    required this.hasMore,
    this.limited = false,
    required this.error,
    required this.loadMoreError,
    required this.total,
    required this.onRefresh,
    required this.onRetry,
    required this.onLoadMore,
  });

  final List<Map<String, dynamic>> items;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;

  /// 接口限制（未登录 B站只返回少量热评）：展示说明而非“加载更多”。
  final bool limited;

  /// 首屏（或重试）加载失败信息；非空且无评论时展示整块错误态。
  final String? error;

  /// 「加载更多」失败信息；显示在列表尾部，可重试。
  final String? loadMoreError;

  final int total;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildHeader(),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildHeader() {
    final count = total > 0 ? ' $total' : '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 6, 8, 2),
      child: Row(
        children: [
          const Icon(Icons.forum_outlined, size: 17, color: Color(0xB3FFFFFF)),
          const SizedBox(width: 6),
          Text(
            '评论$count',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const Spacer(),
          IconButton(
            tooltip: '刷新评论',
            visualDensity: VisualDensity.compact,
            onPressed: isLoading ? null : onRefresh,
            icon: const Icon(
              Icons.refresh_rounded,
              size: 20,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (items.isEmpty) {
      if (isLoading) {
        return const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              ),
              SizedBox(height: 12),
              Text(
                '正在加载评论…',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        );
      }
      if (error != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  size: 40,
                  color: Color(0x99FFFFFF),
                ),
                const SizedBox(height: 10),
                const Text(
                  '评论加载失败',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xB3FFFFFF),
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 14),
                FilledButton.tonalIcon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('重试'),
                ),
              ],
            ),
          ),
        );
      }
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.chat_bubble_outline_rounded,
              size: 38,
              color: Color(0x66FFFFFF),
            ),
            const SizedBox(height: 8),
            const Text(
              '还没有评论',
              style: TextStyle(color: Colors.white70, fontSize: 14),
            ),
            const SizedBox(height: 2),
            TextButton(onPressed: onRefresh, child: const Text('刷新试试')),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.builder(
        key: const PageStorageKey('bili-comments-list'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
        itemCount: items.length + 1,
        itemBuilder: (context, index) {
          if (index == items.length) return _buildFooter();
          return _CommentTile(reply: items[index]);
        },
      ),
    );
  }

  Widget _buildFooter() {
    if (isLoadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
        ),
      );
    }
    if (loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            Text(
              '加载更多失败：$loadMoreError',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 12),
            ),
            TextButton(onPressed: onLoadMore, child: const Text('重试')),
          ],
        ),
      );
    }
    if (hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: TextButton.icon(
            onPressed: onLoadMore,
            icon: const Icon(Icons.expand_more_rounded, size: 18),
            label: const Text('加载更多评论'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Center(
        child: Text(
          limited
              ? (total > 0 ? '仅显示部分热门评论（共 $total 条）' : '仅显示部分热门评论')
              : '没有更多评论了',
          style: const TextStyle(color: Color(0x99FFFFFF), fontSize: 12),
        ),
      ),
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.reply});

  final Map<String, dynamic> reply;

  @override
  Widget build(BuildContext context) {
    final member = reply['member'];
    final content = reply['content'];
    final uname = member is Map ? (member['uname'] ?? '').toString() : '匿名用户';
    final face = member is Map ? (member['face'] ?? '').toString() : '';
    final message = content is Map ? (content['message'] ?? '').toString() : '';
    final like = _asInt(reply['like']) ?? 0;
    final rcount = _asInt(reply['rcount']) ?? 0;
    final ctime = _asInt(reply['ctime']);
    final timeText = _relativeTime(ctime);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Avatar(url: face, name: uname),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        uname.isEmpty ? '匿名用户' : uname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xB3FFFFFF),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (timeText.isNotEmpty)
                      Text(
                        timeText,
                        style: const TextStyle(
                          color: Color(0x80FFFFFF),
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    height: 1.42,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.favorite_border_rounded,
                      size: 13,
                      color: Color(0x99FFFFFF),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      '$like',
                      style: const TextStyle(
                        color: Color(0x99FFFFFF),
                        fontSize: 11,
                      ),
                    ),
                    if (rcount > 0) ...[
                      const SizedBox(width: 14),
                      const Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 13,
                        color: Color(0x99FFFFFF),
                      ),
                      const SizedBox(width: 3),
                      Text(
                        '$rcount',
                        style: const TextStyle(
                          color: Color(0x99FFFFFF),
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static int? _asInt(Object? raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse('${raw ?? ''}');
  }

  static String _relativeTime(int? seconds) {
    if (seconds == null || seconds <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
    final diff = DateTime.now().difference(dt);
    if (diff.isNegative) return '刚刚';
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inHours < 1) return '${diff.inMinutes}分钟前';
    if (diff.inDays < 1) return '${diff.inHours}小时前';
    if (diff.inDays < 30) return '${diff.inDays}天前';
    final m = dt.month.toString().padLeft(2, '0');
    final d = dt.day.toString().padLeft(2, '0');
    return '${dt.year}-$m-$d';
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.url, required this.name});

  final String url;
  final String name;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return _fallback();
    return ClipOval(
      child: Image.network(
        url,
        width: 34,
        height: 34,
        fit: BoxFit.cover,
        cacheWidth: 96,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => _fallback(),
      ),
    );
  }

  Widget _fallback() {
    final initial = name.isEmpty ? '?' : String.fromCharCode(name.runes.first);
    return Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: CqSquircleDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
