import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/profile/profile_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class RepoActivityPage extends ConsumerStatefulWidget {
  const RepoActivityPage({
    super.key,
    required this.owner,
    required this.repo,
  });

  final String owner;
  final String repo;

  @override
  ConsumerState<RepoActivityPage> createState() => _RepoActivityPageState();
}

class _RepoActivityPageState extends ConsumerState<RepoActivityPage> {
  List<FeedEventItem> _events = const [];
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
      final list = await ref
          .read(githubClientProvider)
          .getRepoEvents(widget.owner, widget.repo);
      if (mounted) {
        setState(() {
          _events = list;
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
    return Scaffold(
      appBar: AppBar(title: Text(s.activity)),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _events.isEmpty
                  ? EmptyStateView(message: s.noData)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        children: [
                          YumehubGroupedSection(
                            children: [
                              for (final ev in _events)
                                YumehubListRow(
                                  leading: UserAvatar(
                                    url: ev.actorAvatar,
                                    name: ev.actorLogin,
                                    size: 32,
                                  ),
                                  title: '${ev.actorLogin} ${ev.actionText}',
                                  subtitle: formatRelativeTime(
                                    ev.createdAt,
                                    isZh: s.isZh,
                                  ),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          ProfilePage(login: ev.actorLogin),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
    );
  }
}
