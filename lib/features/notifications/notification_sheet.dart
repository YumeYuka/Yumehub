import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/api/inbox.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

class NotificationSheet extends ConsumerWidget {
  const NotificationSheet(
    this.item, {
    super.key,
    required this.done,
    required this.pending,
  });
  final NotificationItem item;
  final bool done, pending;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final login = item.authorLogin?.trim() ?? '';
    final hasId = item.id.trim().isNotEmpty;
    final canRead = hasId && !pending && (item.graph || item.unread);
    final canFinish = hasId && !pending && item.graph;
    final doneLabel = done
        ? (zh ? '移入收件箱' : 'Move to inbox')
        : (zh ? '标为完成' : 'Mark as done');
    final readLabel = item.unread
        ? (zh ? '标为已读' : 'Mark as read')
        : (zh ? '标为未读' : 'Mark as unread');
    final repo = zh ? '仓库' : 'Repository';
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    void finish(ThreadAction action) {
      if (ModalRoute.isCurrentOf(context) == true) {
        Navigator.pop(context, action);
      }
    }

    void toggleDone() => finish(done ? ThreadAction.undone : ThreadAction.done);
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MoeSheetHeader(
            zh ? '通知详情' : 'Notification details',
            closeLabel: s.close,
            showSave: hasId,
            saveLabel: doneLabel,
            onSave: canFinish ? toggleDone : null,
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                spacing: 12,
                children: [
                  YumehubGroupedSection(
                    dividerIndent: 48,
                    children: [
                      if (login.isNotEmpty)
                        YumehubListRow(
                          title: zh ? '作者' : 'Author',
                          showChevron: false,
                          leading: Icon(
                            LucideIcons.atSign,
                            size: 20,
                            color: muted,
                          ),
                          trailing: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.sizeOf(context).width * .48,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 6,
                              children: [
                                UserAvatar(
                                  url: item.avatar,
                                  name: login,
                                  size: 20,
                                ),
                                Flexible(
                                  child: Text(
                                    login,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 17,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      YumehubListRow(
                        title: zh ? '更新时间' : 'Updated',
                        showChevron: false,
                        leading: Icon(
                          LucideIcons.clock,
                          size: 20,
                          color: muted,
                        ),
                        trailingText: formatRelativeTime(
                          item.updatedAt,
                          isZh: zh,
                        ),
                      ),
                    ],
                  ),
                  YumehubGroupedSection(
                    header: zh ? '主题' : 'Subject',
                    children: [
                      YumehubListRow(
                        title: item.title.trim().isEmpty
                            ? (zh ? '无标题通知' : 'Untitled notification')
                            : item.title,
                        showChevron: false,
                      ),
                    ],
                  ),
                  YumehubGroupedSection(
                    header: repo,
                    children: [
                      YumehubListRow(
                        title: item.repoFullName.isEmpty
                            ? repo
                            : item.repoFullName,
                        showChevron: false,
                      ),
                    ],
                  ),
                  if (hasId)
                    YumehubGroupedSection(
                      header: zh ? '更多通知操作' : 'More notification actions',
                      dividerIndent: 20,
                      children: [
                        YumehubListRow(
                          title: readLabel,
                          titleColor: canRead ? null : muted,
                          onTap: canRead
                              ? () => finish(
                                  item.unread
                                      ? ThreadAction.read
                                      : ThreadAction.unread,
                                )
                              : null,
                        ),
                        YumehubListRow(
                          title: doneLabel,
                          titleColor: canFinish ? null : muted,
                          onTap: canFinish ? toggleDone : null,
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
