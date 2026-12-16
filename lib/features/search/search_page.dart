import 'package:yumehub/ui/widgets/moe_menu.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:dio/dio.dart';
import 'package:yumehub/ui/widgets/moe_search_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/locale/app_strings.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/features/workspaces/workspaces_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/empty_scene.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

enum SearchKind {
  repositories,
  issues,
  pulls,
  people,
  organizations,
  code;

  String label(AppStrings s) => switch (this) {
    repositories => s.isZh ? '存储库' : s.repositories,
    issues => s.issues,
    pulls => s.pullRequests,
    people => s.isZh ? '用户' : 'People',
    organizations => s.isZh ? '组织' : 'Organizations',
    code => s.code,
  };
  String qualify(String input) {
    final type = switch (this) {
      issues => 'is:issue',
      pulls => 'is:pr',
      people => 'type:user',
      organizations => 'type:org',
      _ => '',
    };
    if (type.isEmpty) return input;
    final qualifier = this == issues || this == pulls
        ? RegExp(
            r'(^|\s)(?:type|is):(?:pr|issue)(?=\s|$)',
            caseSensitive: false,
          )
        : RegExp(r'(^|\s)type:(?:user|org)(?=\s|$)', caseSensitive: false);
    return '${input.replaceAll(qualifier, '').trim()} $type'.trim();
  }
}

class SearchPage extends ConsumerStatefulWidget {
  const SearchPage({super.key, this.initialQuery});
  final String? initialQuery;
  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final input = TextEditingController(text: widget.initialQuery);
  final scroll = ScrollController();
  final results = <String, Object>{};
  SearchKind kind = SearchKind.repositories;
  Timer? debounce;
  int revision = 0, page = 0;
  bool loading = false, failed = false, more = false;
  int? status;
  @override
  void initState() {
    super.initState();
    scroll.addListener(_onScroll);
    if (input.text.trim().isNotEmpty) _restart();
  }

  @override
  void dispose() {
    debounce?.cancel();
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (scroll.hasClients &&
        scroll.position.extentAfter < 380 &&
        more &&
        !failed &&
        !loading) {
      _fetch();
    }
  }

  Future<void> _restart({bool delayed = false}) async {
    debounce?.cancel();
    revision++;
    more = false;
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() {
      page = 0;
      results.clear();
      failed = loading = more = false;
      status = null;
    });
    if (input.text.trim().isEmpty) return;
    if (delayed) {
      debounce = Timer(const Duration(milliseconds: 350), _fetch);
    } else {
      await _fetch();
    }
  }

  Future<void> _fetch() async {
    if (loading || !mounted) return;
    final id = revision,
        requested = page + 1,
        query = kind.qualify(input.text.trim());
    final api = ref.read(githubClientProvider);
    setState(() {
      loading = true;
      failed = false;
    });
    try {
      final List<Object> items = await switch (kind) {
        SearchKind.repositories => api.searchRepositories(
          query,
          page: requested,
        ),
        SearchKind.issues ||
        SearchKind.pulls => api.searchIssues(query, page: requested),
        SearchKind.people ||
        SearchKind.organizations => api.searchUsers(query, page: requested),
        SearchKind.code => api.searchCode(query, page: requested),
      };
      if (!mounted || revision != id) return;
      setState(() {
        for (final item in items) {
          final key = switch (item) {
            RepoItem r => r.fullName,
            UserProfile u => u.login,
            WorkItem w => '${w.repoFullName}#${w.number}',
            CodeHit c => '${c.repo.fullName}:${c.revision}:${c.path}',
            _ => throw StateError('Unknown search result'),
          };
          results[key] = item;
        }
        page = requested;
        more = items.length == 25 && page < 40;
        loading = false;
      });
    } catch (error) {
      if (mounted && revision == id) {
        setState(() {
          loading = false;
          failed = true;
          status = error is DioException ? error.response?.statusCode : null;
        });
      }
    }
  }

  void close() {
    FocusScope.of(context).unfocus();
    Navigator.maybePop(context);
  }

  Future<void> filter(AppStrings s, BuildContext anchor) async {
    FocusScope.of(context).unfocus();
    final choice = await showMoeMenu<SearchKind>(
      context: anchor,
      belowAnchor: true,
      entries: [
        for (final value in SearchKind.values)
          MoeMenuEntry(
            value: value,
            title: value.label(s),
            checked: value == kind,
          ),
      ],
    );
    if (mounted && choice != null && choice != kind) {
      kind = choice;
      _restart();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings, zh = s.isZh;
    final hint = '${s.search}${zh ? "" : " "}${kind.label(s)}';
    final empty = input.text.trim().isEmpty;
    final rows = results.values.toList(growable: false);
    final error = switch (status) {
      401 => zh ? '请登录后再搜索' : 'Sign in to search',
      403 || 429 =>
        zh
            ? '请求受限，请稍后重试或检查权限'
            : 'Rate limited or access denied. Try again later.',
      422 => zh ? '请检查搜索条件' : 'Check your query',
      _ => s.loadFailed,
    };
    final retry = ErrorRetryView(
      message: error,
      retryLabel: s.retry,
      onRetry: _fetch,
    );
    return Stack(
      children: [
        MoeRootPage(
          title: s.search,
          subpage: true,
          onBack: close,
          controller: scroll,
          gap: 4,
          onRefresh: empty ? null : () => _restart(),
          action: Builder(
            builder: (anchor) => MoeAction(
              LucideIcons.listFilter,
              zh ? '筛选' : 'Filter',
              () => filter(s, anchor),
            ),
          ),
          slivers: [
            if (rows.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: loading
                    ? const LoadingView()
                    : failed
                    ? retry
                    : SceneMessage(
                        EmptyScene.search,
                        empty
                            ? hint
                            : zh
                            ? '无匹配'
                            : 'No matches',
                      ),
              )
            else ...[
              SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: YumehubGroupedSection(children: [_result(rows[i])]),
                ),
              ),
              if (loading || failed || more)
                SliverToBoxAdapter(
                  child: failed
                      ? retry
                      : loading
                      ? const LoadingView()
                      : TextButton(
                          onPressed: _fetch,
                          child: Text(zh ? '加载更多' : 'Load more'),
                        ),
                ),
            ],
          ],
        ),
        Positioned(
          left: 8,
          right: 8,
          bottom:
              MediaQuery.viewInsetsOf(context).bottom +
              MediaQuery.paddingOf(context).bottom +
              12,
          child: MoeSearchToolbar(
            input: input,
            placeholder: hint,
            autofocus: widget.initialQuery == null,
            closeLabel: s.close,
            onClose: close,
            onChanged: (_) => _restart(delayed: true),
            onSubmit: _restart,
          ),
        ),
      ],
    );
  }

  void push(Widget page) =>
      Navigator.push(context, MoePageRoute(builder: (_) => page));
  Widget _result(Object item) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    switch (item) {
      case RepoItem r:
        return RepositoryResultCard(r);
      case UserProfile u:
        return YumehubListRow(
          leading: UserAvatar(
            url: u.avatarUrl,
            name: u.login,
            radius: u.isOrganization ? 9 : null,
          ),
          title: u.login,
          subtitle: u.name == u.login ? null : u.name,
          onTap: () => push(ProfilePage(login: u.login)),
        );
      case WorkItem w:
        final parts = w.repoFullName.split('/');
        return YumehubListRow(
          leading: Icon(
            w.isPullRequest
                ? LucideIcons.gitPullRequest
                : LucideIcons.circleDot,
            color: w.state == 'open'
                ? YumehubColors.openGreen(dark)
                : YumehubColors.mergedPurple(dark),
          ),
          title: w.title,
          subtitle: '${w.repoFullName} #${w.number}',
          onTap: parts.length == 2
              ? () => push(
                  WorkDetailPage(
                    owner: parts[0],
                    repo: parts[1],
                    number: w.number,
                    title: w.title,
                    isPullRequest: w.isPullRequest,
                  ),
                )
              : null,
        );
      case CodeHit c:
        return _CodeCard(c);
      default:
        return const SizedBox.shrink();
    }
  }
}

class RepositoryResultCard extends StatelessWidget {
  const RepositoryResultCard(this.repo, {super.key});
  final RepoItem repo;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final secondary = YumehubColors.secondaryText(dark);
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MoePageRoute(
          builder: (_) => RepositoryPage(owner: repo.owner, repo: repo.name),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                UserAvatar(
                  url: repo.ownerAvatar,
                  name: repo.owner,
                  size: 18,
                  radius: 5,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${repo.owner} / ${repo.name}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (repo.description?.isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  repo.description!,
                  style: TextStyle(fontSize: 14, height: 1.5, color: secondary),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const SizedBox(height: 14),
            DefaultTextStyle(
              style: TextStyle(fontSize: 13, color: secondary),
              child: Row(
                children: [
                  Icon(LucideIcons.star, size: 17, color: secondary),
                  Text(' ${repo.stars}'),
                  const SizedBox(width: 12),
                  Icon(LucideIcons.copy, size: 16, color: secondary),
                  Text(' ${repo.forks}'),
                  const Spacer(),
                  if (repo.language != null) ...[
                    CircleAvatar(
                      radius: 4.5,
                      backgroundColor: languageColorFor(repo.language),
                    ),
                    const SizedBox(width: 6),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width * .27,
                      ),
                      child: Text(
                        repo.language!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CodeCard extends StatelessWidget {
  const _CodeCard(this.hit);
  final CodeHit hit;
  @override
  Widget build(BuildContext context) {
    final fragment = hit.fragment;
    final needle = hit.matches.firstOrNull ?? '';
    final match = fragment.indexOf(needle);
    final start = math.max(0, match - 110),
        end = math.min(
          fragment.length,
          math.max(match, 0) + needle.length + 210,
        );
    return InkWell(
      onTap: () => Navigator.push(
        context,
        MoePageRoute(
          builder: (_) => FileViewerPage(
            owner: hit.repo.owner,
            repo: hit.repo.name,
            path: hit.path,
            branch: hit.revision,
            initialMatch: needle,
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(hit.repo.fullName, style: const TextStyle(fontSize: 13)),
            Text(hit.path, style: const TextStyle(fontWeight: FontWeight.w600)),
            if (fragment.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text.rich(
                  TextSpan(
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                    children: [
                      if (match < 0)
                        TextSpan(text: fragment.substring(start, end))
                      else ...[
                        TextSpan(text: fragment.substring(start, match)),
                        TextSpan(
                          text: needle,
                          style: TextStyle(
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.primary.withValues(alpha: .25),
                          ),
                        ),
                        TextSpan(
                          text: fragment.substring(match + needle.length, end),
                        ),
                      ],
                    ],
                  ),
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
