import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/data/api/dashboard.dart';
import 'package:yumehub/ui/widgets/avatar_view.dart';
import 'package:yumehub/ui/widgets/moe_scaffold.dart';

/// Content below the activity byline. Detail cards have a separate title;
/// user and repository cards put their summary directly under the heading.
class FeedContent extends StatelessWidget {
  const FeedContent({
    super.key,
    required this.item,
    required this.zh,
    required this.onOpen,
    required this.onHeading,
    required this.onToggle,
    required this.selected,
    required this.busy,
  });
  final DashboardEvent item;
  final bool zh, busy;
  final bool? selected;
  final VoidCallback onOpen, onHeading, onToggle;
  static const _heading = TextStyle(
    fontSize: 17,
    height: 22 / 17,
    fontWeight: FontWeight.w500,
    letterSpacing: -.43,
  );
  static const _title = TextStyle(
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w500,
    letterSpacing: -.43,
  );
  static const _footnote = TextStyle(
    fontSize: 15,
    height: 20 / 15,
    letterSpacing: -.08,
  );
  static const _action = TextStyle(
    fontSize: 16,
    height: 22 / 16,
    letterSpacing: -.43,
  );

  bool get _compact => item.event.type == 'PullRequestEvent';
  bool get _user => item.target != null;
  bool get _detail => item.number != null || item.event.type == 'ReleaseEvent';

  Widget _header(Color secondary) {
    final name = item.target ?? item.event.repoName;
    final title = item.title;
    return InkWell(
      onTap: onHeading,
      child: Row(
        children: [
          UserAvatar(url: item.avatar, name: name, size: _user ? 40 : 18),
          SizedBox(width: _user ? 10 : 8),
          if (_user)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title?.trim().isNotEmpty == true ? title! : name,
                    style: _title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    name,
                    style: _footnote.copyWith(color: secondary),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            )
          else ...[
            Flexible(
              child: Text(
                name.replaceFirst('/', ' / '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _heading,
              ),
            ),
            if (!_compact && item.number != null) ...[
              const SizedBox(width: 4),
              Text('#${item.number}', style: _heading, maxLines: 1),
            ],
            if (item.event.type == 'DiscussionEvent') ...[
              const SizedBox(width: 8),
              const Icon(LucideIcons.messagesSquare, size: 20),
            ],
          ],
        ],
      ),
    );
  }

  Widget _metadata(Color secondary) {
    final style = _footnote.copyWith(color: secondary);
    if (_user) {
      final stats = [
        if (item.repositories case final n?)
          zh ? '$n 个仓库' : '$n ${n == 1 ? 'repository' : 'repositories'}',
        if (item.followers case final n?)
          zh ? '$n 个关注者' : '$n ${n == 1 ? 'follower' : 'followers'}',
      ];
      if (stats.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Text(
          stats.join(' · '),
          style: style,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      );
    }
    final language = item.language;
    if (item.stars == null &&
        item.contributors == null &&
        (language == null || language.isEmpty)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        children: [
          for (final (icon, value) in [
            (LucideIcons.star, item.stars),
            (LucideIcons.userRound, item.contributors),
          ])
            if (value != null) ...[
              Icon(icon, size: 17, color: secondary),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  '$value',
                  style: style,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 12),
            ],
          if (language != null && language.isNotEmpty)
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  CircleAvatar(
                    radius: 4.5,
                    backgroundColor: languageColorFor(language),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      language,
                      style: style,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _button(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final filled = selected == true;
    final tint = !_user && filled
        ? YumehubColors.readableForeground(
            colors.primary,
            YumehubColors.elevatedBackground(
              colors.brightness == Brightness.dark,
            ),
            colors.onSurface,
          )
        : colors.onSurface;
    final label = switch ((_detail, _user, filled)) {
      (true, _, _) => zh ? '阅读更多' : 'Read more',
      (_, true, true) => zh ? '已关注' : 'Following',
      (_, true, false) => zh ? '关注' : 'Follow',
      (_, false, true) => zh ? '已加星标' : 'Starred',
      (_, false, false) => zh ? '标星' : 'Star',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: MoeGlass(
        child: InkWell(
          onTap: _detail
              ? onOpen
              : busy
              ? null
              : onToggle,
          child: SizedBox(
            height: 48,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (!_detail) ...[
                  TweenAnimationBuilder<Color?>(
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    tween: ColorTween(end: tint),
                    curve: Curves.fastOutSlowIn,
                    builder: (_, color, _) => Icon(
                      _user
                          ? (filled ? LucideIcons.check : LucideIcons.plus)
                          : (filled ? Icons.star : LucideIcons.star),
                      size: 20,
                      color: color,
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    busy ? '$label · ${zh ? '处理中' : 'Pending'}' : label,
                    style: _action.copyWith(color: colors.onSurface),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (_detail) ...[
                  const SizedBox(width: 8),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 20,
                    color: colors.primary,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final secondary = YumehubColors.secondaryText(
      Theme.of(context).brightness == Brightness.dark,
    );
    final title = item.title;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.cover case final url?)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: AspectRatio(
              aspectRatio: 1.91,
              child: ClipRSuperellipse(
                borderRadius: BorderRadius.circular(12),
                child: CachedNetworkImage(
                  imageUrl: url,
                  fit: BoxFit.cover,
                  errorWidget: (_, _, _) => ColoredBox(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    child: Icon(LucideIcons.imageOff, color: secondary),
                  ),
                ),
              ),
            ),
          ),
        _header(secondary),
        if (_detail)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Text(
              title?.trim().isNotEmpty == true
                  ? title!
                  : item.event.type == 'ReleaseEvent'
                  ? (zh ? '发布版本' : 'Release')
                  : _compact
                  ? (zh
                        ? '拉取请求 #${item.number}'
                        : 'Pull request #${item.number}')
                  : (zh ? '讨论' : 'Discussions'),
              style: _compact
                  ? _title.copyWith(
                      fontSize: 16,
                      height: 22 / 16,
                      letterSpacing: -.43,
                    )
                  : _title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (item.description?.trim().isNotEmpty == true)
          Padding(
            padding: EdgeInsets.only(top: _detail ? 4 : 14),
            child: Text(
              item.description!,
              maxLines: _detail ? 3 : 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _compact ? 14 : 16,
                letterSpacing: -.43,
                height: _compact ? 20 / 14 : 24 / 16,
                fontWeight: FontWeight.w400,
                color: secondary,
              ),
            ),
          ),
        if (!_detail) _metadata(secondary),
        if (_detail || selected != null) _button(context),
      ],
    );
  }
}
