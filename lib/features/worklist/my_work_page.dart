import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/workdetail/work_detail_page.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class MyWorkPage extends ConsumerStatefulWidget {
  const MyWorkPage({super.key, required this.isPullRequest});

  final bool isPullRequest;

  @override
  ConsumerState<MyWorkPage> createState() => _MyWorkPageState();
}

class _MyWorkPageState extends ConsumerState<MyWorkPage> {
  String _stateFilter = 'open';
  List<WorkItem> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final login = ref.read(authProvider).activeLogin;
    if (login == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final kind = widget.isPullRequest ? 'is:pr' : 'is:issue';
      final stateQ = _stateFilter == 'all' ? '' : ' is:$_stateFilter';
      final list = await ref
          .read(githubClientProvider)
          .searchIssues('$kind involves:$login$stateQ');
      if (mounted) {
        setState(() {
          _items = list;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(title: Text(widget.isPullRequest ? s.pullRequests : s.issues)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                ChoiceChip(
                  label: Text(s.open),
                  selected: _stateFilter == 'open',
                  onSelected: (_) {
                    setState(() => _stateFilter = 'open');
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(s.closed),
                  selected: _stateFilter == 'closed',
                  onSelected: (_) {
                    setState(() => _stateFilter = 'closed');
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(s.all),
                  selected: _stateFilter == 'all',
                  onSelected: (_) {
                    setState(() => _stateFilter = 'all');
                    _load();
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const LoadingView()
                : _error != null
                    ? ErrorRetryView(
                        message: _error!,
                        retryLabel: s.retry,
                        onRetry: _load,
                      )
                    : _items.isEmpty
                        ? EmptyStateView(message: s.noData)
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView(
                              padding: const EdgeInsets.only(bottom: 24),
                              children: [
                                YumehubGroupedSection(
                                  children: [
                                    for (final w in _items)
                                      YumehubListRow(
                                        leading: YumehubIconBadge(
                                          icon: w.isPullRequest
                                              ? CupertinoIcons.arrow_branch
                                              : CupertinoIcons.smallcircle_circle,
                                          color: w.isMerged
                                              ? YumehubColors.mergedPurple(isDark)
                                              : w.state == 'open'
                                                  ? YumehubColors.openGreen(isDark)
                                                  : YumehubColors.closedRed(isDark),
                                        ),
                                        title: w.title,
                                        subtitle:
                                            '${w.repoFullName} #${w.number} · ${formatRelativeTime(w.updatedAt, isZh: s.isZh)}',
                                        trailingText: w.commentsCount > 0
                                            ? '${w.commentsCount}'
                                            : null,
                                        onTap: () {
                                          final parts = w.repoFullName.split('/');
                                          if (parts.length == 2) {
                                            Navigator.of(context).push(
                                              MaterialPageRoute(
                                                builder: (_) => WorkDetailPage(
                                                  owner: parts[0],
                                                  repo: parts[1],
                                                  number: w.number,
                                                  isPullRequest: w.isPullRequest,
                                                ),
                                              ),
                                            );
                                          }
                                        },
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
