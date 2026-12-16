bool isMarkdownPath(String path) => RegExp(
  r'\.(?:md|markdown|mdown|mkd|mkdn|mdwn)$',
  caseSensitive: false,
).hasMatch(path);
bool isCommitId(String ref) =>
    RegExp(r'^[0-9a-f]{40}$', caseSensitive: false).hasMatch(ref);

Uri blobUri(String owner, String repo, String ref, String path) => Uri(
  scheme: 'https',
  host: 'github.com',
  pathSegments: [owner, repo, 'blob', ...ref.split('/'), ...path.split('/')],
);

String? markdownTarget(Uri url, String owner, String repo, String ref) {
  if (!['https', 'http'].contains(url.scheme) ||
      url.host != 'github.com' ||
      url.userInfo.isNotEmpty ||
      url.hasPort) {
    return null;
  }
  final parts = url.pathSegments;
  if (parts.length < 5 ||
      parts[0].toLowerCase() != owner.toLowerCase() ||
      parts[1].toLowerCase() != repo.toLowerCase() ||
      parts[2] != 'blob') {
    return null;
  }
  final tail = parts.skip(3).join('/');
  if (!tail.startsWith('$ref/')) return null;
  final path = tail.substring(ref.length + 1);
  if (!isMarkdownPath(path) ||
      path
          .split('/')
          .any(
            (v) => v.isEmpty || v == '.' || v == '..' || v.contains('\u0000'),
          )) {
    return null;
  }
  return path;
}
