import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class ActionsPage extends ConsumerStatefulWidget {
  const ActionsPage({
    super.key,
    required this.owner,
    required this.repo,
  });

  final String owner;
  final String repo;

  @override
  ConsumerState<ActionsPage> createState() => _ActionsPageState();
}

class _ActionsPageState extends ConsumerState<ActionsPage> {
  List<WorkflowRunItem> _runs = const [];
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
          .getWorkflowRuns(widget.owner, widget.repo);
      if (mounted) {
        setState(() {
          _runs = list;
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
      appBar: AppBar(title: Text(s.actions)),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _runs.isEmpty
                  ? EmptyStateView(message: s.noData)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        children: [
                          YumehubGroupedSection(
                            children: [
                              for (final run in _runs)
                                YumehubListRow(
                                  leading: YumehubIconBadge(
                                    icon: run.conclusion == 'success'
                                        ? CupertinoIcons.checkmark_alt
                                        : run.conclusion == 'failure'
                                            ? CupertinoIcons.xmark
                                            : CupertinoIcons.clock,
                                    color: run.conclusion == 'success'
                                        ? YumehubColors.openGreen(isDark)
                                        : run.conclusion == 'failure'
                                            ? YumehubColors.closedRed(isDark)
                                            : YumehubColors.warningOrange(isDark),
                                  ),
                                  title: run.name,
                                  subtitle:
                                      '#${run.runNumber} · ${run.headBranch} · ${run.actorLogin ?? ''} · ${formatRelativeTime(run.createdAt, isZh: s.isZh)}',
                                  onTap: run.htmlUrl != null
                                      ? () => launchUrl(
                                            Uri.parse(run.htmlUrl!),
                                            mode: LaunchMode.externalApplication,
                                          )
                                      : null,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
    );
  }
}
