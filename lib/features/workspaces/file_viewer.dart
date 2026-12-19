import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/workspace.dart';
import 'package:yumehub/data/api/github_client.dart';
import 'package:yumehub/features/commitdetail/commits_page.dart';
import 'package:yumehub/features/markdown/documents.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';
import 'file_links.dart';
import 'edit_file.dart';
import 'package:yumehub/data/api/workspace_edit.dart';
import 'source_view.dart';

class FileViewerPage extends ConsumerStatefulWidget {
  const FileViewerPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.path,
    required this.branch,
    this.initialMatch,
    this.anchor,
    this.initialLine,
    this.onCommitted,
  });
  final String owner, repo, path, branch;
  final String? initialMatch, anchor;
  final int? initialLine;
  final ValueChanged<String>? onCommitted;
  @override
  ConsumerState<FileViewerPage> createState() => _FileViewerPageState();
}

class _FileViewerPageState extends ConsumerState<FileViewerPage> {
  String? text, revision;
  bool failed = false;
  UnsupportedSource? unsupported;
  int generation = 0;
  final anchors = MarkdownAnchors();
  Future<FileBlame>? blame;
  late final markdown = isMarkdownPath(widget.path);
  late bool preview =
      markdown && widget.initialMatch == null && widget.initialLine == null;
  Uri url(String ref) => blobUri(widget.owner, widget.repo, ref, widget.path);
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = ++generation;
    setState(() {
      failed = false;
      unsupported = null;
      text = null;
      revision = null;
      blame = null;
    });
    final api = ref.read(githubClientProvider);
    String? sha;
    try {
      if (isCommitId(widget.branch)) {
        sha = widget.branch;
      } else {
        try {
          final head = await api.getCommits(
            widget.owner,
            widget.repo,
            sha: widget.branch,
            perPage: 1,
          );
          if (head.isNotEmpty && isCommitId(head.first.sha)) {
            sha = head.first.sha;
          }
        } catch (_) {
          /* Branch-only reads remain available without permalink or blame. */
        }
      }
      if (!mounted || id != generation) return;
      final content = await api.getFileContent(
        widget.owner,
        widget.repo,
        widget.path,
        ref: sha ?? widget.branch,
      );
      if (!mounted || id != generation) return;
      setState(() {
        revision = sha;
        text = content;
      });
      if (widget.anchor != null && preview) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) anchors.reveal(widget.anchor!);
        });
      }
    } on UnsupportedSource catch (e) {
      if (mounted && id == generation) setState(() => unsupported = e);
    } catch (_) {
      if (mounted && id == generation) setState(() => failed = true);
    }
  }

  void _link(String link) {
    final uri = Uri.parse(link);
    final target = markdownTarget(
      uri,
      widget.owner,
      widget.repo,
      widget.branch,
    );
    if (target == null) {
      launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
    if (target == widget.path &&
        uri.fragment.isNotEmpty &&
        anchors.reveal(uri.fragment)) {
      return;
    }
    Navigator.push(
      context,
      MoePageRoute(
        builder: (_) => FileViewerPage(
          owner: widget.owner,
          repo: widget.repo,
          path: target,
          branch: widget.branch,
          anchor: uri.fragment,
          onCommitted: widget.onCommitted,
        ),
      ),
    );
  }

  Future<void> _blame(int line) async {
    final s = ref.read(appPreferencesProvider).strings, zh = s.isZh;
    final api = ref.read(githubClientProvider);
    final version = revision!;
    final session = ref.read(authProvider).session;
    await showMoeSheet<void>(
      context,
      StatefulBuilder(
        builder: (c, update) {
          blame ??= api.fileBlame(
            widget.owner,
            widget.repo,
            version,
            widget.path,
          );
          return FutureBuilder<FileBlame>(
            future: blame,
            builder: (context, state) {
              if (state.hasError) {
                return ErrorRetryView(
                  message: zh
                      ? '无法获取追溯信息，请检查登录和仓库权限'
                      : 'Blame unavailable. Check your account and repository access.',
                  retryLabel: s.retry,
                  onRetry: () {
                    if (mounted && ref.read(authProvider).session == session) {
                      update(() => blame = null);
                    }
                  },
                );
              }
              if (!state.hasData) {
                return const SkeletonPage(
                  child: CardSkeleton(CardShape.comment),
                );
              }
              final origin = state.data!.at(line);
              if (origin == null) return Center(child: Text(s.noData));
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  ListTile(
                    title: Text(
                      'L${origin.start}–L${origin.end} · ${origin.commit.shortSha}',
                    ),
                    trailing: MoeAction(
                      LucideIcons.x,
                      s.cancel,
                      () => Navigator.pop(context),
                    ),
                  ),
                  CommitCard(
                    owner: widget.owner,
                    repo: widget.repo,
                    commit: origin.commit,
                  ),
                  if (origin.parent != null)
                    ListTile(
                      leading: const Icon(LucideIcons.history),
                      title: Text(zh ? '查看上一个版本' : 'View parent revision'),
                      onTap: () => Navigator.push(
                        context,
                        MoePageRoute(
                          builder: (_) => FileViewerPage(
                            owner: widget.owner,
                            repo: widget.repo,
                            path: widget.path,
                            branch: origin.parent!,
                            initialLine: line,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
      height: .43,
    );
  }

  Future<void> _edit(String content) async {
    final account = ref.read(authProvider);
    if (account.activeLogin == null) return;
    final branch = await Navigator.push<String>(
      context,
      MoePageRoute(
        builder: (_) => EditFilePage(
          login: account.activeLogin!,
          session: account.session,
          source: content,
          target: EditTarget(
            owner: widget.owner,
            repo: widget.repo,
            branch: widget.branch,
            path: widget.path,
            originalBlob: blobId(content),
          ),
        ),
      ),
    );
    if (!mounted ||
        branch == null ||
        ref.read(authProvider).session != account.session) {
      return;
    }
    widget.onCommitted?.call(branch);
    if (branch == widget.branch) _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    ref.listen(authProvider.select((a) => a.session), (_, _) => _load());
    final base = url(widget.branch);
    final content = text;
    return Scaffold(
      appBar: MoeBar(
        title: widget.path.split('/').last,
        actions: [
          if (content != null) ...[
            if (markdown)
              MoeAction(
                preview ? LucideIcons.code : LucideIcons.eye,
                preview ? (zh ? '源码' : 'Source') : (zh ? '预览' : 'Preview'),
                () => setState(() => preview = !preview),
              ),
            MoeMenuButton<String>(
              tooltip: zh ? '更多' : 'More',
              icon: LucideIcons.ellipsis,
              belowAnchor: true,
              onSelected: (action) async {
                switch (action) {
                  case 'edit':
                    await _edit(content);
                  case 'history':
                    Navigator.push(
                      context,
                      MoePageRoute(
                        builder: (_) => CommitsPage(
                          owner: widget.owner,
                          repo: widget.repo,
                          branch: widget.branch,
                          path: widget.path,
                        ),
                      ),
                    );
                  case 'reader':
                    Navigator.push(
                      context,
                      MoePageRoute(
                        builder: (_) => DocumentReader(
                          title:
                              '${widget.owner}/${widget.repo}/${widget.branch}/${widget.path}',
                          text: content,
                          baseUri: base,
                        ),
                      ),
                    );
                  case 'copy':
                  case 'permalink':
                    await Clipboard.setData(
                      ClipboardData(
                        text: action == 'copy'
                            ? content
                            : url(revision!).toString(),
                      ),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(s.copied)));
                    }
                }
              },
              entries: [
                if (revision != null &&
                    !isCommitId(widget.branch) &&
                    ref.read(authProvider).isLoggedIn)
                  MoeMenuEntry(value: 'edit', title: s.edit),
                if (markdown)
                  MoeMenuEntry(
                    value: 'reader',
                    title: zh ? '打开阅读器' : 'Open reader',
                  ),
                MoeMenuEntry(
                  value: 'history',
                  title: zh ? '文件历史' : 'File history',
                ),
                MoeMenuEntry(
                  value: 'copy',
                  title: zh ? '复制内容' : 'Copy contents',
                ),
                if (revision != null)
                  MoeMenuEntry(
                    value: 'permalink',
                    title: zh ? '复制永久链接' : 'Copy permalink',
                  ),
              ],
            ),
          ],
        ],
      ),
      body: SafeArea(
        top: false,
        child: unsupported != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        unsupported!.oversized
                            ? (zh
                                  ? '文件超过 4 MiB，无法预览'
                                  : 'Files over 4 MiB cannot be previewed')
                            : (zh
                                  ? '二进制或非 UTF-8 文件'
                                  : 'Binary or non-UTF-8 file'),
                      ),
                      TextButton(
                        onPressed: () => launchUrl(
                          base,
                          mode: LaunchMode.externalApplication,
                        ),
                        child: Text(zh ? '在浏览器中打开' : 'Open in browser'),
                      ),
                    ],
                  ),
                ),
              )
            : failed
            ? ErrorRetryView(
                message: zh ? '无法读取文件' : 'Unable to read file',
                retryLabel: s.retry,
                onRetry: _load,
              )
            : SkeletonSwap(
                placeholder: SkeletonPage(
                  child: preview
                      ? const MarkdownSkeleton()
                      : const SourceSkeleton(),
                ),
                child: content == null
                    ? null
                    : preview
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: YumehubMarkdownView(
                          data: content,
                          baseUri: base,
                          onLinkTap: _link,
                          anchors: anchors,
                        ),
                      )
                    : SourceView(
                        content: content,
                        zh: zh,
                        initialMatch: widget.initialMatch,
                        initialLine: widget.initialLine,
                        lineUrl: base,
                        permalink: revision == null ? null : url(revision!),
                        blame: revision == null ? null : _blame,
                      ),
              ),
      ),
    );
  }
}
