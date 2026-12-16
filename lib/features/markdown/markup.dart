import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:markdown/markdown.dart' as md;

/// GFM and safe presentational HTML share one widget tree. Code fences remain
/// escaped text; there is no browser, JavaScript, iframe or HTML event handler.
List<md.Node> parseMarkup(String source, bool dark) {
  final body = md.markdownToHtml(
    source.replaceFirst(RegExp('^\uFEFF'), ''),
    extensionSet: md.ExtensionSet.gitHubWeb,
  );
  final root = html.parseFragment(body);
  md.Node? convert(dom.Node node, int depth) {
    if (depth > 64) return null;
    if (node is dom.Text) return md.Text(node.data);
    if (node is! dom.Element) return null;
    final tag = node.localName!;
    if (const {
      'script',
      'noscript',
      'style',
      'iframe',
      'object',
      'embed',
      'link',
      'audio',
      'video',
      'source',
      'form',
      'template',
      'svg',
    }.contains(tag)) {
      return null;
    }
    if (tag == 'picture') {
      final image = node.querySelector('img');
      if (image == null) return null;
      for (final candidate in node.querySelectorAll('source[srcset]')) {
        final media = candidate.attributes['media'] ?? '';
        if (media.isNotEmpty && !media.contains(dark ? 'dark' : 'light')) {
          continue;
        }
        final choice = candidate.attributes['srcset']!
            .trim()
            .split(RegExp(r'\s+'))
            .first;
        if (choice.isNotEmpty) {
          image.attributes['src'] = choice;
          break;
        }
      }
      return convert(image, depth + 1);
    }
    final children = node.nodes
        .map((e) => convert(e, depth + 1))
        .whereType<md.Node>()
        .toList();
    final attributes = {
      for (final attr in const [
        'class',
        'name',
        'open',
        'href',
        'src',
        'alt',
        'align',
        'width',
        'height',
        'checked',
        'type',
        'start',
      ])
        if (node.attributes.containsKey(attr)) attr: node.attributes[attr]!,
    };
    if (tag == 'a') {
      // GitHub often wraps an entire centered heading around a linked logo.
      // Keep the image as media, not an underlined inline text placeholder.
      md.Element? imageOnly(List<md.Node> nodes) {
        final content = nodes
            .where((n) => n is md.Element || n.textContent.trim().isNotEmpty)
            .toList();
        if (content.length != 1 || content.first is! md.Element) return null;
        final child = content.first as md.Element;
        if (child.tag == 'img') return child;
        if (!const {
          'h1',
          'h2',
          'h3',
          'p',
          'div',
          'span',
          'center',
          'strong',
        }.contains(child.tag)) {
          return null;
        }
        final image = imageOnly(child.children ?? []);
        if (image != null && child.attributes['align'] != null) {
          image.attributes['align'] = child.attributes['align']!;
        }
        return image;
      }

      final image = imageOnly(children);
      if (image != null) {
        image.attributes['href'] = attributes['href'] ?? '';
        return image;
      }
    }
    return md.Element(
      switch (tag) {
        'b' => 'strong',
        'i' => 'em',
        's' => 'del',
        _ => tag,
      },
      children,
      attributes,
    );
  }

  return root.nodes
      .map((n) => convert(n, 0))
      .whereType<md.Node>()
      .where((n) => n is! md.Text || n.text.trim().isNotEmpty)
      .toList();
}

Uri? markdownUri(String value, Uri? base, {bool image = false}) {
  if (value.isEmpty) return null;
  final uri = Uri.tryParse(value.trim());
  if (uri == null) return null;
  final resolved = uri.hasScheme ? uri : base?.resolveUri(uri);
  if (resolved == null || resolved.userInfo.isNotEmpty) return null;
  if (!image && resolved.scheme == 'mailto') return resolved;
  if (resolved.host.isEmpty || !['https', 'http'].contains(resolved.scheme)) {
    return null;
  }
  if (image &&
      resolved.host == 'github.com' &&
      resolved.pathSegments.length >= 5 &&
      ['blob', 'raw'].contains(resolved.pathSegments[2])) {
    final path = resolved.pathSegments.toList()..removeAt(2);
    return Uri(
      scheme: 'https',
      host: 'raw.githubusercontent.com',
      pathSegments: path,
    );
  }
  return resolved;
}

/// Only shorten unlabelled links inside GitHub issue / pull conversations.
String? workReference(Uri uri, Uri base, String label) {
  final path = uri.pathSegments, source = base.pathSegments;
  if (uri.scheme != 'https' ||
      uri.host != 'github.com' ||
      uri.hasPort ||
      uri.hasQuery ||
      uri.hasFragment ||
      uri.toString() != label ||
      base.host != 'github.com' ||
      source.length != 4 ||
      path.length != 4 ||
      !['pull', 'issues'].contains(source[2]) ||
      !['pull', 'issues'].contains(path[2]) ||
      int.tryParse(path.last) == null) {
    return null;
  }
  final repo = '${path.first}/${path[1]}';
  return '${repo == '${source.first}/${source[1]}' ? '' : repo}#${path.last}';
}
