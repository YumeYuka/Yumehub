import 'github_client.dart';
import '../models/github_models.dart';

class WorkEvent {
  WorkEvent(
    this.key,
    this.kind,
    this.author,
    this.time,
    this.detail, {
    this.avatar,
    this.sha,
    this.comment,
  });
  final String key, kind, author, detail;
  final DateTime? time;
  final String? avatar, sha;
  final WorkComment? comment;
  factory WorkEvent.reply(WorkComment c) => WorkEvent(
    'commented:${c.id}',
    'commented',
    c.authorLogin,
    c.createdAt,
    '',
    avatar: c.authorAvatar,
    comment: c,
  );
  static WorkEvent? decode(
    Map<String, dynamic> raw, {
    required bool commentsOnly,
  }) {
    final kind = commentsOnly ? 'commented' : raw['event'];
    if (kind == 'commented') return WorkEvent.reply(WorkComment.fromJson(raw));
    final person = raw['actor'] ?? raw['user'] ?? raw['author'];
    final author = person?['login'] ?? person?['name'] ?? 'ghost';
    final date =
        raw['created_at'] ?? raw['submitted_at'] ?? raw['author']?['date'];
    final String? sha = raw['sha'];
    final String? detail = switch (kind) {
      'labeled' || 'unlabeled' => raw['label']?['name'],
      'assigned' || 'unassigned' => raw['assignee']?['login'],
      'review_requested' || 'review_request_removed' =>
        raw['requested_reviewer']?['login'] ?? raw['requested_team']?['name'],
      'milestoned' || 'demilestoned' => raw['milestone']?['title'],
      'renamed' => raw['rename']?['to'],
      'committed' => (raw['message'] as String?)?.split('\n').first,
      'reviewed' => raw['state'] ?? 'commented',
      'cross-referenced' when raw['source']?['issue'] != null =>
        '#${raw['source']['issue']['number']} ${raw['source']['issue']['title']}',
      'closed' ||
      'reopened' ||
      'merged' ||
      'locked' ||
      'unlocked' ||
      'ready_for_review' ||
      'convert_to_draft' ||
      'head_ref_deleted' ||
      'head_ref_force_pushed' => '',
      _ => null,
    };
    if (detail == null) return null;
    return WorkEvent(
      '$kind:${raw['id'] ?? raw['node_id'] ?? sha ?? '$author:$date:$detail'}',
      kind,
      author,
      DateTime.tryParse(date ?? ''),
      detail,
      avatar: person?['avatar_url'],
      sha: sha,
      comment:
          kind == 'reviewed' &&
              raw['body'] is String &&
              raw['body'].trim().isNotEmpty
          ? WorkComment.fromJson({...raw, 'created_at': date})
          : null,
    );
  }
}

class WorkAccess {
  WorkAccess(this.node);
  final Map<String, dynamic> node;
  bool get canClose => node['viewerCanClose'] == true;
  bool get canEdit => node['viewerCanUpdate'] == true;
  bool get canSubscribe => node['viewerCanSubscribe'] == true;
  String? get subscription => node['viewerSubscription'];
  List<String> get projects => [
    for (final r in node['projectItems']?['nodes'] as List? ?? const [])
      if (r?['project']?['title'] is String) r['project']['title'],
  ];
  String? get review => node['reviewDecision'];
  String? get checks => (node['commits']?['nodes'] as List?)
      ?.firstOrNull?['commit']?['statusCheckRollup']?['state'];
  List<String> mergeMethods(WorkItem item) {
    final repo = node['repository'];
    if (!item.isPullRequest ||
        item.state != 'open' ||
        item.isDraft ||
        item.isMerged ||
        item.headSha == null ||
        item.headSha != node['headRefOid'] ||
        node['mergeable'] != 'MERGEABLE' ||
        !const ['CLEAN', 'UNSTABLE'].contains(node['mergeStateStatus']) ||
        const ['REVIEW_REQUIRED', 'CHANGES_REQUESTED'].contains(review) ||
        !const [
          'ADMIN',
          'WRITE',
          'MAINTAIN',
        ].contains(repo?['viewerPermission'])) {
      return [];
    }
    return [
      if (repo['mergeCommitAllowed'] == true) 'MERGE',
      if (repo['squashMergeAllowed'] == true) 'SQUASH',
      if (repo['rebaseMergeAllowed'] == true) 'REBASE',
    ];
  }
}

extension Collaboration on GitHubClient {
  Future<WorkAccess> workAccess(String id) async {
    final data = await queryGraph(
      r'''query WorkAccess($id:ID!) {
      node(id:$id){id
        ... on Subscribable { viewerSubscription viewerCanSubscribe }
        ... on Issue { viewerCanClose viewerCanUpdate projectItems(first:20){nodes{project{title}}} }
        ... on PullRequest { viewerCanClose viewerCanUpdate projectItems(first:20){nodes{project{title}}}
          repository { viewerPermission mergeCommitAllowed squashMergeAllowed rebaseMergeAllowed }
          headRefOid mergeable mergeStateStatus reviewDecision
          commits(last:1){nodes{commit{statusCheckRollup{state}}}}
        }
      }
    }''',
      {'id': id},
    );
    if (data['node']?['id'] != id) throw const FormatException();
    return WorkAccess(data['node']);
  }

  Future<void> subscribeWork(String id, String state) async {
    final data = await queryGraph(
      r'''mutation WorkSubscription($id:ID!, $state:SubscriptionState!){updateSubscription(input:{subscribableId:$id,state:$state}){subscribable{id viewerSubscription}}}''',
      {'id': id, 'state': state},
    );
    final result = data['updateSubscription']?['subscribable'];
    if (result?['id'] != id || result['viewerSubscription'] != state) {
      throw const FormatException();
    }
  }

  Future<void> mergeWork(WorkItem item, String method) async {
    final id = item.nodeId!;
    final data = await queryGraph(
      r'''mutation MergeWork($input:MergePullRequestInput!){ mergePullRequest(input:$input){pullRequest{id merged}} }''',
      {
        'input': {
          'pullRequestId': id,
          'mergeMethod': method,
          'expectedHeadOid': item.headSha!,
        },
      },
    );
    final result = data['mergePullRequest']?['pullRequest'];
    if (result?['id'] != id || result['merged'] != true) {
      throw const FormatException();
    }
  }
}
