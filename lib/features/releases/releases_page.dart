import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/core/utils/time_format.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

class ReleasesPage extends ConsumerStatefulWidget {
  const ReleasesPage({
    super.key,
    required this.owner,
    required this.repo,
  });

  final String owner;
  final String repo;

  @override
  ConsumerState<ReleasesPage> createState() => _ReleasesPageState();
}

class _ReleasesPageState extends ConsumerState<ReleasesPage> {
  List<ReleaseItem> _releases = const [];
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
          .getReleases(widget.owner, widget.repo);
      if (mounted) {
        setState(() {
          _releases = list;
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
      appBar: AppBar(title: Text(s.releases)),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _releases.isEmpty
                  ? EmptyStateView(message: s.noData, icon: CupertinoIcons.tag)
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _releases.length,
                        itemBuilder: (context, index) {
                          final r = _releases[index];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 14),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: YumehubColors.elevatedBackground(isDark),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        r.name,
                                        style: const TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .primary
                                            .withValues(alpha: 0.14),
                                        borderRadius: BorderRadius.circular(999),
                                      ),
                                      child: Text(
                                        r.tagName,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${r.authorLogin ?? ''} · ${formatRelativeTime(r.publishedAt, isZh: s.isZh)}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: YumehubColors.secondaryText(isDark),
                                  ),
                                ),
                                if (r.body != null && r.body!.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  YumehubMarkdownView(data: r.body!),
                                ],
                                if (r.assets.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  for (final a in r.assets)
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      dense: true,
                                      leading: const Icon(
                                        CupertinoIcons.arrow_down_doc,
                                        size: 18,
                                      ),
                                      title: Text(a.name),
                                      trailing: Text(
                                        '${(a.size / (1024 * 1024)).toStringAsFixed(1)} MB',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: YumehubColors.secondaryText(
                                            isDark,
                                          ),
                                        ),
                                      ),
                                      onTap: () => launchUrl(
                                        Uri.parse(a.browserDownloadUrl),
                                        mode: LaunchMode.externalApplication,
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
    );
  }
}
