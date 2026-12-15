import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/ui/widgets/grouped_list.dart';
import 'package:yumehub/ui/widgets/markdown_view.dart';
import 'package:yumehub/ui/widgets/state_views.dart';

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

class _WorkspacesPageState extends ConsumerState<WorkspacesPage> {
  late String _branch;
  List<String> _branches = const [];
  List<RepoContentItem> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _branch = widget.defaultBranch;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final client = ref.read(githubClientProvider);
      final items = await client.getContents(
        widget.owner,
        widget.repo,
        path: widget.path,
        ref: _branch,
      );
      if (_branches.isEmpty) {
        _branches = await client.getBranches(widget.owner, widget.repo);
      }
      if (mounted) {
        setState(() {
          _items = items;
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

  void _pickBranch() {
    if (_branches.isEmpty) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => ListView(
        shrinkWrap: true,
        children: [
          for (final b in _branches)
            ListTile(
              title: Text(b),
              trailing: b == _branch ? const Icon(CupertinoIcons.check_mark) : null,
              onTap: () {
                Navigator.pop(context);
                setState(() => _branch = b);
                _load();
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final title =
        widget.path.isEmpty ? widget.repo : widget.path.split('/').last;

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          TextButton.icon(
            onPressed: _pickBranch,
            icon: const Icon(CupertinoIcons.arrow_branch, size: 15),
            label: Text(_branch),
          ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _items.isEmpty
                  ? EmptyStateView(message: s.noData)
                  : ListView(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      children: [
                        YumehubGroupedSection(
                          header: widget.path.isEmpty ? '/' : widget.path,
                          children: [
                            for (final item in _items)
                              YumehubListRow(
                                leading: Icon(
                                  item.isDir
                                      ? CupertinoIcons.folder_fill
                                      : CupertinoIcons.doc_text,
                                  color: item.isDir
                                      ? const Color(0xFF007AFF)
                                      : YumehubColors.secondaryText(
                                          Theme.of(context).brightness ==
                                              Brightness.dark,
                                        ),
                                  size: 20,
                                ),
                                title: item.name,
                                trailingText: item.isDir
                                    ? null
                                    : _formatBytes(item.size),
                                onTap: () {
                                  if (item.isDir) {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => WorkspacesPage(
                                          owner: widget.owner,
                                          repo: widget.repo,
                                          defaultBranch: _branch,
                                          path: item.path,
                                        ),
                                      ),
                                    );
                                  } else {
                                    Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (_) => FileViewerPage(
                                          owner: widget.owner,
                                          repo: widget.repo,
                                          path: item.path,
                                          branch: _branch,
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
    );
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '${bytes}B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)}KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)}MB';
  }
}

class FileViewerPage extends ConsumerStatefulWidget {
  const FileViewerPage({
    super.key,
    required this.owner,
    required this.repo,
    required this.path,
    required this.branch,
  });

  final String owner;
  final String repo;
  final String path;
  final String branch;

  @override
  ConsumerState<FileViewerPage> createState() => _FileViewerPageState();
}

class _FileViewerPageState extends ConsumerState<FileViewerPage> {
  String _content = '';
  bool _loading = true;
  String? _error;
  bool _renderMarkdown = false;
  double _fontSize = 12.5;

  bool get _isMarkdown =>
      widget.path.toLowerCase().endsWith('.md') ||
      widget.path.toLowerCase().endsWith('.markdown');

  @override
  void initState() {
    super.initState();
    _renderMarkdown = _isMarkdown;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final text = await ref.read(githubClientProvider).getFileContent(
            widget.owner,
            widget.repo,
            widget.path,
            ref: widget.branch,
          );
      if (mounted) {
        setState(() {
          _content = text;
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
    final fileName = widget.path.split('/').last;
    final lines = _content.split('\n');

    return Scaffold(
      appBar: AppBar(
        title: Text(fileName),
        actions: [
          if (_isMarkdown)
            IconButton(
              icon: Icon(
                _renderMarkdown
                    ? CupertinoIcons.chevron_left_slash_chevron_right
                    : CupertinoIcons.doc_richtext,
              ),
              onPressed: () =>
                  setState(() => _renderMarkdown = !_renderMarkdown),
            ),
          IconButton(
            icon: const Icon(CupertinoIcons.doc_on_doc),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: _content));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(s.copied)),
              );
            },
          ),
        ],
      ),
      body: _loading
          ? const LoadingView()
          : _error != null
              ? ErrorRetryView(
                  message: _error!,
                  retryLabel: s.retry,
                  onRetry: _load,
                )
              : _renderMarkdown
                  ? SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: YumehubMarkdownView(data: _content),
                    )
                  : GestureDetector(
                      onScaleUpdate: (details) {
                        if (details.scale != 1.0) {
                          setState(() {
                            _fontSize = (_fontSize * details.scale)
                                .clamp(9.0, 22.0);
                          });
                        }
                      },
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (var i = 0; i < lines.length; i++)
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: 42,
                                      child: Text(
                                        '${i + 1}',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: _fontSize,
                                          color: YumehubColors.tertiaryText(
                                            isDark,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    SelectableText(
                                      lines[i],
                                      style: TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: _fontSize,
                                        height: 1.45,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
    );
  }
}
