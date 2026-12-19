import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/api/work_list.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/ui/widgets/empty_scene.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';
import 'work_card.dart';
import 'work_filter_sheet.dart';

class WorkListPage extends ConsumerStatefulWidget {
  const WorkListPage({
    super.key,
    required String owner,
    required String repo,
    required this.isPullRequest,
  }) : repository = '$owner/$repo';
  const WorkListPage.personal({super.key, required this.isPullRequest})
    : repository = null;
  final String? repository;
  final bool isPullRequest;
  @override
  ConsumerState<WorkListPage> createState() => _WorkListPageState();
}

class _WorkListPageState extends ConsumerState<WorkListPage> {
  final scroll = ScrollController(), search = TextEditingController();
  final rows = <WorkItem>[];
  final seen = <(String, int)>{};
  WorkFilter filter = WorkFilter();
  WorkOptions? options;
  Timer? debounce;
  int generation = 0, source = 0;
  bool refreshing = false;
  bool searching = false, loading = false;
  String query = '';
  String? next;
  Object? failure;
  @override
  void initState() {
    super.initState();
    scroll.addListener(_scroll);
    _load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    scroll.dispose();
    search.dispose();
    super.dispose();
  }

  void _scroll() {
    if (scroll.position.extentAfter < 360 &&
        next != null &&
        failure == null &&
        !loading) {
      _load();
    }
  }

  Future<void> _restart({bool delayed = false}) async {
    debounce?.cancel();
    generation++;
    source++;
    next = null;
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      query = search.text.trim();
      rows.clear();
      seen.clear();
      next = null;
      failure = null;
      loading = delayed;
    });
    if (delayed) {
      debounce = Timer(const Duration(milliseconds: 200), () {
        loading = false;
        _load();
      });
    } else {
      await _load();
    }
  }

  Future<void> _load({bool refresh = false}) async {
    if (loading && !refresh) return;
    debounce?.cancel();
    refreshing = refresh;
    final id = ++generation;
    setState(() {
      loading = true;
      failure = null;
    });
    try {
      final page = await ref
          .read(githubClientProvider)
          .workPage(
            repository: widget.repository,
            login: ref.read(authProvider).activeLogin,
            pull: widget.isPullRequest,
            filter: filter,
            search: query,
            cursor: refresh ? null : next,
          );
      if (!mounted || id != generation) return;
      if (refresh) {
        rows.clear();
        seen.clear();
      }
      for (final item in page.items) {
        final repo = item.repoFullName.toLowerCase();
        if (repo.split('/').length != 2 ||
            item.isPullRequest != widget.isPullRequest ||
            item.number <= 0) {
          continue;
        }
        if (widget.repository != null &&
            repo != widget.repository!.toLowerCase()) {
          continue;
        }
        if (seen.add((repo, item.number))) rows.add(item);
      }
      next = page.next;
    } catch (error) {
      if (mounted && id == generation) {
        if (accessLost(error)) {
          rows.clear();
          seen.clear();
          next = null;
          options = null;
        }
        failure = error;
      }
    } finally {
      if (mounted && id == generation) setState(() => loading = false);
    }
  }

  Future<WorkOptions> _options() async {
    if (options != null) return options!;
    final session = ref.read(authProvider).session;
    final parts = widget.repository!.split('/');
    final result = await ref
        .read(githubClientProvider)
        .filterOptions(parts.first, parts.last);
    if (mounted && session == ref.read(authProvider).session) options = result;
    return result;
  }

  Future<void> _filter() async {
    FocusScope.of(context).unfocus();
    final result = await showMoePanel<WorkFilter>(
      context: context,
      builder: (_) => WorkFilterSheet(
        initial: filter,
        pull: widget.isPullRequest,
        options: widget.repository == null ? null : _options,
      ),
    );
    if (!mounted || result == null) return;
    filter = result;
    _restart();
  }

  void _closeSearch() {
    FocusScope.of(context).unfocus();
    setState(() => searching = false);
  }

  void _back() {
    if (searching) {
      _closeSearch();
    } else {
      Navigator.maybePop(context);
    }
  }

  Future<void> _open(WorkItem item) async {
    final parts = item.repoFullName.split('/');
    final session = ref.read(authProvider).session;
    await Navigator.push<void>(
      context,
      MoePageRoute(
        builder: (_) => WorkDetailPage(
          owner: parts.first,
          repo: parts.last,
          number: item.number,
          title: item.title,
          isPullRequest: item.isPullRequest,
          onChanged: () {
            if (mounted && ref.read(authProvider).session == session) {
              _load(refresh: true);
            }
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    ref.listen(authProvider.select((a) => a.session), (_, _) {
      filter = WorkFilter();
      options = null;
      search.clear();
      _restart();
    });
    final filtered =
        query.isNotEmpty || filter.constrained || filter.state != WorkState.all;
    final title = widget.isPullRequest ? s.pullRequests : s.issues;
    final message = switch (failure) {
      DioException(response: Response(statusCode: 403 || 429)) =>
        zh
            ? 'GitHub 暂时限制访问，请稍后重试'
            : 'GitHub restricted access. Try again later.',
      DioException(response: Response(statusCode: 422)) =>
        zh ? '请检查搜索内容和筛选条件' : 'Check your query and filters.',
      FormatException(message: 'Sign in required') =>
        zh ? '请先登录 GitHub' : 'Sign in to GitHub first',
      _ =>
        zh
            ? '无法加载$title，请检查网络后重试'
            : 'Unable to load $title. Check your connection.',
    };
    final retry = ErrorRetryView(
      message: message,
      retryLabel: s.retry,
      onRetry: () => _load(refresh: refreshing),
    );
    return PopScope(
      canPop: !searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && searching) _closeSearch();
      },
      child: Stack(
        children: [
          MoeRootPage(
            title: title,
            subpage: true,
            controller: scroll,
            onBack: _back,
            gap: 5,
            onSearch: () => setState(() => searching = true),
            onRefresh: () => _load(refresh: true),
            action: MoeAction(
              LucideIcons.listFilter,
              zh ? '排序与筛选' : 'Sort and filter',
              _filter,
            ),
            slivers: [
              if (!loading && rows.isEmpty && next == null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: failure != null
                      ? retry
                      : SceneMessage(
                          filtered ? EmptyScene.search : EmptyScene.inbox,
                          filtered
                              ? (zh ? '无匹配' : 'No matches')
                              : (zh ? '暂无$title' : 'No ${title.toLowerCase()}'),
                        ),
                )
              else ...[
                SkeletonSliver.cards(
                  key: ValueKey(source),
                  ids: [
                    for (final item in rows)
                      (item.repoFullName.toLowerCase(), item.number),
                  ],
                  loading: loading,
                  appending: !refreshing && next != null,
                  shape: CardShape.work,
                  itemBuilder: (context, i) {
                    final item = rows[i];
                    return WorkCard(
                      item,
                      zh: zh,
                      embedded: true,
                      onTap: () => _open(item),
                    );
                  },
                ),
                if (!loading && (failure != null || next != null))
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: failure != null
                          ? retry
                          : TextButton(
                              onPressed: _load,
                              child: Text(zh ? '加载更多' : 'Load more'),
                            ),
                    ),
                  ),
              ],
            ],
          ),
          if (searching)
            Positioned(
              left: 8,
              right: 8,
              bottom:
                  MediaQuery.viewInsetsOf(context).bottom +
                  MediaQuery.paddingOf(context).bottom +
                  10,
              child: Row(
                children: [
                  Expanded(
                    child: MoeGlass(
                      child: SizedBox(
                        height: 44,
                        child: CupertinoSearchTextField(
                          controller: search,
                          placeholder: s.search,
                          autofocus: true,
                          backgroundColor: Colors.transparent,
                          style: TextStyle(
                            fontSize: 15,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                          onChanged: (_) => _restart(delayed: true),
                          onSubmitted: (_) {
                            FocusScope.of(context).unfocus();
                            _restart();
                          },
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  MoeGlass(
                    child: MoeAction(LucideIcons.x, s.cancel, _closeSearch),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
