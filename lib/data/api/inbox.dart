import 'package:dio/dio.dart';
import 'package:yumehub/data/models/github_models.dart';
import 'github_client.dart';

enum InboxFolder { inbox, unread, done }

enum ThreadAction {
  read('Read'),
  unread('Unread'),
  done('Done'),
  undone('Undone');

  const ThreadAction(this.suffix);
  final String suffix;
}

typedef InboxPage = ({List<NotificationItem> items, String? cursor});

extension InboxRequests on GitHubClient {
  Future<InboxPage> inbox(
    InboxFolder folder, {
    String? cursor,
    String? repository,
  }) async {
    final statuses = switch (folder) {
      InboxFolder.done => ['DONE'],
      InboxFolder.unread => ['UNREAD'],
      InboxFolder.inbox => ['READ', 'UNREAD'],
    };
    if (!(cursor?.startsWith('rest:') ?? false)) {
      try {
        final data = await queryGraph(_threads, {
          'first': 50,
          'after': cursor,
          'filterBy': {'statuses': statuses},
          if (repository != null) 'query': 'repo:$repository',
        });
        final connection = data['viewer']?['notificationThreads'];
        if (connection is! Map) {
          throw const FormatException('Unavailable notifications');
        }
        final page = connection['pageInfo'];
        return (
          items: (connection['nodes'] as List)
              .whereType<Map<String, dynamic>>()
              .map(NotificationItem.fromGraph)
              .toList(),
          cursor: page['hasNextPage'] == true
              ? page['endCursor'] as String?
              : null,
        );
      } on DioException catch (e) {
        if (e.response == null ||
            cursor != null ||
            folder == InboxFolder.done) {
          rethrow;
        }
      } on FormatException {
        if (cursor != null || folder == InboxFolder.done) rethrow;
      }
    }
    final page = cursor == null ? 1 : int.parse(cursor.substring(5));
    final rows = await getNotifications(
      all: folder == InboxFolder.inbox,
      page: page,
    );
    return (
      items: rows
          .where((n) => repository == null || n.repoFullName == repository)
          .toList(),
      cursor: rows.length < 30 ? null : 'rest:${page + 1}',
    );
  }

  Future<void> updateThread(NotificationItem row, ThreadAction action) async {
    if (!row.graph) {
      if (action == ThreadAction.read) return markNotificationRead(row.id);
      throw UnsupportedError('Thread action');
    }
    final field = 'markNotificationAs${action.suffix}';
    final response = await queryGraph(
      'mutation MarkNotificationAs${action.suffix}(\$id: ID!) { $field(input:{id:\$id}) { success } }',
      {'id': row.id},
    );
    if (response[field]?['success'] != true) {
      throw StateError('Notification not updated');
    }
  }
}

const _threads = r'''
    query NotificationsQuery(
        $first: Int!, $after: String,
        $filterBy: NotificationThreadFilters, $query: String
    ) {
        viewer {
            notificationThreads(first: $first, after: $after, filterBy: $filterBy, query: $query) {
                pageInfo { hasNextPage endCursor }
                nodes {
                    id threadType title isUnread lastUpdatedAt reason url
                    summaryItemAuthor { __typename login avatarUrl }
                    summaryItemBody
                    list {
                        __typename
                        ... on Repository { name owner { login } }
                    }
                    subject {
                        __typename
                        ... on Issue {
                            url issueState: state stateReason
                            repository { name owner { login } }
                        }
                        ... on PullRequest {
                            url pullRequestState: state isDraft
                            repository { name owner { login } }
                        }
                        ... on Release { url repository { name owner { login } } }
                        ... on Discussion { url repository { name owner { login } } }
                        ... on Commit { url }
                        ... on Gist { url }
                        ... on CheckSuite { url conclusion status workflowRun { url } }
                        ... on WorkflowRun { url checkSuite { conclusion status } }
                        ... on RepositoryInvitation { permalink }
                        ... on RepositoryVulnerabilityAlert { permalink }
                        ... on RepositoryAdvisory { url }
                        ... on RepositoryDependabotAlertsThread { notificationsPermalink }
                        ... on SecurityAdvisory { notificationsPermalink }
                    }
                }
            }
        }
    }
    ''';
