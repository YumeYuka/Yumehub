import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/data/api/work_activity.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/worklist/work_card.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';
import 'pull_changes.dart';
import 'work_activity_view.dart';
import 'work_reply.dart';

class WorkDetailPage extends ConsumerStatefulWidget {
  const WorkDetailPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.number,
    required this.isPullRequest,
    this.title,
    this.onChanged,
  });
  final String owner, repo;
  final String? title;
  final int number;
  final bool isPullRequest;
  final VoidCallback? onChanged;
  @override
  ConsumerState<WorkDetailPage> createState() => _WorkDetailPageState();
}

class _WorkDetailPageState extends ConsumerState<WorkDetailPage> {
  WorkItem? item;
  WorkAccess? access;
  final events = <String, WorkEvent>{};
  final sent = <String, WorkEvent>{};
  final scroll = ScrollController();
  int generation = 0, page = 1;
  bool loading = false,
      failed = false,
      more = true,
      commentsOnly = false,
      loadingEvents = false,
      eventError = false,
      busy = false,
      collapsed = false;
  late final session = ref.read(authProvider).session;
  bool get active => mounted && ref.read(authProvider).session == session;
  GitHubClient get api => ref.read(githubClientProvider);
  Uri get url => Uri.https(
    'github.com',
    '/${widget.owner}/${widget.repo}/${widget.isPullRequest ? 'pull' : 'issues'}/${widget.number}',
  );
  @override
  void initState() {
    super.initState();
    scroll.addListener(_scroll);
    _load();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void _scroll() {
    final hide = scroll.offset > 78;
    if (collapsed != hide) setState(() => collapsed = hide);
    if (scroll.position.extentAfter < 360 &&
        more &&
        !eventError &&
        !loadingEvents) {
      _activity(generation);
    }
  }

  Future<WorkItem> _fetch() => api.getWorkDetail(
    widget.owner,
    widget.repo,
    widget.number,
    isPullRequest: widget.isPullRequest,
  );
  Future<void> _load() async {
    if (!active || busy) return;
    final id = ++generation;
    setState(() {
      loading = true;
      failed = false;
      access = null;
      page = 1;
      more = true;
      commentsOnly = false;
      loadingEvents = false;
    });
    await Future.wait([_details(id), _activity(id)]);
  }

  Future<void> _details(int id) async {
    try {
      final data = await _fetch();
      if (!active || id != generation) return;
      setState(() {
        item = data;
        loading = false;
      });
      if (api.authenticated && data.nodeId != null) {
        try {
          final rights = await api.workAccess(data.nodeId!);
          if (active && id == generation) setState(() => access = rights);
        } catch (_) {
          /* Read-only REST content stays available. */
        }
      }
    } catch (error) {
      if (active && id == generation) {
        setState(() {
          if (accessLost(error)) {
            item = null;
            events.clear();
            sent.clear();
          }
          loading = false;
          failed = true;
        });
      }
    }
  }

  Future<void> _activity(int id) async {
    if (!active || loadingEvents || !more) return;
    setState(() {
      loadingEvents = true;
      eventError = false;
    });
    final current = page;
    Future<List<Map<String, dynamic>>> read(bool fallback) => api.workActivity(
      widget.owner,
      widget.repo,
      widget.number,
      page: current,
      commentsOnly: fallback,
    );
    try {
      var fallback = commentsOnly;
      List<Map<String, dynamic>> rows;
      try {
        rows = await read(fallback);
      } catch (_) {
        if (current != 1 || !active || id != generation) rethrow;
        fallback = true;
        rows = await read(true);
      }
      if (!active || id != generation) return;
      final decoded = rows
          .map((r) => WorkEvent.decode(r, commentsOnly: fallback))
          .whereType<WorkEvent>()
          .toList();
      setState(() {
        if (current == 1) events.clear();
        commentsOnly = fallback;
        for (final e in decoded) {
          events[e.key] = e;
          sent.remove(e.key);
        }
        more = rows.length == 50;
        page++;
        loadingEvents = false;
      });
    } catch (error) {
      if (active && id == generation) {
        setState(() {
          if (accessLost(error)) {
            events.clear();
            sent.clear();
            page = 1;
          }
          loadingEvents = false;
          eventError = true;
        });
      }
    }
  }

  Future<void> reply([String? quote]) async {
    if (!active || busy || item == null) return;
    final result = await showMoeSheet<WorkComment>(
      context,
      WorkReply(item!, quote: quote),
      height: .72,
      enableDrag: false,
    );
    if (!active || result == null) return;
    final e = WorkEvent.reply(result);
    setState(() {
      if (!events.containsKey(e.key)) sent[e.key] = e;
    });
    widget.onChanged?.call();
  }

  Future<bool> confirm(String message, AppStrings s) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(message),
          content: Text(
            '${widget.owner}/${widget.repo} #${widget.number}\n${item!.title}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(s.confirm),
            ),
          ],
        ),
      ) ==
      true;
  Future<void> mutate(
    WorkItem snapshot,
    AppStrings s,
    Future<void> Function(WorkAccess) action, {
    bool notify = true,
  }) async {
    if (!active ||
        busy ||
        loading ||
        item != snapshot ||
        snapshot.nodeId == null) {
      return;
    }
    setState(() => busy = true);
    try {
      final fresh = await _fetch();
      if (!active) return;
      if (fresh.nodeId != snapshot.nodeId ||
          fresh.headSha != snapshot.headSha ||
          fresh.updatedAt != snapshot.updatedAt ||
          fresh.state != snapshot.state ||
          fresh.isMerged != snapshot.isMerged ||
          fresh.isDraft != snapshot.isDraft) {
        throw StateError('Changed');
      }
      final rights = await api.workAccess(snapshot.nodeId!);
      if (!active) return;
      await action(rights);
      if (active && notify) widget.onChanged?.call();
    } catch (_) {
      if (mounted && active) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              s.isZh
                  ? '未能确认更改，请刷新核对后再操作'
                  : 'Change not confirmed. Refresh and check before retrying.',
            ),
          ),
        );
      }
    } finally {
      if (mounted && active) {
        setState(() => busy = false);
        await _load();
      }
    }
  }

  Future<String?> choose(
    String title,
    Map<String, String> options, {
    String? selected,
  }) => showMoeSheet<String>(
    context,
    Column(
      children: [
        MoeSheetHeader(title, onSave: null, showSave: false),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            children: [
              YumehubGroupedSection(
                children: [
                  for (final e in options.entries)
                    YumehubListRow(
                      title: e.value,
                      showChevron: false,
                      trailing: selected == e.key
                          ? const Icon(LucideIcons.check)
                          : null,
                      onTap: () => Navigator.pop(context, e.key),
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
    height: .43,
  );
  Future<void> stateChange(WorkItem w, AppStrings s) async {
    final action = w.state == 'open' ? s.closeIssue : s.reopenIssue;
    if (await choose(s.edit, {'change': action}) == null ||
        !active ||
        !await confirm('$action?', s)) {
      return;
    }
    await mutate(w, s, (rights) {
      if (!rights.canClose || w.isMerged) {
        throw StateError('Permission changed');
      }
      return api.updateIssueState(
        widget.owner,
        widget.repo,
        widget.number,
        w.state == 'open' ? 'closed' : 'open',
      );
    });
  }

  Future<void> subscription(WorkItem w, AppStrings s) async {
    final zh = s.isZh;
    final current = access?.subscription;
    final choice = await choose(zh ? '通知设置' : 'Notifications', {
      'SUBSCRIBED': zh ? '所有动态' : 'All activity',
      'UNSUBSCRIBED': zh ? '参与或被提及时' : 'Participating and mentions',
      'IGNORED': zh ? '忽略' : 'Ignore',
    }, selected: current);
    if (choice == null || choice == current) return;
    await mutate(w, s, (rights) {
      if (!rights.canSubscribe || rights.subscription != current) {
        throw StateError('Changed');
      }
      return api.subscribeWork(w.nodeId!, choice);
    }, notify: false);
  }

  Future<void> merge(WorkItem w, AppStrings s) async {
    final labels = {
      'MERGE': s.isZh ? '创建合并提交' : 'Create a merge commit',
      'SQUASH': s.isZh ? '压缩并合并' : 'Squash and merge',
      'REBASE': s.isZh ? '变基并合并' : 'Rebase and merge',
    };
    final choice = await choose(s.mergePr, {
      for (final method in access!.mergeMethods(w)) method: labels[method]!,
    });
    if (!active ||
        choice == null ||
        !await confirm(
          '${labels[choice]}?\n${w.headRef} → ${w.baseRef}\n${w.headSha}',
          s,
        )) {
      return;
    }
    await mutate(w, s, (rights) {
      if (!rights.mergeMethods(w).contains(choice)) throw StateError('Changed');
      return api.mergeWork(w, choice);
    });
  }

  void info(WorkItem w, AppStrings s) {
    final zh = s.isZh;
    final props = {
      zh ? '仓库' : 'Repository': w.repoFullName,
      zh ? '作者' : 'Author': w.authorLogin,
      zh ? '创建时间' : 'Created': w.createdAt
          ?.toLocal()
          .toString()
          .split('.')
          .first,
      zh ? '标签' : 'Labels': w.labels.map((l) => l.name).join(', '),
      zh ? '项目' : 'Projects': access?.projects.join(', '),
      zh ? '负责人' : 'Assignees': w.assignees.join(', '),
      zh ? '里程碑' : 'Milestone': w.milestone,
      zh ? '类型' : 'Type': w.issueType,
      if (w.isPullRequest) ...{
        s.branch: '${w.headRef} → ${w.baseRef}',
        zh ? '评审人' : 'Reviewers': w.reviewers.join(', '),
        zh ? '评审' : 'Review': access?.review,
        zh ? '检查' : 'Checks': access?.checks,
      },
      if (w.subIssuesTotal > 0)
        zh ? '子议题' : 'Sub-issues': '${w.subIssuesDone}/${w.subIssuesTotal}',
    };
    showMoeSheet<void>(
      context,
      Column(
        children: [
          MoeSheetHeader('#${w.number}', onSave: null, showSave: false),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 16),
              children: [
                YumehubGroupedSection(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(w.title),
                    ),
                    for (final e in props.entries)
                      if (e.value?.isNotEmpty == true)
                        ListTile(
                          title: Text(e.key),
                          subtitle: SelectableText(e.value!),
                        ),
                    ListTile(
                      leading: const Icon(LucideIcons.link),
                      title: Text(zh ? '复制链接' : 'Copy link'),
                      onTap: () => Clipboard.setData(
                        ClipboardData(text: url.toString()),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget header(WorkItem w, AppStrings s) {
    final zh = s.isZh;
    final tasks = RegExp(
      r'^\s*(?:[-*+]|\d+\.)\s+\[([ xX])\]',
      multiLine: true,
    ).allMatches(w.body ?? '').toList();
    final projects = access?.projects;
    Widget chip(Widget icon, String label) => Material(
      color: Theme.of(context).scaffoldBackgroundColor,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => info(w, s),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              icon,
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return YumehubGroupedSection(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              chip(
                WorkStatusIcon(w, zh: zh),
                w.isMerged
                    ? s.merged
                    : w.state == 'closed'
                    ? s.closed
                    : w.isDraft
                    ? s.draft
                    : s.open,
              ),
              chip(
                const Icon(LucideIcons.tag, size: 16),
                w.labels.isEmpty
                    ? (zh ? '无标签' : 'No labels')
                    : zh
                    ? '${w.labels.length} 个标签'
                    : '${w.labels.length} labels',
              ),
              chip(
                const Icon(LucideIcons.panelsTopLeft, size: 16),
                projects?.firstOrNull ??
                    (projects == null
                        ? (zh ? '项目' : 'Projects')
                        : (zh ? '无关联项目' : 'No projects')),
              ),
              if (w.issueType != null)
                chip(const Icon(LucideIcons.circleDot, size: 16), w.issueType!),
              if (w.isPullRequest)
                chip(
                  const Icon(LucideIcons.users, size: 16),
                  w.reviewers.isEmpty
                      ? (zh ? '无评审请求' : 'No review requests')
                      : w.reviewers.join(', '),
                )
              else
                chip(
                  const Icon(LucideIcons.userRound, size: 16),
                  w.assignees.isEmpty
                      ? (zh ? '未分配' : 'Unassigned')
                      : w.assignees.join(', '),
                ),
              chip(
                const Icon(LucideIcons.listChecks, size: 16),
                '${tasks.where((m) => m[1] != ' ').length}/${tasks.length}',
              ),
              if (access?.checks != null)
                chip(
                  const Icon(LucideIcons.circleCheck, size: 16),
                  access!.checks!,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget toolbar(WorkItem w, AppStrings s, bool canComment) {
    final merging = w.isPullRequest && w.state == 'open' && !w.isMerged;
    final canMerge = !busy && access?.mergeMethods(w).isNotEmpty == true;
    final comment = s.isZh ? '评论' : 'Comment';
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
        child: Row(
          children: [
            MoeGlass(
              child: MoeAction(
                access?.subscription == 'IGNORED'
                    ? LucideIcons.bellOff
                    : LucideIcons.bell,
                s.isZh ? '通知设置' : 'Notifications',
                !busy && access?.canSubscribe == true
                    ? () => subscription(w, s)
                    : null,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: MoeGlass(
                child: SizedBox(
                  height: 44,
                  child: merging
                      ? FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: YumehubColors.openGreen(
                              Theme.of(context).brightness == Brightness.dark,
                            ),
                          ),
                          onPressed: canMerge ? () => merge(w, s) : null,
                          child: Text(s.isZh ? '合并' : 'Merge'),
                        )
                      : TextButton(
                          onPressed: canComment ? reply : null,
                          child: Text(comment),
                        ),
                ),
              ),
            ),
            if (merging) ...[
              const SizedBox(width: 10),
              MoeGlass(
                child: MoeAction(
                  LucideIcons.messageSquare,
                  comment,
                  canComment ? reply : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final auth = ref.watch(authProvider);
    if (auth.session != session) return const Scaffold(appBar: MoeBar());
    final zh = s.isZh, w = item;
    final title = w?.title ?? widget.title ?? '';
    final canComment =
        w != null &&
        !w.locked &&
        !busy &&
        !loading &&
        !failed &&
        auth.activeLogin != null;
    final rows = [...events.values, ...sent.values];
    return Scaffold(
      appBar: MoeBar(
        title: collapsed ? '${widget.repo} #${widget.number}' : '',
        actions: [
          MoeAction(
            LucideIcons.info,
            zh ? '信息' : 'Information',
            w == null ? null : () => info(w, s),
          ),
          const SizedBox(width: 8),
          MoeAction(
            LucideIcons.pencil,
            s.edit,
            w != null && !busy && !w.isMerged && access?.canClose == true
                ? () => stateChange(w, s)
                : null,
          ),
        ],
      ),
      bottomNavigationBar: w == null ? null : toolbar(w, s, canComment),
      body: MoeRefresh(
        onRefresh: _load,
        child: ListView(
          controller: scroll,
          physics: const MoeRefreshPhysics(),
          padding: const EdgeInsets.only(bottom: 40),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(26, 20, 26, 20),
              child: Text.rich(
                TextSpan(
                  text: title,
                  style: const TextStyle(
                    fontSize: 26,
                    height: 1.2,
                    fontWeight: FontWeight.w700,
                  ),
                  children: [
                    TextSpan(
                      text: ' #${widget.number}',
                      style: TextStyle(
                        fontWeight: FontWeight.w500,
                        color: YumehubColors.secondaryText(
                          Theme.of(context).brightness == Brightness.dark,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (busy) const LinearProgressIndicator(),
            if (failed)
              ErrorRetryView(
                message: s.loadFailed,
                retryLabel: s.retry,
                onRetry: _load,
              ),
            if (w != null || !failed)
              SkeletonSwap(
                placeholder: const WorkHeaderSkeleton(),
                child: w == null ? null : header(w, s),
              ),
            if (w == null && !failed) const CardSkeleton(CardShape.comment),
            if (w != null) ...[
              const SizedBox(height: 12),
              DiscussionCard(
                author: w.authorLogin,
                avatar: w.authorAvatar,
                date: w.createdAt,
                body: w.body ?? '',
                url: url,
                zh: zh,
                quote: canComment ? reply : null,
              ),
              if (w.isPullRequest) ...[
                const SizedBox(height: 16),
                YumehubGroupedSection(
                  header: '${w.headRef} → ${w.baseRef}',
                  children: [
                    for (final files in [true, false])
                      YumehubListRow(
                        leading: Icon(
                          files
                              ? LucideIcons.files
                              : LucideIcons.gitCommitHorizontal,
                        ),
                        title: files ? s.changedFiles : s.commits,
                        trailingText: files
                            ? '${w.changedFiles ?? ''}   +${w.additions ?? 0}  −${w.deletions ?? 0}'
                            : w.commitCount?.toString(),
                        onTap: () => Navigator.push(
                          context,
                          MoePageRoute(
                            builder: (_) => PullChanges(w, files: files),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 20, 28, 8),
                child: Text(s.activity),
              ),
              if (commentsOnly)
                TextButton(
                  onPressed: _load,
                  child: Text(
                    zh ? '仅显示评论，重试完整动态' : 'Comments only. Retry full activity',
                  ),
                ),
              ...rows.map(
                (e) => ActivityView(
                  e,
                  key: ValueKey(e.key),
                  url: url,
                  zh: zh,
                  quote: canComment ? reply : null,
                ),
              ),
              if (loadingEvents && (rows.isEmpty || page > 1))
                const CardSkeleton(CardShape.comment)
              else if (!loadingEvents && more)
                TextButton(
                  onPressed: () => _activity(generation),
                  child: Text(
                    eventError
                        ? s.retry
                        : zh
                        ? '加载更多'
                        : 'Load more',
                  ),
                )
              else if (rows.isEmpty)
                Center(child: Text(s.noData)),
            ],
          ],
        ),
      ),
    );
  }
}
