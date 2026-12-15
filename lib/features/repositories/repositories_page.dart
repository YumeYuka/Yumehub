import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/explore/explore_page.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class RepositoriesPage extends ConsumerStatefulWidget {
  const RepositoriesPage({
    super.key,
    this.login,
    this.starredOnly = false,
  });

  final String? login;
  final bool starredOnly;

  @override
  ConsumerState<RepositoriesPage> createState() => _RepositoriesPageState();
}

class _RepositoriesPageState extends ConsumerState<RepositoriesPage> {
  List<RepoItem> _repos = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(githubClientProvider);
      final List<RepoItem> items;
      if (widget.starredOnly) {
        items = await client.getStarredRepos(widget.login);
      } else if (widget.login != null && widget.login!.isNotEmpty) {
        items = await client.getUserRepos(widget.login!);
      } else {
        items = await client.getMyRepos();
      }
      if (mounted) {
        setState(() {
          _repos = items;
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
    final title = widget.starredOnly ? s.starred : s.repositories;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _repos.isEmpty
                  ? EmptyStateView(message: s.noData)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        children: [
                          YumehubGroupedSection(
                            children: [
                              for (final r in _repos) RepoListRow(repo: r),
                            ],
                          ),
                        ],
                      ),
                    ),
    );
  }
}
