import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'package:yumehub/features/repository/repository_page.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/moe_refresh.dart';
import 'package:yumehub/ui/widgets/moe_route.dart';
import 'package:yumehub/ui/widgets/moe_skeleton.dart';
import 'package:yumehub/ui/widgets/empty_scene.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';
import 'package:yumehub/core/network/access_error.dart';
import 'package:yumehub/data/api/discovery.dart';
import 'package:yumehub/ui/widgets/state_views.dart';
import 'package:yumehub/core/locale/app_strings.dart';

/// The widget key identifies the account, query and filter. A refresh can
/// supersede an append but a late append must never replace fresh rows.
class RepositoryCards extends StatefulWidget {
  const RepositoryCards({
    super.key,
    required this.load,
    required this.strings,
    this.title,
    this.onSearch,
    this.action,
    this.cover = false,
    this.query = '',
    this.filtered = false,
    this.matchDescription = true,
    this.language,
    this.sort = 'updated',
    this.onLanguages,
  });
  final Future<RepositoryBatch> Function(String? cursor) load;
  final AppStrings strings;
  final String? title;
  final VoidCallback? onSearch;
  final Widget? action;
  final bool cover, filtered;
  final String query, sort;
  final bool matchDescription;
  final String? language;
  final ValueChanged<Set<String>>? onLanguages;
  @override
  State<RepositoryCards> createState() => _RepositoryCardsState();
}

class _RepositoryCardsState extends State<RepositoryCards> {
  final _scroll = ScrollController(keepScrollOffset: false);
  final _rows = <String, RepoItem>{};
  final _seen = <String>{};
  String? _next;
  int _request = 0;
  bool _busy = false, _append = false, _failed = false, _ready = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    _load();
  }

  @override
  void didUpdateWidget(RepositoryCards old) {
    super.didUpdateWidget(old);
    if (old.query != widget.query ||
        old.sort != widget.sort ||
        old.language != widget.language) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(0);
        _nearEnd();
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _nearEnd() {
    if (!_busy &&
        !_failed &&
        _next != null &&
        _scroll.hasClients &&
        _scroll.position.hasContentDimensions &&
        (_scroll.position.extentAfter < 320 || widget.sort != 'updated')) {
      _load(more: true);
    }
  }

  Future<void> _load({bool more = false}) async {
    if ((_busy && (more || !_append)) || (more && _next == null)) return;
    final request = ++_request;
    final cursor = more ? _next : null;
    setState(() {
      _busy = true;
      _append = more;
      _failed = false;
    });
    try {
      final page = await widget.load(cursor);
      if (!mounted || _request != request) return;
      if (!more) {
        _rows.clear();
        _seen.clear();
      }
      if (cursor != null) _seen.add(cursor);
      final previousCount = _rows.length;
      for (final item in page.items) {
        _rows[item.fullName.toLowerCase()] = item;
      }
      if (widget.onLanguages != null) {
        widget.onLanguages!({
          for (final r in _rows.values)
            if (r.language?.isNotEmpty == true) r.language!,
        });
      }
      _ready = true;
      _next =
          _seen.contains(page.next) ||
              page.items.isEmpty ||
              (more &&
                  previousCount == _rows.length &&
                  widget.sort != 'updated')
          ? null
          : page.next;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _request == request) _nearEnd();
      });
    } catch (error) {
      if (!mounted || _request != request) return;
      if (accessLost(error)) {
        _rows.clear();
        _seen.clear();
        _next = null;
        widget.onLanguages?.call({});
        _ready = false;
        _append = false;
      }
      _failed = true;
    } finally {
      if (mounted && request == _request) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final query = widget.query.toLowerCase();
    final rows = _rows.values
        .where(
          (r) =>
              (widget.language == null || widget.language == r.language) &&
              (query.isEmpty ||
                  r.fullName.toLowerCase().contains(query) ||
                  (widget.matchDescription &&
                      (r.description?.toLowerCase().contains(query) ?? false))),
        )
        .toList();
    if (widget.sort != 'updated') {
      rows.sort((a, b) {
        final stars = widget.sort == 'stars' ? b.stars.compareTo(a.stars) : 0;
        return stars != 0
            ? stars
            : a.fullName.toLowerCase().compareTo(b.fullName.toLowerCase());
      });
    }
    final filtered = widget.filtered || query.isNotEmpty;
    final slivers = <Widget>[
      SkeletonSliver.cards(
        ids: [for (final item in rows) item.fullName.toLowerCase()],
        loading: _busy && (!_ready || _append),
        appending: _append,
        cover: widget.cover,
        shape: CardShape.repository,
        itemBuilder: (_, i) => RepositoryResultCard(rows[i]),
      ),
      if (_failed)
        SliverToBoxAdapter(
          child: ErrorRetryView(
            message: s.loadFailed,
            retryLabel: s.retry,
            onRetry: () => _load(more: _append),
          ),
        )
      else if (_ready && rows.isEmpty && _next == null)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: SceneMessage(
              filtered ? EmptyScene.search : EmptyScene.inbox,
              filtered
                  ? (s.isZh ? '没有匹配的仓库' : 'No matching repositories')
                  : s.noData,
            ),
          ),
        ),
    ];
    if (widget.title != null) {
      return MoeRootPage(
        title: widget.title!,
        controller: _scroll,
        subpage: true,
        gap: 12,
        onSearch: widget.onSearch,
        action: widget.action,
        onRefresh: _load,
        slivers: slivers,
      );
    }
    return MoeRefresh(
      onRefresh: _load,
      child: CustomScrollView(
        controller: _scroll,
        physics: const MoeRefreshPhysics(),
        slivers: slivers,
      ),
    );
  }
}

class RepositoryResultCard extends StatelessWidget {
  const RepositoryResultCard(this.repo, {super.key});
  final RepoItem repo;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final secondary = YumehubColors.secondaryText(dark);
    final language = repo.language?.trim() ?? '';
    Widget stat(IconData icon, int count) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Icon(icon, size: 17, color: secondary),
        Flexible(
          child: Text(
            count.toString(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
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
            if (repo.coverUrl case final url?)
              Image.network(
                url,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                frameBuilder: (context, child, frame, sync) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: AspectRatio(
                    aspectRatio: 1.91,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SkeletonSwap(
                        placeholder: const SkeletonBlock(radius: 12),
                        child: frame == null ? null : child,
                      ),
                    ),
                  ),
                ),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            Row(
              children: [
                UserAvatar(url: repo.ownerAvatar, name: repo.owner, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${repo.owner} / ${repo.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      height: 22 / 17,
                      letterSpacing: -.43,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            if (repo.description?.trim().isNotEmpty == true)
              Padding(
                padding: const EdgeInsets.only(top: 14),
                child: Text(
                  repo.description!,
                  style: TextStyle(
                    fontSize: 16,
                    letterSpacing: -.43,
                    height: 1.5,
                    color: secondary,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const SizedBox(height: 14),
            DefaultTextStyle(
              style: TextStyle(fontSize: 15, height: 20 / 15, color: secondary),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Flexible(
                    flex: 2,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 12,
                      children: [
                        Flexible(child: stat(LucideIcons.star, repo.stars)),
                        Flexible(child: stat(LucideIcons.bookCopy, repo.forks)),
                      ],
                    ),
                  ),
                  if (language.isNotEmpty)
                    Flexible(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 6,
                        children: [
                          CircleAvatar(
                            radius: 4.5,
                            backgroundColor: languageColorFor(language),
                          ),
                          Flexible(
                            child: Text(
                              language,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
