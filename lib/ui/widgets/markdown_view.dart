import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';

class YumehubMarkdownView extends StatelessWidget {
  const YumehubMarkdownView({
    super.key,
    required this.data,
    this.onLinkTap,
    this.selectable = true,
  });

  final String data;
  final void Function(String url)? onLinkTap;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    if (data.trim().isEmpty) return const SizedBox.shrink();
    final doc = md.Document(
      extensionSet: md.ExtensionSet.gitHubFlavored,
      encodeHtml: false,
    );
    final nodes = doc.parseLines(data.replaceAll('\r\n', '\n').split('\n'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final node in nodes) _buildBlock(context, node),
      ],
    );
  }

  Widget _buildBlock(BuildContext context, md.Node node) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (node is md.Text) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: _inlineText(context, [node]),
      );
    }
    if (node is! md.Element) return const SizedBox.shrink();

    switch (node.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final level = int.parse(node.tag.substring(1));
        final sizes = {1: 22.0, 2: 19.0, 3: 17.0, 4: 15.5, 5: 14.5, 6: 14.0};
        return Padding(
          padding: EdgeInsets.only(top: level <= 2 ? 12 : 8, bottom: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _inlineText(
                context,
                node.children ?? const [],
                baseStyle: TextStyle(
                  fontSize: sizes[level] ?? 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (level <= 2) ...[
                const SizedBox(height: 4),
                Divider(height: 0.5, color: YumehubColors.separator(isDark)),
              ],
            ],
          ),
        );
      case 'p':
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: _buildParagraph(context, node.children ?? const []),
        );
      case 'pre':
        final codeText = node.textContent.trimRight();
        return Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: YumehubColors.raisedBackground(isDark),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Stack(
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 12, 36, 12),
                child: SelectableText(
                  codeText,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    height: 1.45,
                  ),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: IconButton(
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: codeText));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('已复制代码'),
                        duration: Duration(seconds: 1),
                      ),
                    );
                  },
                  icon: const Icon(CupertinoIcons.doc_on_doc),
                ),
              ),
            ],
          ),
        );
      case 'blockquote':
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 2),
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(
                color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5),
                width: 3,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final child in node.children ?? const [])
                _buildBlock(context, child),
            ],
          ),
        );
      case 'ul':
      case 'ol':
        final items = (node.children ?? const []).whereType<md.Element>().toList();
        return Padding(
          padding: const EdgeInsets.only(bottom: 8, left: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < items.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 22,
                        child: Text(
                          node.tag == 'ol' ? '${i + 1}.' : '•',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: YumehubColors.secondaryText(isDark),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final c in items[i].children ?? const [])
                              if (c is md.Element &&
                                  (c.tag == 'ul' || c.tag == 'ol' || c.tag == 'p'))
                                _buildBlock(context, c)
                              else
                                _inlineText(context, [c]),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      case 'hr':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Divider(height: 1, color: YumehubColors.separator(isDark)),
        );
      case 'table':
        return _buildTable(context, node, isDark);
      default:
        if (node.children != null && node.children!.isNotEmpty) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: _inlineText(context, node.children!),
          );
        }
        return const SizedBox.shrink();
    }
  }

  Widget _buildParagraph(BuildContext context, List<md.Node> children) {
    if (children.length == 1 &&
        children.first is md.Element &&
        (children.first as md.Element).tag == 'img') {
      final img = children.first as md.Element;
      final src = img.attributes['src'] ?? '';
      if (src.isNotEmpty) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: CachedNetworkImage(
            imageUrl: src,
            fit: BoxFit.contain,
            errorWidget: (_, _, _) => Text(img.attributes['alt'] ?? src),
          ),
        );
      }
    }
    return _inlineText(context, children);
  }

  Widget _buildTable(BuildContext context, md.Element table, bool isDark) {
    final rows = <List<md.Element>>[];
    for (final section in (table.children ?? const []).whereType<md.Element>()) {
      for (final tr in (section.children ?? const []).whereType<md.Element>()) {
        if (tr.tag == 'tr') {
          rows.add((tr.children ?? const []).whereType<md.Element>().toList());
        }
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 10),
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: YumehubColors.separator(isDark)),
        children: [
          for (var r = 0; r < rows.length; r++)
            TableRow(
              decoration: r == 0
                  ? BoxDecoration(color: YumehubColors.raisedBackground(isDark))
                  : null,
              children: [
                for (final cell in rows[r])
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: _inlineText(
                      context,
                      cell.children ?? const [],
                      baseStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: r == 0 ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _inlineText(
    BuildContext context,
    List<md.Node> nodes, {
    TextStyle? baseStyle,
  }) {
    final style = baseStyle ??
        TextStyle(
          fontSize: 14.5,
          height: 1.5,
          color: Theme.of(context).colorScheme.onSurface,
        );
    final spans = _buildSpans(context, nodes, style);
    if (selectable) {
      return SelectableText.rich(TextSpan(children: spans, style: style));
    }
    return Text.rich(TextSpan(children: spans, style: style));
  }

  List<InlineSpan> _buildSpans(
    BuildContext context,
    List<md.Node> nodes,
    TextStyle style,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = Theme.of(context).colorScheme.primary;
    final spans = <InlineSpan>[];

    for (final n in nodes) {
      if (n is md.Text) {
        spans.add(TextSpan(text: n.text, style: style));
      } else if (n is md.Element) {
        switch (n.tag) {
          case 'strong':
            spans.addAll(_buildSpans(
              context,
              n.children ?? const [],
              style.copyWith(fontWeight: FontWeight.w700),
            ));
            break;
          case 'em':
            spans.addAll(_buildSpans(
              context,
              n.children ?? const [],
              style.copyWith(fontStyle: FontStyle.italic),
            ));
            break;
          case 'del':
            spans.addAll(_buildSpans(
              context,
              n.children ?? const [],
              style.copyWith(decoration: TextDecoration.lineThrough),
            ));
            break;
          case 'code':
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: YumehubColors.raisedBackground(isDark),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    n.textContent,
                    style: style.copyWith(
                      fontFamily: 'monospace',
                      fontSize: (style.fontSize ?? 14) - 1.5,
                    ),
                  ),
                ),
              ),
            );
            break;
          case 'a':
            final href = n.attributes['href'] ?? '';
            spans.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: GestureDetector(
                  onTap: () {
                    if (href.isEmpty) return;
                    if (onLinkTap != null) {
                      onLinkTap!(href);
                    } else {
                      launchUrl(
                        Uri.parse(href),
                        mode: LaunchMode.externalApplication,
                      );
                    }
                  },
                  child: Text(
                    n.textContent,
                    style: style.copyWith(
                      color: accent,
                      decoration: TextDecoration.underline,
                      decorationColor: accent,
                    ),
                  ),
                ),
              ),
            );
            break;
          case 'br':
            spans.add(const TextSpan(text: '\n'));
            break;
          default:
            spans.addAll(_buildSpans(context, n.children ?? const [], style));
        }
      }
    }
    return spans;
  }
}
