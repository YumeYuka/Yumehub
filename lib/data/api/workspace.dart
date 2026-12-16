import 'package:yumehub/data/models/github_models.dart';
import 'github_client.dart';

typedef BranchResults = ({List<String> names, String? next});

extension WorkspaceApi on GitHubClient {
  Future<BranchResults> branchPage(
    String owner,
    String repo,
    String query,
    String? cursor,
  ) async {
    if (authenticated && !(cursor?.startsWith('rest:') ?? false)) {
      try {
        final data = await queryGraph(
          r'''
          query WorkspaceBranches($owner:String!, $repo:String!, $query:String!, $after:String) {
            repository(owner:$owner, name:$repo) {
              refs(refPrefix:"refs/heads/",query:$query,first:50,after:$after) {
                nodes { name } pageInfo { hasNextPage endCursor }
              }
            }
          }''',
          {'owner': owner, 'repo': repo, 'query': query, 'after': cursor},
        );
        final refs = data['repository']['refs'];
        final info = refs['pageInfo'];
        return (
          names: [
            for (final node in refs['nodes'] as List) node['name'] as String,
          ],
          next: info['hasNextPage'] == true
              ? info['endCursor'] as String
              : null,
        );
      } catch (_) {
        if (cursor != null) rethrow;
      }
    }
    // Anonymous REST has no branch search. Only fetch another page on demand.
    final page = cursor == null ? 1 : int.parse(cursor.substring(5));
    final names = await getBranches(owner, repo, page: page);
    return (
      names: names
          .where((name) => name.toLowerCase().contains(query.toLowerCase()))
          .toList(),
      next: names.length == 50 ? 'rest:${page + 1}' : null,
    );
  }
}

class LineOrigin {
  const LineOrigin(this.start, this.end, this.commit, this.parent);
  final int start, end;
  final CommitItem commit;
  final String? parent;
}

class FileBlame {
  FileBlame._(this.ranges);
  final List<LineOrigin> ranges;
  factory FileBlame.parse(Map<String, dynamic> data, String revision) {
    final target = data['repository']['object'];
    if (target['oid'] != revision) {
      throw const FormatException('Revision mismatch');
    }
    final ranges = <LineOrigin>[];
    int previous = 0;
    for (final range in target['blame']['ranges'] as List) {
      final start = range['startingLine'] as int,
          end = range['endingLine'] as int;
      if (start <= previous || end < start) {
        throw const FormatException('Invalid blame ranges');
      }
      previous = end;
      final c = range['commit'];
      final author = c['author'];
      final parents = c['parents']?['nodes'] as List?;
      final commit = CommitItem(
        sha: c['oid'] as String,
        message: c['messageHeadline'] as String? ?? '',
        authorName: author?['name'] as String? ?? '',
        authorLogin: author?['user']?['login'] as String?,
        authorAvatar: author?['avatarUrl'] as String?,
        date: DateTime.tryParse(c['committedDate'] as String? ?? ''),
      );
      ranges.add(
        LineOrigin(start, end, commit, parents?.firstOrNull?['oid'] as String?),
      );
    }
    return FileBlame._(ranges);
  }
  LineOrigin? at(int line) {
    int low = 0, high = ranges.length - 1;
    while (low <= high) {
      final mid = (low + high) ~/ 2, range = ranges[mid];
      if (line < range.start) {
        high = mid - 1;
      } else if (line > range.end) {
        low = mid + 1;
      } else {
        return range;
      }
    }
    return null;
  }
}

extension BlameApi on GitHubClient {
  Future<FileBlame> fileBlame(
    String owner,
    String repo,
    String revision,
    String path,
  ) async {
    final data = await queryGraph(
      r'''
      query WorkspaceBlame($owner:String!, $repo:String!, $revision:String!, $path:String!) {
        repository(owner:$owner, name:$repo) {
          object(expression:$revision) { ... on Commit {
            oid blame(path:$path) { ranges {
              startingLine endingLine
              commit { oid messageHeadline committedDate author { name avatarUrl user { login } }
                       parents(first:1) { nodes { oid } } }
            } }
          } }
        }
      }''',
      {'owner': owner, 'repo': repo, 'revision': revision, 'path': path},
    );
    return FileBlame.parse(data, revision);
  }
}
