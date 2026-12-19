import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/commitdetail/commits_page.dart';
import 'package:yumehub/features/workspaces/file_viewer.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class PullChanges extends ConsumerStatefulWidget {
  const PullChanges(this.item, {super.key, required this.files});
  final WorkItem item;
  final bool files;
  @override
  ConsumerState<PullChanges> createState() => _PullChangesState();
}

class _PullChangesState extends ConsumerState<PullChanges> {
  final files = <String, DiffFileItem>{}, commits = <String, CommitItem>{};
  late final parts = widget.item.repoFullName.split('/');
  late final session = ref.read(authProvider).session;
  int page = 1;
  bool loading = false, failed = false, more = true, stale = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (loading ||
        !more ||
        stale ||
        session != ref.read(authProvider).session) {
      return;
    }
    setState(() {
      loading = true;
      failed = false;
    });
    final api = ref.read(githubClientProvider);
    final number = widget.item.number;
    try {
      final values = widget.files
          ? await api.getPullRequestFiles(
              parts.first,
              parts.last,
              number,
              page: page,
            )
          : await api.getPullRequestCommits(
              parts.first,
              parts.last,
              number,
              page: page,
            );
      if (!mounted || session != ref.read(authProvider).session) return;
      // The paginated endpoints are not pinned. Do not combine different revisions.
      if (widget.item.headSha != null) {
        final current = await api.getWorkDetail(
          parts.first,
          parts.last,
          number,
          isPullRequest: true,
        );
        if (current.headSha != widget.item.headSha) {
          stale = true;
          return;
        }
      }
      if (!mounted || session != ref.read(authProvider).session) return;
      for (final v in values) {
        if (v is DiffFileItem) {
          files[v.filename] = v;
        } else if (v is CommitItem) {
          commits[v.sha] = v;
        }
      }
      final count = widget.files
          ? widget.item.changedFiles
          : widget.item.commitCount;
      more = values.length == 50 && (count == null || page * 50 < count);
      page++;
    } catch (_) {
      failed = true;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final rows = widget.files ? files.values.toList() : commits.values.toList();
    final count = widget.files
        ? widget.item.changedFiles
        : widget.item.commitCount;
    return Scaffold(
      appBar: MoeBar(title: widget.files ? s.changedFiles : s.commits),
      body: SafeArea(
        child: ref.watch(authProvider).session != session || stale
            ? EmptyStateView(
                message: s.isZh
                    ? '数据已变化，请返回刷新'
                    : 'Revision changed. Go back and refresh.',
              )
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: rows.length + 1,
                itemBuilder: (context, i) {
                  if (i == rows.length) {
                    if (loading) {
                      return widget.files
                          ? const CardSkeleton(CardShape.code)
                          : const SkeletonRow(size: 24);
                    }
                    if (more) {
                      return TextButton(
                        onPressed: load,
                        child: Text(
                          failed
                              ? s.retry
                              : s.isZh
                              ? '加载更多'
                              : 'Load more',
                        ),
                      );
                    }
                    if (count != null && count > i) {
                      return Text(
                        s.isZh
                            ? 'GitHub 仅返回 $i / $count 项'
                            : 'GitHub returned $i of $count items',
                      );
                    }
                    return i == 0
                        ? EmptyStateView(message: s.noData)
                        : const SizedBox.shrink();
                  }
                  final row = rows[i];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: row is CommitItem
                        ? CommitCard(
                            owner: parts.first,
                            repo: parts.last,
                            commit: row,
                          )
                        : _FileTile(row as DiffFileItem, widget.item),
                  );
                },
              ),
      ),
    );
  }
}

class _FileTile extends StatelessWidget {
  const _FileTile(this.file, this.item);
  final DiffFileItem file;
  final WorkItem item;
  @override
  Widget build(BuildContext context) => MoeGlass(
    radius: 22,
    child: ListTile(
      leading: const Icon(LucideIcons.fileDiff),
      title: Text(file.filename, maxLines: 3, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${file.status}   +${file.additions}   −${file.deletions}',
      ),
      trailing: const Icon(LucideIcons.chevronRight),
      onTap: () => Navigator.push(
        context,
        MoePageRoute(builder: (_) => PatchPage(file, item)),
      ),
    ),
  );
}

typedef PatchLine = ({int? old, int? current, String text});
List<PatchLine> parsePatch(String patch) {
  final header = RegExp(r'^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@');
  int? old, next;
  final result = <PatchLine>[];
  for (final text in patch.split('\n')) {
    final match = header.firstMatch(text);
    if (match != null) {
      old = int.tryParse(match[1]!);
      next = int.tryParse(match[2]!);
    }
    final context = text.startsWith(' ');
    final left = old != null && (context || text.startsWith('-'))
        ? old++
        : null;
    final right = next != null && (context || text.startsWith('+'))
        ? next++
        : null;
    result.add((old: left, current: right, text: text));
  }
  return result;
}

class PatchPage extends ConsumerStatefulWidget {
  const PatchPage(this.file, this.item, {super.key});
  final DiffFileItem file;
  final WorkItem item;
  @override
  ConsumerState<PatchPage> createState() => _PatchPageState();
}

class _PatchPageState extends ConsumerState<PatchPage> {
  late final lines = parsePatch(widget.file.patch ?? '');
  void open([int? line]) {
    final parts = widget.item.repoFullName.split('/');
    Navigator.push(
      context,
      MoePageRoute(
        builder: (_) => FileViewerPage(
          owner: parts.first,
          repo: parts.last,
          path: widget.file.filename,
          branch: widget.item.headSha!,
          initialLine: line,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final zh = ref.watch(appPreferencesProvider).strings.isZh;
    final file = widget.file;
    final canOpen = widget.item.headSha != null && file.status != 'removed';
    return Scaffold(
      appBar: MoeBar(
        title: file.filename.split('/').last,
        actions: [
          if (canOpen)
            MoeAction(LucideIcons.fileCode, zh ? '查看文件' : 'View file', open),
        ],
      ),
      body: SafeArea(
        child: file.patch == null || file.patch!.isEmpty
            ? EmptyStateView(
                message: zh
                    ? '二进制文件、重命名或未提供差异'
                    : 'No patch for this binary, rename or large file',
              )
            : ListView.builder(
                itemCount: lines.length,
                itemBuilder: (c, i) {
                  final l = lines[i];
                  final dark = Theme.of(c).brightness == Brightness.dark;
                  final bg = l.text.startsWith('+')
                      ? YumehubColors.openGreen(dark)
                      : l.text.startsWith('-')
                      ? YumehubColors.closedRed(dark)
                      : l.text.startsWith('@@')
                      ? YumehubColors.link(dark)
                      : Colors.transparent;
                  return InkWell(
                    onLongPress: () =>
                        Clipboard.setData(ClipboardData(text: l.text)),
                    onTap: canOpen && l.current != null
                        ? () => open(l.current)
                        : null,
                    child: ColoredBox(
                      color: bg == Colors.transparent
                          ? bg
                          : bg.withValues(alpha: .14),
                      child: DefaultTextStyle.merge(
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          height: 1.6,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final number in [l.old, l.current])
                              SizedBox(
                                width: 46,
                                child: Text(
                                  '${number ?? ''} ',
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    color: YumehubColors.secondaryText(dark),
                                  ),
                                ),
                              ),
                            Expanded(child: Text(l.text)),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
