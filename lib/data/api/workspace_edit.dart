import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'github_client.dart';

String blobId(String text) {
  final bytes = utf8.encode(text);
  return sha1.convert([
    ...ascii.encode('blob ${bytes.length}\u0000'),
    ...bytes,
  ]).toString();
}

class WorkspaceConflict implements Exception {
  const WorkspaceConflict();
}

class WorkspaceSessionChanged implements Exception {
  const WorkspaceSessionChanged();
}

class EditTarget {
  const EditTarget({
    required this.owner,
    required this.repo,
    required this.branch,
    required this.path,
    required this.originalBlob,
  });
  final String owner, repo, branch, path, originalBlob;
  String draftKey(String login) =>
      'source-draft-${sha256.convert(utf8.encode(jsonEncode([login, owner, repo, branch, path])))}';
}

extension WorkspaceEdits on GitHubClient {
  Future<String> commitEdit(
    EditTarget target, {
    required String branch,
    required String text,
    required String title,
    required String body,
    required bool Function() active,
  }) async {
    encodeRepoPath(target.path);
    if (title.trim().isEmpty ||
        title.contains(RegExp(r'[\r\n]')) ||
        branch.trim().isEmpty ||
        text.contains('\u0000')) {
      throw const FormatException();
    }
    final bytes = utf8.encode(text);
    if (bytes.length > 4 * 1024 * 1024) {
      throw const UnsupportedSource(oversized: true);
    }
    if (!active()) throw const WorkspaceSessionChanged();
    final data = await queryGraph(
      r'''
      query WorkspaceEditBase($owner:String!,$repo:String!,$ref:String!,$path:String!) {
        repository(owner:$owner,name:$repo) { ref(qualifiedName:$ref) {
          target { ... on Commit { oid file(path:$path) { oid type } } }
        } }
      }''',
      {
        'owner': target.owner,
        'repo': target.repo,
        'ref': 'refs/heads/$branch',
        'path': target.path,
      },
    );
    if (!active()) throw const WorkspaceSessionChanged();
    final base = data['repository']?['ref']?['target'];
    final file = base?['file'];
    if (file?['oid'] != target.originalBlob ||
        file?['type'] != 'blob' ||
        base?['oid'] is! String) {
      throw const WorkspaceConflict();
    }
    // GitHub checks the branch head again atomically when applying the mutation.
    final result = await queryGraph(
      r'''
      mutation CreateCommitOnBranch($input:CreateCommitOnBranchInput!, $path:String!) {
        createCommitOnBranch(input:$input) { commit { oid file(path:$path) { oid } } }
      }''',
      {
        'path': target.path,
        'input': {
          'branch': {
            'repositoryNameWithOwner': '${target.owner}/${target.repo}',
            'branchName': branch,
          },
          'expectedHeadOid': base['oid'],
          'message': {
            'headline': title.trim(),
            if (body.trim().isNotEmpty) 'body': body.trim(),
          },
          'fileChanges': {
            'additions': [
              {'path': target.path, 'contents': base64Encode(bytes)},
            ],
          },
        },
      },
    );
    final commit = result['createCommitOnBranch']?['commit'];
    if (commit?['file']?['oid'] != blobId(text) || commit?['oid'] is! String) {
      throw const FormatException('Unconfirmed edit');
    }
    return commit['oid'] as String;
  }
}
