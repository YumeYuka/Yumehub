import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:yumehub/core/state/app_state.dart';
import 'empty_scene.dart';
import 'grouped_list.dart';
import 'moe_scaffold.dart';
import 'moe_search_toolbar.dart';

/// Owns only the search, focus and viewport. The caller owns the draft and
/// commits it on confirmation, never on a search change or dismissal.
class MoeSelectionSheet extends ConsumerStatefulWidget {
  const MoeSelectionSheet({
    super.key,
    required this.title,
    required this.onSave,
    required this.sections,
    this.saveLabel,
    this.closeLabel,
  });
  final String title;
  final String? saveLabel, closeLabel;
  final VoidCallback? onSave;
  final List<Widget> Function(String term) sections;
  @override
  ConsumerState<MoeSelectionSheet> createState() => _MoeSelectionSheetState();
}

class _MoeSelectionSheetState extends ConsumerState<MoeSelectionSheet> {
  final input = TextEditingController();
  final scroll = ScrollController();
  bool searching = false, expanded = false;
  String query = '';

  void change(String value) {
    if (scroll.hasClients) scroll.jumpTo(0);
    setState(() => query = value.trim().toLowerCase());
  }

  void closeSearch() {
    FocusScope.of(context).unfocus();
    input.clear();
    searching = false;
    change('');
  }

  @override
  void dispose() {
    scroll.dispose();
    input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(appPreferencesProvider).strings;
    final items = widget.sections(query);
    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(
        bottom: math.max(media.viewInsets.bottom, media.padding.bottom),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = constraints.maxHeight;
          final full = expanded || height < 480;
          return AnimatedContainer(
            duration: media.disableAnimations || media.viewInsets.bottom > 0
                ? Duration.zero
                : const Duration(milliseconds: 500),
            curve: const MoeSheetCurve(),
            height: full ? height : height * .56,
            child: Column(
              children: [
                MoeSheetHeader(
                  widget.title,
                  onSave: widget.onSave,
                  saveLabel: widget.saveLabel,
                  closeLabel: widget.closeLabel,
                  onSearch: searching
                      ? null
                      : () => setState(() {
                          searching = expanded = true;
                        }),
                ),
                Expanded(
                  child: Stack(
                    children: [
                      CustomScrollView(
                        controller: scroll,
                        slivers: [
                          const SliverToBoxAdapter(child: SizedBox(height: 12)),
                          if (items.isEmpty)
                            SliverToBoxAdapter(
                              child: SceneMessage(
                                EmptyScene.search,
                                s.isZh ? '没有匹配的筛选项' : 'No matching filters',
                              ),
                            ),
                          for (final item in items)
                            SliverPadding(
                              padding: const EdgeInsets.only(bottom: 12),
                              sliver: item is MoeLazyChoices
                                  ? item
                                  : SliverToBoxAdapter(child: item),
                            ),
                          if (searching)
                            const SliverToBoxAdapter(
                              child: SizedBox(height: 80),
                            ),
                        ],
                      ),
                      if (searching)
                        Positioned(
                          left: 20,
                          right: 20,
                          bottom: 12,
                          child: MoeSearchToolbar(
                            input: input,
                            placeholder: s.search,
                            closeLabel: s.close,
                            onChanged: change,
                            onClose: closeSearch,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class MoeChoiceRow extends StatelessWidget {
  const MoeChoiceRow(
    this.title, {
    super.key,
    required this.selected,
    required this.onTap,
  });
  final String title;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    child: YumehubListRow(
      title: title,
      showChevron: false,
      onTap: onTap,
      trailing: selected ? const Icon(LucideIcons.check, size: 20) : null,
    ),
  );
}

/// GitHub exposes hundreds of languages. Keep the grouped silhouette without
/// building or measuring the whole catalogue on every change of the draft.
class MoeLazyChoices extends StatelessWidget {
  const MoeLazyChoices({
    super.key,
    required this.title,
    required this.count,
    required this.builder,
  });
  final String title;
  final int count;
  final Widget Function(int) builder;
  @override
  Widget build(BuildContext context) => SliverList.builder(
    itemCount: count,
    itemBuilder: (_, i) => YumehubGroupedSection(
      header: i == 0 ? title : null,
      roundTop: i == 0,
      roundBottom: i == count - 1,
      dividerIndent: 20,
      children: [builder(i)],
    ),
  );
}
