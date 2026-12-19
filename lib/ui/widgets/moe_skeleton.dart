import 'package:flutter/material.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'grouped_list.dart';
import 'skeleton_swap.dart';

export 'skeleton_swap.dart';

/// Static primitives. No shader, sweep or ticker while a request is pending.
class SkeletonBlock extends StatelessWidget {
  const SkeletonBlock({
    super.key,
    this.width,
    this.height = 12,
    this.radius = 4,
  });
  const SkeletonBlock.avatar(
    double size, {
    super.key,
    bool organization = false,
  }) : width = size,
       height = size,
       radius = size * (organization ? .22 : .5);
  final double? width;
  final double height, radius;
  @override
  Widget build(BuildContext context) => Container(
    width: width ?? double.infinity,
    height: height,
    decoration: BoxDecoration(
      color: YumehubColors.skeleton(
        Theme.of(context).brightness == Brightness.dark,
      ),
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.fraction, [this.font = 16, this.line = 22]);
  final double fraction, font, line;
  @override
  Widget build(BuildContext context) {
    final scaled = MediaQuery.textScalerOf(context).scale(font);
    return SizedBox(
      width: double.infinity,
      height: scaled * line / font,
      child: FractionallySizedBox(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: fraction,
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: SkeletonBlock(height: scaled * .7),
        ),
      ),
    );
  }
}

class SkeletonRow extends StatelessWidget {
  const SkeletonRow({
    super.key,
    this.size = 30,
    this.subtitle = true,
    this.organization = false,
    this.width = .57,
  });
  final double size, width;
  final bool subtitle, organization;
  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: subtitle ? 68 : 52),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          SkeletonBlock.avatar(size, organization: organization),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [_Line(width), if (subtitle) const _Line(.83, 13, 18)],
            ),
          ),
        ],
      ),
    ),
  );
}

class SkeletonRows extends StatelessWidget {
  const SkeletonRows({
    super.key,
    this.count = 4,
    this.subtitle = true,
    this.size = 30,
  });
  final int count;
  final bool subtitle;
  final double size;
  @override
  Widget build(BuildContext context) => YumehubGroupedSection(
    children: [
      for (var i = 0; i < count; i++)
        SkeletonRow(
          subtitle: subtitle,
          size: size,
          width: [.46, .72, .55, .64][i % 4],
        ),
    ],
  );
}

/// Allows a page placeholder to fit short viewports and large accessibility fonts.
class SkeletonPage extends StatelessWidget {
  const SkeletonPage({super.key, this.child = const SkeletonRows()});
  final Widget child;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    primary: false,
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: child,
  );
}

class MarkdownSkeleton extends StatelessWidget {
  const MarkdownSkeleton({
    super.key,
    this.compact = false,
    this.padding = const EdgeInsets.all(16),
  });
  final EdgeInsets padding;
  final bool compact;

  static Widget _paragraph(List<double> widths, {double gap = 8}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: gap,
    children: [
      for (final w in widths)
        FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: w,
          child: const SkeletonBlock(height: 14),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 140),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 24,
        children: [
          const Row(
            spacing: 8,
            children: [
              Expanded(flex: 70, child: SkeletonBlock(height: 20)),
              Expanded(flex: 18, child: SkeletonBlock(height: 20)),
              Expanded(flex: 10, child: SkeletonBlock(height: 20)),
            ],
          ),
          _paragraph([.94, .86, .58]),
          if (!compact) ...[
            Row(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SkeletonBlock(width: 4, height: 96),
                Expanded(child: _paragraph([.9, .78, .5])),
              ],
            ),
            Column(
              spacing: 12,
              children: [
                for (var i = 0; i < 4; i++)
                  Row(
                    spacing: 12,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SkeletonBlock(width: i.isEven ? 20 : 12, height: 20),
                      Expanded(child: _paragraph([i == 3 ? .52 : .82])),
                    ],
                  ),
              ],
            ),
            _paragraph([.88, .96, .74, .42]),
            Row(
              spacing: 12,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SkeletonBlock(width: 4, height: 128),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: _paragraph([.56, .9, .72, .42, .66], gap: 10),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    ),
  );
}

/// Geometry shared by a timeline byline and its preview, including the gap
/// outside the card. The 48 dp action slot is not a trailing pill.
class FeedFrame extends StatelessWidget {
  const FeedFrame({super.key, required this.byline, required this.preview});
  final Widget byline, preview;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(22, 8, 14, 14),
          child: byline,
        ),
        YumehubGroupedSection(children: [preview]),
      ],
    ),
  );
}

class ProfileDetailsSkeleton extends StatelessWidget {
  const ProfileDetailsSkeleton({super.key});
  @override
  Widget build(BuildContext context) => YumehubGroupedSection(
    dividerIndent: 62,
    children: [
      for (var i = 0; i < 3; i++)
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 12,
              children: [
                const SkeletonBlock.avatar(22),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 2,
                    children: [
                      _Line(i == 0 ? .64 : .45),
                      if (i < 2) const _Line(.28, 13, 18),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}

/// Entry groups use icon tiles and fixed-width counters, not round avatars.
class EntrySkeleton extends StatelessWidget {
  const EntrySkeleton({super.key, this.profile = false});
  final bool profile;
  @override
  Widget build(BuildContext context) => YumehubGroupedSection(
    dividerIndent: profile ? 52 : 56,
    children: [
      for (var i = 0; i < (profile ? 3 : 5); i++)
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: profile ? 8 : 12,
              children: [
                const SkeletonBlock(width: 28, height: 28, radius: 8),
                Expanded(
                  child: _Line(
                    profile
                        ? .4
                        : i == 0
                        ? .3
                        : .42,
                    17,
                    22,
                  ),
                ),
                if (profile)
                  const Row(
                    spacing: 16,
                    children: [
                      SkeletonBlock(width: 24, height: 14),
                      SkeletonBlock(width: 8, height: 14),
                    ],
                  )
                else
                  const SkeletonBlock(width: 20, height: 11),
              ],
            ),
          ),
        ),
    ],
  );
}

class CommitSkeleton extends StatelessWidget {
  const CommitSkeleton({super.key});
  @override
  Widget build(BuildContext context) => const YumehubGroupedSection(
    margin: EdgeInsets.zero,
    children: [
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 10,
          children: [
            _Line(.85, 17, 22),
            Row(
              spacing: 8,
              children: [
                SkeletonBlock.avatar(24),
                Expanded(child: _Line(.35, 17, 22)),
                SkeletonBlock(width: 45, height: 10),
              ],
            ),
          ],
        ),
      ),
    ],
  );
}

class DirectorySkeleton extends StatelessWidget {
  const DirectorySkeleton({super.key});
  @override
  Widget build(BuildContext context) => YumehubGroupedSection(
    margin: EdgeInsets.zero,
    dividerIndent: 44,
    children: [
      for (var i = 0; i < 6; i++)
        const SizedBox(
          height: 52,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              spacing: 8,
              children: [
                SkeletonBlock(width: 20, height: 20),
                Expanded(child: _Line(.45)),
                SkeletonBlock(width: 48, height: 10),
              ],
            ),
          ),
        ),
    ],
  );
}

class WorkHeaderSkeleton extends StatelessWidget {
  const WorkHeaderSkeleton({super.key});
  @override
  Widget build(BuildContext context) => YumehubGroupedSection(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final width in const [68.0, 52.0, 84.0, 60.0, 72.0])
                SkeletonBlock(width: width, height: 24, radius: 12),
            ],
          ),
        ),
      ),
    ],
  );
}

enum CardShape {
  notification,
  feed,
  work,
  repository,
  person,
  organization,
  code,
  release,
  comment,
}

class CardSkeleton extends StatelessWidget {
  const CardSkeleton(
    this.shape, {
    super.key,
    this.cover = false,
    this.contentOnly = false,
  });
  final bool contentOnly;
  final CardShape shape;
  final bool cover;

  @override
  Widget build(BuildContext context) {
    final card = switch (shape) {
      CardShape.person => const Padding(
        padding: EdgeInsets.all(12),
        child: Row(
          spacing: 12,
          children: [
            SkeletonBlock.avatar(48),
            Expanded(
              child: Column(
                spacing: 4,
                children: [
                  _Line(.45, 17, 22),
                  _Line(.3, 13, 18),
                  _Line(.7, 13, 18),
                ],
              ),
            ),
          ],
        ),
      ),
      CardShape.organization => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            spacing: 8,
            children: [
              SkeletonBlock.avatar(40, organization: true),
              Expanded(
                child: Column(
                  children: [_Line(.45, 17, 22), _Line(.3, 15, 20)],
                ),
              ),
            ],
          ),
        ),
      ),
      CardShape.notification => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox.square(
            dimension: MediaQuery.textScalerOf(
              context,
            ).scale(22).clamp(23.0, double.infinity),
            child: const Center(child: SkeletonBlock.avatar(23)),
          ),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              children: [
                _Line(.92),
                _Line(.48),
                SizedBox(height: 3),
                Row(
                  children: [
                    Expanded(child: _Line(.72, 13, 18)),
                    SizedBox(width: 8),
                    SkeletonBlock(width: 30, height: 11),
                  ],
                ),
                SizedBox(height: 3),
                Row(
                  children: [
                    SkeletonBlock.avatar(16),
                    SizedBox(width: 6),
                    Expanded(child: _Line(.78, 13, 18)),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
      CardShape.work => const Column(
        spacing: 13,
        children: [
          Row(
            spacing: 10,
            children: [
              SkeletonBlock.avatar(34),
              Expanded(
                child: Column(
                  children: [_Line(.43, 15, 19), _Line(.69, 12, 16)],
                ),
              ),
              SkeletonBlock.avatar(20),
            ],
          ),
          Column(children: [_Line(.9), _Line(.56)]),
          SizedBox(
            height: 24,
            child: Row(
              spacing: 10,
              children: [
                SkeletonBlock(width: 46, height: 16, radius: 8),
                Expanded(child: _Line(.35, 13, 18)),
                SkeletonBlock(width: 38, height: 12),
              ],
            ),
          ),
        ],
      ),
      CardShape.code => const Column(
        children: [
          _Line(.68),
          _Line(.51, 13, 18),
          SizedBox(height: 8),
          SkeletonBlock(height: 60),
        ],
      ),
      CardShape.release => const Column(
        children: [
          _Line(.53, 18, 24),
          _Line(.74, 13, 18),
          SizedBox(height: 14),
          _Line(.98),
          _Line(.87),
          _Line(.64),
          SizedBox(height: 12),
          SkeletonBlock(height: 38, radius: 8),
        ],
      ),
      CardShape.comment => const Column(
        spacing: 12,
        children: [
          _Author(24),
          Column(children: [_Line(.98), _Line(.92), _Line(.47)]),
        ],
      ),
      CardShape.feed => const Column(
        spacing: 14,
        children: [
          _Author(18, fraction: .65, font: 17, line: 22),
          Column(
            children: [
              _Line(.9, 18, 24),
              SizedBox(height: 4),
              _Line(.94, 16, 24),
              _Line(.94, 16, 24),
              _Line(.55, 16, 24),
            ],
          ),
          SizedBox(height: 48, child: Center(child: _Line(.45, 17, 22))),
        ],
      ),
      CardShape.repository => Column(
        spacing: 14,
        children: [
          if (cover)
            const AspectRatio(
              aspectRatio: 1.91,
              child: SkeletonBlock(radius: 12),
            ),
          const _Author(18, fraction: .6, font: 17, line: 22),
          const Column(children: [_Line(.9, 16, 24), _Line(.55, 16, 24)]),
          const Row(
            spacing: 12,
            children: [
              Expanded(child: _Line(.5, 13, 20)),
              Expanded(child: _Line(.5, 13, 20)),
              Expanded(child: _Line(.8, 13, 20)),
            ],
          ),
        ],
      ),
    };
    if (shape == CardShape.feed) {
      return FeedFrame(
        byline: const _Author(30, fraction: .7, font: 13, line: 18),
        preview: Padding(padding: const EdgeInsets.all(16), child: card),
      );
    }
    final inset = switch (shape) {
      CardShape.person || CardShape.organization => EdgeInsets.zero,
      CardShape.notification => const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: 12,
      ),
      CardShape.work => const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
      _ => const EdgeInsets.all(16),
    };
    final content = Padding(padding: inset, child: card);
    return contentOnly ? content : _cardFrame(content);
  }
}

Widget _cardFrame(Widget content, {Key? key}) => YumehubGroupedSection(
  key: key,
  margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
  children: [content],
);

class _Author extends StatelessWidget {
  const _Author(
    this.size, {
    this.fraction = .64,
    this.font = 15,
    this.line = 21,
  });
  final double size, fraction, font, line;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      SkeletonBlock.avatar(size),
      const SizedBox(width: 8),
      Expanded(child: _Line(fraction, font, line)),
    ],
  );
}

class HeaderSkeleton extends StatelessWidget {
  const HeaderSkeleton({super.key, this.profile = false});
  final bool profile;
  @override
  Widget build(BuildContext context) {
    if (profile) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          SkeletonBlock.avatar(100),
          SizedBox(
            height: 28,
            child: Center(
              child: FractionallySizedBox(
                widthFactor: .38,
                child: SkeletonBlock(height: 20),
              ),
            ),
          ),
          AudienceSkeleton(),
        ],
      );
    }
    return const Padding(
      padding: EdgeInsets.fromLTRB(14, 20, 14, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.only(start: 12, end: 6),
            child: Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Column(
                    children: [_Line(.36, 12, 16), _Line(.72, 34, 43)],
                  ),
                ),
                SkeletonBlock.avatar(55, organization: true),
              ],
            ),
          ),
          SizedBox(height: 11),
          Padding(
            padding: EdgeInsetsDirectional.only(start: 12),
            child: _Line(.86, 15, 22),
          ),
          SizedBox(height: 20),
          SizedBox(
            height: 34,
            child: Row(
              spacing: 8,
              children: [
                Expanded(child: SkeletonBlock(height: 28, radius: 14)),
                SkeletonBlock(width: 62, height: 28, radius: 14),
                SkeletonBlock(width: 62, height: 28, radius: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AudienceSkeleton extends StatelessWidget {
  const AudienceSkeleton({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 18,
    child: Center(
      child: FractionallySizedBox(
        widthFactor: .48,
        child: SkeletonBlock(height: 13),
      ),
    ),
  );
}

class SourceSkeleton extends StatelessWidget {
  const SourceSkeleton({super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      children: [
        for (final length in [
          .45,
          .57,
          .35,
          .72,
          .9,
          .44,
          .53,
          .61,
          .86,
          .58,
          .45,
          .25,
        ])
          Row(
            children: [
              const SkeletonBlock(width: 18, height: 8),
              const SizedBox(width: 20),
              Expanded(child: _Line(length, 14, 22)),
            ],
          ),
      ],
    ),
  );
}

/// Stable slot ownership: initial and append placeholders hand their key to
/// a single entity, not to whichever row later happens to occupy that index.
class SkeletonSliver extends StatefulWidget {
  const SkeletonSliver({
    super.key,
    required this.ids,
    required this.loading,
    required this.appending,
    required this.placeholder,
    required this.itemBuilder,
  }) : grouped = false;

  /// Keep the same surface during the handoff. Only the contents crossfade.
  SkeletonSliver.cards({
    super.key,
    required this.ids,
    required this.loading,
    this.appending = false,
    required CardShape shape,
    bool cover = false,
    required this.itemBuilder,
  }) : assert(shape != CardShape.feed),
       grouped = true,
       placeholder = CardSkeleton(shape, contentOnly: true, cover: cover);
  final bool grouped;
  final List<Object> ids;
  final bool loading, appending;
  final Widget placeholder;
  final IndexedWidgetBuilder itemBuilder;
  @override
  State<SkeletonSliver> createState() => _SkeletonSliverState();
}

class _SkeletonSliverState extends State<SkeletonSliver> {
  final _owned = <Object, Key>{};
  List<Key> _waiting = [];
  Object? _tail;
  // When the response has fewer rows than our opening slots, keep the
  // unused placeholders until the same handoff instead of removing them
  // in the middle of the minimum visible interval.
  List<Key> _retiring = [];

  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(SkeletonSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    final ids = widget.ids;
    final count = !widget.loading
        ? 0
        : widget.appending
        ? 1
        : ids.isEmpty
        ? 4
        : 0;
    if (count > 0 || ids.isEmpty) _retiring = [];
    if (count == 0 && _waiting.isNotEmpty) {
      final tail = _tail;
      final start = tail == null ? 0 : ids.indexOf(tail) + 1;
      if (tail == null || start > 0) {
        var slot = 0;
        for (final id in ids.skip(start)) {
          if (_owned.containsKey(id)) continue;
          _owned[id] = _waiting[slot++];
          if (slot == _waiting.length) break;
        }
        if (tail == null && slot > 0 && slot < _waiting.length) {
          _retiring = _waiting.skip(slot).toList();
        }
      }
    }
    if (_waiting.length != count) {
      _waiting = List.generate(count, (_) => UniqueKey());
      _tail = ids.lastOrNull;
    }
    final current = ids.toSet();
    _owned.removeWhere((id, _) => !current.contains(id));
    for (final id in ids) {
      _owned.putIfAbsent(id, () => ValueKey(id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final retiring = _retiring;
    final retiringCount = retiring.length;
    final keys = [
      for (final id in widget.ids) _owned[id]!,
      ..._waiting,
      ...retiring,
    ];
    final indices = {for (var i = 0; i < keys.length; i++) keys[i]: i};
    return SliverList.builder(
      itemCount: keys.length,
      findChildIndexCallback: (key) => indices[key],
      itemBuilder: (context, i) {
        final leaving = i >= keys.length - retiringCount;
        final slot = SkeletonSwap(
          key: widget.grouped ? null : keys[i],
          placeholder: widget.placeholder,
          onPresented: leaving ? () => _removeSlot(keys[i], retiring) : null,
          child: leaving
              ? const SizedBox.shrink()
              : i < widget.ids.length
              ? widget.itemBuilder(context, i)
              : null,
        );
        if (!widget.grouped) return slot;
        return _cardFrame(slot, key: keys[i]);
      },
    );
  }

  void _removeSlot(Key key, List<Key> batch) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(batch, _retiring) ||
          !_retiring.contains(key)) {
        return;
      }
      setState(() => _retiring.remove(key));
    });
  }
}
