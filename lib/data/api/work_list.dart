import 'package:dio/dio.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'github_client.dart';

enum WorkState { all, open, closed }

enum WorkScope { all, author, assignee, mentions, review, involves }

enum WorkSort { updated, created, comments }

enum ReviewState {
  any(''),
  none('review:none'),
  required('review:required'),
  approved('review:approved'),
  changes('review:changes-requested'),
  reviewed('reviewed-by:@me'),
  notReviewed('-reviewed-by:@me'),
  team('review-requested:@me'),
  personal('user-review-requested:@me');

  const ReviewState(this.qualifier);
  final String qualifier;
}

/// The filter sheet operates on a copy. Nothing reaches the list until Apply.
class WorkFilter {
  WorkFilter({
    this.state = WorkState.all,
    this.scope = WorkScope.all,
    this.sort = WorkSort.updated,
    this.review = ReviewState.any,
    this.draft = false,
    this.unassigned = false,
    this.unlabeled = false,
    this.label,
    this.milestone,
    this.issueType,
  });
  WorkState state;
  WorkScope scope;
  WorkSort sort;
  ReviewState review;
  bool draft, unassigned, unlabeled;
  String? label, milestone, issueType;
  WorkFilter copy() => WorkFilter(
    state: state,
    scope: scope,
    sort: sort,
    review: review,
    draft: draft,
    unassigned: unassigned,
    unlabeled: unlabeled,
    label: label,
    milestone: milestone,
    issueType: issueType,
  );
  bool get constrained =>
      scope != WorkScope.all ||
      review != ReviewState.any ||
      draft ||
      unassigned ||
      unlabeled ||
      label != null ||
      milestone != null ||
      issueType != null;
  String query({
    required String? repository,
    required String? login,
    required String search,
    required bool pull,
  }) {
    String quote(String text) =>
        '"${text.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
    final who = switch (scope) {
      WorkScope.all => repository == null ? 'involves' : null,
      WorkScope.review => 'review-requested',
      _ => scope.name,
    };
    if (who != null && (login == null || login.isEmpty)) {
      throw const FormatException('Sign in required');
    }
    return [
      if (repository != null) 'repo:$repository',
      pull ? 'is:pr' : 'is:issue',
      if (search.trim().isNotEmpty) 'in:title,body ${quote(search.trim())}',
      if (state != WorkState.all) 'is:${state.name}',
      if (who != null) '$who:$login',
      if (pull && draft) 'is:draft',
      if (label != null)
        'label:${quote(label!)}'
      else if (unlabeled)
        'no:label',
      if (unassigned && scope != WorkScope.assignee) 'no:assignee',
      if (milestone != null) 'milestone:${quote(milestone!)}',
      if (!pull && issueType != null) 'type:${quote(issueType!)}',
      if (pull && review != ReviewState.any) review.qualifier,
      'sort:${sort.name}-desc',
    ].join(' ');
  }
}

typedef WorkOptions = ({
  List<String> labels,
  List<String> milestones,
  List<String> types,
});
typedef WorkPage = ({List<WorkItem> items, String? next});

extension WorkListApi on GitHubClient {
  Future<WorkOptions> filterOptions(String owner, String repo) async {
    if (authenticated) {
      try {
        final data = await queryGraph(
          r'''query WorkFilterOptions($owner:String!,$repo:String!){
          repository(owner:$owner,name:$repo){labels(first:100){nodes{name}} milestones(first:100,states:[OPEN,CLOSED]){nodes{title}} issueTypes(first:50){nodes{name}}}
        }''',
          {'owner': owner, 'repo': repo},
        );
        final repository = data['repository'] as Map;
        List<String> names(String field, String key) => [
          for (final row in repository[field]?['nodes'] as List? ?? const [])
            if (row?[key] is String) row[key] as String,
        ];
        return (
          labels: names('labels', 'name'),
          milestones: names('milestones', 'title'),
          types: names('issueTypes', 'name'),
        );
      } on DioException catch (e) {
        if (e.response == null) rethrow;
      } on FormatException {
        /* REST fallback */
      }
    }
    final data = await Future.wait([
      workOptions(owner, repo, labels: true),
      workOptions(owner, repo, labels: false),
    ]);
    return (labels: data.first, milestones: data.last, types: const <String>[]);
  }

  Future<WorkPage> workPage({
    required String? repository,
    required String? login,
    required bool pull,
    required WorkFilter filter,
    required String search,
    String? cursor,
  }) async {
    final q = filter.query(
      repository: repository,
      login: login,
      search: search,
      pull: pull,
    );
    if (authenticated && !(cursor?.startsWith('rest:') ?? false)) {
      try {
        final direct =
            repository != null &&
            !filter.constrained &&
            search.isEmpty &&
            filter.sort != WorkSort.comments;
        final field = pull ? 'pullRequests' : 'issues';
        final kind = pull ? 'PullRequest' : 'Issue';
        final states = [
          if (filter.state != WorkState.closed) 'OPEN',
          if (filter.state != WorkState.open) ...['CLOSED', if (pull) 'MERGED'],
        ];
        final order = filter.sort == WorkSort.created
            ? 'CREATED_AT'
            : 'UPDATED_AT';
        final fields =
            '''__typename number title state createdAt updatedAt author { login avatarUrl }
          repository { nameWithOwner } participants(first:3) { totalCount nodes { avatarUrl } }
          ${pull ? 'merged isDraft totalCommentsCount' : 'stateReason comments { totalCount } subIssuesSummary { total completed }'}''';
        const pageInfo = 'pageInfo { hasNextPage endCursor }';
        final data = await queryGraph(
          direct
              ? '''
          query WorkRows(\$owner:String!,\$repo:String!,\$after:String){repository(owner:\$owner,name:\$repo){
            $field(first:30,after:\$after,states:[${states.join(',')}],orderBy:{field:$order,direction:DESC}){$pageInfo nodes{$fields}}
          }}'''
              : '''query WorkSearch(\$query:String!,\$after:String){search(query:\$query,type:ISSUE,first:30,after:\$after){
            $pageInfo nodes{... on $kind {$fields}}
          }}''',
          {
            'after': cursor,
            if (direct) ...{
              'owner': repository.split('/').first,
              'repo': repository.split('/').last,
            } else
              'query': q,
          },
        );
        final connection = direct
            ? (data['repository']?[field])
            : data['search'];
        if (connection?['nodes'] is! List) {
          throw const FormatException('Work list unavailable');
        }
        final info = connection['pageInfo'];
        final next = info?['hasNextPage'] == true
            ? info['endCursor'] as String?
            : null;
        if (next != null && next == cursor) {
          throw const FormatException('Repeated page');
        }
        return (
          items: [
            for (final node in connection['nodes'] as List)
              if (node?['__typename'] == kind) WorkItem.fromGraph(node),
          ],
          next: next,
        );
      } on DioException catch (e) {
        if (cursor != null || e.response == null) rethrow;
      } on FormatException {
        if (cursor != null) rethrow;
      }
    }
    // Search keeps issues and PRs separate, unlike the REST repository issues endpoint.
    final page = cursor == null ? 1 : int.parse(cursor.substring(5));
    final rows = await searchIssues(q, page: page);
    return (
      items: rows,
      next: rows.length == 25 && page < 40 ? 'rest:${page + 1}' : null,
    );
  }
}
