import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'file_viewer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/data/api/workspace.dart';
import 'package:yumehub/features/commitdetail/commits_page.dart';
import 'branch_picker.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

export 'file_viewer.dart';

class WorkspacesPage extends ConsumerStatefulWidget {
  const WorkspacesPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.defaultBranch,
    this.path = '',
  });

  final String owner;
  final String repo;
  final String defaultBranch;
  final String path;

  @override
  ConsumerState<WorkspacesPage> createState() => _WorkspacesPageState();
}

class _TreeSnapshot {
  List<RepoContentItem>? items;
  CommitItem? commit;
  bool loadingCommit = true;
  bool failed = false;
}

class _WorkspacesPageState extends ConsumerState<WorkspacesPage> {
  late String branch = widget.defaultBranch, path = widget.path;
  final trees = <(String, String), _TreeSnapshot>{};
  final branches = <String, BranchResults>{};
  late _TreeSnapshot current;
  @override
  void initState() {
    super.initState();
    _open(path);
  }

  Future<void> _open(String next, {bool refresh = false}) async {
    final key = (branch, next);
    final cached = trees.remove(key);
    final tree = refresh || cached == null ? _TreeSnapshot() : cached;
    if (refresh && cached != null) {
      tree.items = cached.items;
      tree.commit = cached.commit;
    }
    trees[key] = tree;
    if (trees.length > 24) trees.remove(trees.keys.first);
    setState(() {
      path = next;
      current = tree;
    });
    if (identical(cached, tree)) return;
    final client = ref.read(githubClientProvider);
    Future<void> latest() async {
      try {
        final commits = await client.getCommits(
          widget.owner,
          widget.repo,
          sha: key.$1,
          path: next,
          perPage: 1,
        );
        if (!tree.failed || tree.items != null) {
          tree.commit = commits.firstOrNull;
        }
      } catch (_) {
        /* A failed history request must not hide a readable directory. */
      } finally {
        tree.loadingCommit = false;
        if (mounted && current == tree) setState(() {});
      }
    }

    Future<void> contents() async {
      try {
        tree.items = await client.getContents(
          widget.owner,
          widget.repo,
          path: next,
          ref: key.$1,
        );
      } catch (error) {
        if (accessLost(error)) {
          tree.items = null;
          tree.commit = null;
          if (trees[key] == tree) {
            trees.clear();
            branches.clear();
          }
        }
        tree.failed = true;
      } finally {
        if (mounted && current == tree) setState(() {});
      }
    }

    await Future.wait([latest(), contents()]);
  }

  void _back() {
    if (path.isEmpty) {
      Navigator.maybePop(context);
      return;
    }
    final index = path.lastIndexOf('/');
    _open(index < 0 ? '' : path.substring(0, index));
  }

  Future<void> _choose() async {
    final result = await showMoeSheet<String>(
      context,
      BranchPicker(
        owner: widget.owner,
        repo: widget.repo,
        selected: branch,
        cache: branches,
      ),
    );
    if (result != null && mounted && branch != result) {
      branch = result;
      _open(path);
    }
  }

  Future<void> _enter(RepoContentItem item) async {
    if (item.isDir) {
      _open(item.path);
      return;
    }
    await Navigator.push<void>(
      context,
      MoePageRoute(
        builder: (_) => FileViewerPage(
          owner: widget.owner,
          repo: widget.repo,
          path: item.path,
          branch: branch,
          onCommitted: (changed) {
            if (!mounted) return;
            trees.removeWhere((k, _) => k.$1 == changed);
            if (changed == branch) _open(path);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final session = ref.watch(authProvider.select((a) => a.session));
    ref.listen(authProvider.select((a) => a.session), (_, _) {
      trees.clear();
      branches.clear();
      _open(path);
    });
    final dark = Theme.of(context).brightness == Brightness.dark;
    final items = current.items;
    return PopScope(
      canPop: path.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && path.isNotEmpty) _back();
      },
      child: Scaffold(
        appBar: MoeBar(
          title: 'Workspaces',
          onBack: _back,
          actions: [
            MoeAction(
              LucideIcons.folderGit,
              zh ? '提交历史' : 'Commit history',
              () => Navigator.push(
                context,
                MoePageRoute(
                  builder: (_) => CommitsPage(
                    owner: widget.owner,
                    repo: widget.repo,
                    branch: branch,
                  ),
                ),
              ),
            ),
            MoeAction(
              LucideIcons.folderGit2,
              zh ? '切换分支' : 'Switch branch',
              _choose,
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
            child: Column(
              children: [
                if (current.loadingCommit || current.commit != null) ...[
                  SkeletonSwap(
                    key: ValueKey((branch, path)),
                    placeholder: const CommitSkeleton(),
                    child: current.commit == null
                        ? null
                        : CommitCard(
                            owner: widget.owner,
                            repo: widget.repo,
                            commit: current.commit!,
                          ),
                  ),
                  const SizedBox(height: 12),
                ],
                if (current.failed && items != null)
                  TextButton(
                    onPressed: () => _open(path, refresh: true),
                    child: Text(s.retry),
                  ),
                Flexible(
                  child: current.failed && items == null
                      ? ErrorRetryView(
                          message: zh
                              ? '当前分支无法读取此目录'
                              : 'Directory unavailable on this branch',
                          retryLabel: s.retry,
                          onRetry: () => _open(path, refresh: true),
                        )
                      : SkeletonSwap(
                          key: ValueKey((branch, path)),
                          placeholder: const SkeletonPage(
                            child: DirectorySkeleton(),
                          ),
                          child: items == null
                              ? null
                              : items.isEmpty
                              ? Center(child: Text(s.noData))
                              : Material(
                                  color: YumehubColors.elevatedBackground(dark),
                                  clipBehavior: Clip.antiAlias,
                                  borderRadius: BorderRadius.circular(27),
                                  child: MoeRefresh(
                                    onRefresh: () => _open(path, refresh: true),
                                    child: ListView.builder(
                                      key: PageStorageKey((
                                        session,
                                        branch,
                                        path,
                                      )),
                                      primary: false,
                                      shrinkWrap: true,
                                      itemExtent: 52,
                                      physics: const MoeRefreshPhysics(),
                                      padding: EdgeInsets.zero,
                                      itemCount: items.length,
                                      itemBuilder: (context, i) {
                                        final entry = items[i];
                                        return InkWell(
                                          onTap: () => _enter(entry),
                                          child: Row(
                                            children: [
                                              SizedBox(
                                                width: 44,
                                                child: Icon(
                                                  entry.isDir
                                                      ? LucideIcons.folder
                                                      : LucideIcons.file,
                                                  size: 20,
                                                ),
                                              ),
                                              Expanded(
                                                child: Container(
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  padding:
                                                      const EdgeInsets.only(
                                                        right: 14,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    border: i == 0
                                                        ? null
                                                        : Border(
                                                            top: BorderSide(
                                                              width: .4,
                                                              color: Theme.of(
                                                                context,
                                                              ).dividerColor,
                                                            ),
                                                          ),
                                                  ),
                                                  child: Text(
                                                    entry.name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 16,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ),
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
