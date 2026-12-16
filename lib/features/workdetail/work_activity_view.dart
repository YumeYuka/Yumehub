import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'work_detail_page.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/api/work_activity.dart';
import 'package:yumehub/features/commitdetail/commits_page.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';

class DiscussionCard extends StatelessWidget {
  const DiscussionCard({
    super.key,
    required this.author,
    required this.avatar,
    required this.date,
    required this.body,
    required this.url,
    required this.zh,
    this.quote,
  });
  final String author, body;
  final Uri url;
  final String? avatar;
  final DateTime? date;
  final bool zh;
  final ValueChanged<String>? quote;
  @override
  Widget build(BuildContext context) {
    final muted = YumehubColors.secondaryText(
      Theme.of(context).brightness == Brightness.dark,
    );
    return YumehubGroupedSection(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 9, 16, 15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: author == 'ghost'
                          ? null
                          : () => Navigator.push(
                              context,
                              MoePageRoute(
                                builder: (_) => ProfilePage(login: author),
                              ),
                            ),
                      child: Row(
                        children: [
                          UserAvatar(url: avatar, name: author, size: 36),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  author,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  formatRelativeTime(date, isZh: zh),
                                  style: TextStyle(fontSize: 12, color: muted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  MoeMenuButton<String>(
                    icon: LucideIcons.ellipsisVertical,
                    tooltip: zh ? '更多' : 'More',
                    onSelected: (value) {
                      if (value == 'quote') {
                        quote?.call(body);
                      } else {
                        Clipboard.setData(
                          ClipboardData(
                            text: value == 'link' ? url.toString() : body,
                          ),
                        );
                      }
                    },
                    entries: [
                      if (quote != null && body.isNotEmpty)
                        MoeMenuEntry(
                          value: 'quote',
                          title: zh ? '引用回复' : 'Quote reply',
                        ),
                      if (body.isNotEmpty)
                        MoeMenuEntry(
                          value: 'copy',
                          title: zh ? '复制内容' : 'Copy text',
                        ),
                      MoeMenuEntry(
                        value: 'link',
                        title: zh ? '复制链接' : 'Copy link',
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (body.trim().isEmpty)
                Text(
                  zh ? '未提供描述' : 'No description provided',
                  style: TextStyle(color: muted),
                )
              else
                YumehubMarkdownView(
                  data: body,
                  baseUri: url,
                  onLinkTap: (value) {
                    final uri = Uri.parse(value);
                    final path = uri.pathSegments;
                    if (uri.scheme == 'https' &&
                        uri.host == 'github.com' &&
                        !uri.hasPort &&
                        !uri.hasFragment &&
                        !uri.hasQuery &&
                        path.length == 4 &&
                        ['issues', 'pull'].contains(path[2]) &&
                        RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(path.first) &&
                        RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(path[1]) &&
                        int.tryParse(path.last) != null) {
                      Navigator.push(
                        context,
                        MoePageRoute(
                          builder: (_) => WorkDetailPage(
                            owner: path.first,
                            repo: path[1],
                            number: int.parse(path.last),
                            isPullRequest: path[2] == 'pull',
                          ),
                        ),
                      );
                    } else {
                      launchUrl(uri, mode: LaunchMode.externalApplication);
                    }
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class ActivityView extends StatelessWidget {
  const ActivityView(
    this.event, {
    super.key,
    required this.url,
    required this.zh,
    this.quote,
  });
  final WorkEvent event;
  final Uri url;
  final bool zh;
  final ValueChanged<String>? quote;
  @override
  Widget build(BuildContext context) {
    final c = event.comment;
    final review = event.kind == 'reviewed';
    final (icon, label) = switch (event.kind) {
      'committed' => (
        LucideIcons.gitCommitHorizontal,
        zh ? '提交了' : 'committed',
      ),
      'labeled' => (LucideIcons.tag, zh ? '添加了标签' : 'added label'),
      'unlabeled' => (LucideIcons.tag, zh ? '移除了标签' : 'removed label'),
      'closed' => (LucideIcons.circleCheck, zh ? '已关闭' : 'closed'),
      'reopened' => (LucideIcons.circleDot, zh ? '重新开启' : 'reopened'),
      'merged' => (LucideIcons.gitMerge, zh ? '已合并' : 'merged'),
      'assigned' => (LucideIcons.userRound, zh ? '指派给' : 'assigned'),
      'unassigned' => (LucideIcons.userRound, zh ? '取消指派' : 'unassigned'),
      'renamed' => (LucideIcons.pencil, zh ? '修改标题为' : 'renamed to'),
      'cross-referenced' => (LucideIcons.link, zh ? '引用于' : 'referenced from'),
      'review_requested' => (
        LucideIcons.userRound,
        zh ? '请求评审' : 'requested review from',
      ),
      'review_request_removed' => (
        LucideIcons.userRound,
        zh ? '移除评审请求' : 'removed review request',
      ),
      'reviewed' => (
        LucideIcons.messageSquare,
        switch (event.detail.toLowerCase()) {
          'approved' => zh ? '已批准' : 'approved',
          'changes_requested' => zh ? '请求修改' : 'requested changes',
          _ => zh ? '已评审' : 'reviewed',
        },
      ),
      'milestoned' => (LucideIcons.flag, zh ? '设置里程碑' : 'set milestone'),
      'demilestoned' => (LucideIcons.flag, zh ? '移除里程碑' : 'removed milestone'),
      'locked' => (LucideIcons.lock, zh ? '锁定对话' : 'locked'),
      'unlocked' => (LucideIcons.lockOpen, zh ? '解锁对话' : 'unlocked'),
      'head_ref_deleted' => (
        LucideIcons.gitBranch,
        zh ? '删除了分支' : 'deleted the branch',
      ),
      'head_ref_force_pushed' => (
        LucideIcons.gitBranch,
        zh ? '强制推送' : 'force pushed',
      ),
      'ready_for_review' => (
        LucideIcons.gitPullRequest,
        zh ? '准备评审' : 'ready for review',
      ),
      'convert_to_draft' => (
        LucideIcons.gitPullRequestDraft,
        zh ? '转为草稿' : 'converted to draft',
      ),
      _ => (LucideIcons.messageSquare, ''),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        children: [
          if (event.kind != 'commented')
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 28),
              dense: true,
              leading: Icon(icon, size: 18),
              title: Text(
                '${event.author} $label${review ? '' : ' ${event.detail}'}',
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(formatRelativeTime(event.time, isZh: zh)),
              onTap: event.sha == null
                  ? null
                  : () => Navigator.push(
                      context,
                      MoePageRoute(
                        builder: (_) => CommitDetailPage(
                          owner: url.pathSegments.first,
                          repo: url.pathSegments[1],
                          sha: event.sha!,
                        ),
                      ),
                    ),
            ),
          if (c != null)
            DiscussionCard(
              author: c.authorLogin,
              avatar: c.authorAvatar,
              date: c.createdAt,
              body: c.body,
              url: url.replace(
                fragment: review
                    ? 'pullrequestreview-${c.id}'
                    : 'issuecomment-${c.id}',
              ),
              zh: zh,
              quote: quote,
            ),
        ],
      ),
    );
  }
}
