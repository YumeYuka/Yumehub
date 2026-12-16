import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';
import 'package:yumehub/core/theme/yumehub_theme.dart';
import 'package:yumehub/features/markdown/markdown_image.dart';
import 'package:yumehub/features/markdown/markup.dart';

class YumehubMarkdownView extends StatefulWidget {
  const YumehubMarkdownView({
    super.key,
    required this.data,
    this.baseUri,
    this.onLinkTap,
    this.anchors,
    this.offlineImages,
    this.imageDark,
    this.selectable = true,
  });
  final String data;
  final MarkdownAnchors? anchors;
  final Map<Uri, File>? offlineImages;
  final bool? imageDark;
  final Uri? baseUri;
  final ValueChanged<String>? onLinkTap;
  final bool selectable;
  @override
  State<YumehubMarkdownView> createState() => _MarkdownState();
}

class _MarkdownState extends State<YumehubMarkdownView> {
  late List<md.Node> nodes;
  bool? dark;
  @override
  void didUpdateWidget(YumehubMarkdownView old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data || old.imageDark != widget.imageDark) {
      dark = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.data.trim().isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (dark != isDark) {
      nodes = parseMarkup(widget.data, widget.imageDark ?? isDark);
      dark = isDark;
    }
    widget.anchors?.reset();
    final body = _flow(nodes, TextAlign.start);
    return widget.selectable ? SelectionArea(child: body) : body;
  }

  Color get accent => Theme.of(context).colorScheme.primary;
  Color get raised => YumehubColors.raisedBackground(dark!);
  TextStyle get style => TextStyle(
    fontSize: 15,
    height: 1.5,
    color: Theme.of(context).colorScheme.onSurface,
  );
  static const blocks = {
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'div',
    'section',
    'article',
    'center',
    'p',
    'pre',
    'blockquote',
    'ol',
    'ul',
    'hr',
    'details',
    'table',
  };
  static final space = RegExp(r'[ \t\n\r]+');
  static final equation = RegExp(
    r'(?<![\\$])\$(?![\s$])([^$\n]*?[^\s$])\$(?![\d$])',
  );
  Widget _flow(List<md.Node> children, TextAlign align) {
    final items = <Widget>[];
    final run = <md.Node>[];
    void flush() {
      while (run.isNotEmpty &&
          run.last is md.Text &&
          run.last.textContent.trim().isEmpty) {
        run.removeLast();
      }
      if (run.isEmpty) return;
      final onlyImages = run.every(
        (n) => n is md.Text
            ? n.text.trim().isEmpty
            : n is md.Element && n.tag == 'img',
      );
      final body = onlyImages
          ? Wrap(
              spacing: 4,
              runSpacing: 6,
              alignment: switch (align) {
                TextAlign.center => WrapAlignment.center,
                TextAlign.right => WrapAlignment.end,
                _ => WrapAlignment.start,
              },
              children: run.whereType<md.Element>().map(_image).toList(),
            )
          : _text(run, style, align);
      items.add(
        Padding(padding: const EdgeInsets.only(bottom: 8), child: body),
      );
      run.clear();
    }

    for (final n in children) {
      if (n is md.Element && blocks.contains(n.tag)) {
        flush();
        final a = switch (n.tag == 'center'
            ? 'center'
            : n.attributes['align']) {
          'center' => TextAlign.center,
          'right' => TextAlign.right,
          'left' => TextAlign.left,
          _ => align,
        };
        items.add(_block(n, a));
      } else if (n is md.Element &&
          n.tag == 'br' &&
          run.whereType<md.Element>().any((e) => e.tag == 'img')) {
        flush();
      } else if (run.isNotEmpty || n is! md.Text || n.text.trim().isNotEmpty) {
        run.add(n);
      }
    }
    flush();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: items,
    );
  }

  Widget _block(md.Element node, TextAlign align) {
    final children = node.children ?? <md.Node>[];
    final elements = children.whereType<md.Element>();
    switch (node.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        final level = int.parse(node.tag[1]);
        return Padding(
          key: widget.anchors?.register(node.textContent),
          padding: EdgeInsets.only(top: level <= 2 ? 12 : 8, bottom: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _text(
                children,
                style.copyWith(
                  fontSize: const [
                    22.0,
                    19.0,
                    17.0,
                    15.5,
                    14.5,
                    14.0,
                  ][level - 1],
                  fontWeight: FontWeight.w700,
                ),
                align,
              ),
              if (level <= 2)
                Divider(height: 9, color: YumehubColors.separator(dark!)),
            ],
          ),
        );
      case 'p':
        final text = node.textContent.trim();
        if (text.length > 4 && text.startsWith(r'$$') && text.endsWith(r'$$')) {
          return _math(text.substring(2, text.length - 2));
        }
        return _flow(children, align);
      case 'pre':
        final code = node.textContent.trimRight();
        if (elements.firstOrNull?.attributes['class'] == 'language-math') {
          return _math(code);
        }
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: raised,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    code,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      height: 1.45,
                    ),
                  ),
                ),
              ),
              IconButton(
                iconSize: 16,
                visualDensity: VisualDensity.compact,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: code));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        Localizations.localeOf(context).languageCode == 'zh'
                            ? '已复制代码'
                            : 'Code copied',
                      ),
                      duration: const Duration(seconds: 1),
                    ),
                  );
                },
                icon: const Icon(CupertinoIcons.doc_on_doc),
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
              left: BorderSide(color: accent.withValues(alpha: .5), width: 3),
            ),
          ),
          child: _flow(children, align),
        );
      case 'ol':
      case 'ul':
        final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        return Column(
          children: [
            for (final (i, li) in elements.where((e) => e.tag == 'li').indexed)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (li.children?.whereType<md.Element>().firstOrNull?.tag !=
                      'input')
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      child: Text(
                        node.tag == 'ol' ? '${i + start}.' : '•',
                        style: style.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  Expanded(child: _flow(li.children ?? [], align)),
                ],
              ),
          ],
        );
      case 'hr':
        return Divider(height: 21, color: YumehubColors.separator(dark!));
      case 'table':
        return _table(elements);
      case 'details':
        final summary = elements.where((e) => e.tag == 'summary').firstOrNull;
        return ExpansionTile(
          tilePadding: EdgeInsets.zero,
          initiallyExpanded: node.attributes.containsKey('open'),
          title: summary == null
              ? const Text('…')
              : _text(summary.children ?? [], style, align),
          children: [
            _flow(children.where((c) => c != summary).toList(), align),
          ],
        );
      default:
        return _flow(children, align);
    }
  }

  Widget _table(Iterable<md.Element> elements) {
    final rows = [
      for (final section in elements)
        for (final tr
            in section.tag == 'tr'
                ? [section]
                : (section.children ?? []).whereType<md.Element>())
          if (tr.tag == 'tr')
            (tr.children ?? []).whereType<md.Element>().toList(),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    final columns = rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    if (columns == 0) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 10),
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: YumehubColors.separator(dark!)),
        children: [
          for (final row in rows)
            TableRow(
              decoration: row.firstOrNull?.tag == 'th'
                  ? BoxDecoration(color: raised)
                  : null,
              children: [
                for (final cell in row)
                  Container(
                    constraints: const BoxConstraints(maxWidth: 320),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: _text(
                      cell.children ?? [],
                      style.copyWith(
                        fontSize: 13,
                        fontWeight: cell.tag == 'th'
                            ? FontWeight.w600
                            : FontWeight.normal,
                      ),
                      TextAlign.start,
                    ),
                  ),
                for (int i = row.length; i < columns; i++)
                  const SizedBox.shrink(),
              ],
            ),
        ],
      ),
    );
  }

  Widget _math(String source, {bool inline = false}) {
    final math = Math.tex(
      source.trim(),
      mathStyle: inline ? MathStyle.text : MathStyle.display,
      textStyle: style,
      onErrorFallback: (_) => Text(source),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(vertical: inline ? 0 : 10),
      child: math,
    );
  }

  Widget _image(md.Element n) {
    final a = n.attributes;
    final uri = markdownUri(a['src'] ?? '', widget.baseUri, image: true);
    final alt = a['alt'] ?? '';
    if (uri == null) return Text(alt);
    double? size(String key) {
      final value = double.tryParse(
        (a[key] ?? '').replaceFirst(RegExp(r'px$'), ''),
      );
      return value != null && value > 0 && value <= 4096 ? value : null;
    }

    final offline = widget.offlineImages;
    if (offline != null && !offline.containsKey(uri)) {
      return Text('◫ $alt', style: const TextStyle(fontSize: 12));
    }
    final image = MarkdownImage(
      localFile: offline?[uri],
      src: uri,
      alt: alt,
      link: markdownUri(a['href'] ?? '', widget.baseUri),
      width: size('width'),
      height: size('height'),
    );
    final w = a['width'] ?? '';
    final fraction = w.endsWith('%')
        ? double.tryParse(w.substring(0, w.length - 1))
        : null;
    return fraction != null && fraction > 0 && fraction <= 100
        ? FractionallySizedBox(widthFactor: fraction / 100, child: image)
        : image;
  }

  Widget _text(List<md.Node> run, TextStyle style, TextAlign align) =>
      Text.rich(
        TextSpan(style: style, children: _spans(run, style)),
        textAlign: align,
      );
  List<InlineSpan> _spans(List<md.Node> nodes, TextStyle s) {
    final spans = <InlineSpan>[];
    void embed(Widget w) =>
        spans.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: w));
    for (final n in nodes) {
      if (n is md.Text) {
        final text = n.text.replaceAll(space, ' ');
        int start = 0;
        for (final match in equation.allMatches(text)) {
          spans.add(
            TextSpan(text: text.substring(start, match.start), style: s),
          );
          embed(_math(match[1]!, inline: true));
          start = match.end;
        }
        spans.add(TextSpan(text: text.substring(start), style: s));
      } else if (n is md.Element) {
        final children = n.children ?? <md.Node>[];
        switch (n.tag) {
          case 'br':
            spans.add(const TextSpan(text: '\n'));
          case 'img':
            embed(_image(n));
          case 'input':
            if (n.attributes['type'] == 'checkbox') {
              embed(
                Icon(
                  n.attributes.containsKey('checked')
                      ? Icons.check_box
                      : Icons.check_box_outline_blank,
                  size: 17,
                  color: accent,
                ),
              );
            }
          case 'code':
          case 'kbd':
            spans.add(
              TextSpan(
                text: n.textContent,
                style: s.copyWith(
                  backgroundColor: raised,
                  fontFamily: 'monospace',
                  fontSize: (s.fontSize ?? 14) - 1,
                ),
              ),
            );
          case 'a':
            final uri = markdownUri(n.attributes['href'] ?? '', widget.baseUri);
            if (uri == null) {
              spans.addAll(_spans(children, s));
              break;
            }
            final short = widget.baseUri == null
                ? null
                : workReference(uri, widget.baseUri!, n.textContent);
            embed(
              GestureDetector(
                onTap: () {
                  if (widget.onLinkTap != null) {
                    widget.onLinkTap!(uri.toString());
                  } else {
                    launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                },
                child: _text(
                  short == null ? children : [md.Text(short)],
                  s.copyWith(
                    color: accent,
                    decoration: TextDecoration.underline,
                    decorationColor: accent,
                  ),
                  TextAlign.start,
                ),
              ),
            );
          default:
            spans.addAll(
              _spans(children, switch (n.tag) {
                'em' => s.copyWith(fontStyle: FontStyle.italic),
                'strong' => s.copyWith(fontWeight: FontWeight.w700),
                'del' => s.copyWith(decoration: TextDecoration.lineThrough),
                'sub' ||
                'sup' ||
                'small' => s.copyWith(fontSize: (s.fontSize ?? 14) * .8),
                _ => s,
              }),
            );
        }
      }
    }
    return spans;
  }
}

/// Keys are stable across rebuilds. Duplicate headings follow GitHub's -1, -2 suffixes.
class MarkdownAnchors {
  final _keys = <String, GlobalKey>{};
  final _used = <String>{};
  void reset() => _used.clear();
  GlobalKey register(String title) {
    final slug = title
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^\p{L}\p{N}\p{M} _-]', unicode: true), '')
        .replaceAll(' ', '-');
    var id = slug;
    for (int n = 1; !_used.add(id); n++) {
      id = '$slug-$n';
    }
    return _keys.putIfAbsent(id, () => GlobalKey());
  }

  bool reveal(String fragment) {
    String id;
    try {
      id = Uri.decodeComponent(fragment);
    } on FormatException {
      return false;
    }
    final target = _keys[id]?.currentContext;
    if (target == null) return false;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 200),
    );
    return true;
  }
}
