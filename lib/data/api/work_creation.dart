import 'github_client.dart';
import 'package:yumehub/data/models/github_models.dart';

typedef WorkChoices = Map<String, String>;
typedef AssigneePage = ({WorkChoices users, String? next});
WorkChoices _choices(dynamic value, String property) => {
  for (final row in value?['nodes'] as List? ?? const [])
    if (row?['id'] is String && row?[property] is String)
      row['id'] as String: row[property] as String,
};

class IssueOptions {
  IssueOptions.fromGraph(Map<String, dynamic> repo)
    : id = repo['id'],
      labels = _choices(repo['labels'], 'name'),
      milestones = _choices(repo['milestones'], 'title'),
      types = _choices(repo['issueTypes'], 'name'),
      templates = {
        for (final template in repo['issueTemplates'] as List? ?? const [])
          if (template?['name'] is String)
            template['name'] as String: (
              title: template['title'] as String? ?? '',
              body: template['body'] as String? ?? '',
              type: template['type']?['id'] as String?,
              labels: _choices(template['labels'], 'name'),
              users: _choices(template['assignees'], 'login'),
            ),
      } {
    for (final t in templates.values) {
      labels.addAll(t.labels);
    }
  }
  final String id;
  final WorkChoices labels, milestones, types;
  final Map<
    String,
    ({
      String title,
      String body,
      String? type,
      WorkChoices labels,
      WorkChoices users,
    })
  >
  templates;
}

extension WorkCreation on GitHubClient {
  Future<IssueOptions> issueOptions(String owner, String repo) async {
    final data = await queryGraph(
      r'''query IssueCreationOptions($owner:String!,$repo:String!){
      repository(owner:$owner,name:$repo){id labels(first:100){nodes{id name}} milestones(first:100,states:[OPEN,CLOSED]){nodes{id title}}
        issueTypes(first:50){nodes{id name}} issueTemplates{name title body type{id} labels(first:30){nodes{id name}} assignees(first:30){nodes{id login}}}
      }}''',
      {'owner': owner, 'repo': repo},
    );
    return IssueOptions.fromGraph(data['repository']);
  }

  Future<AssigneePage> assignable(
    String owner,
    String repo,
    String query,
    String? after,
  ) async {
    final data = await queryGraph(
      r'''query WorkAssignees($owner:String!,$repo:String!,$query:String,$after:String){
      repository(owner:$owner,name:$repo){assignableUsers(first:50,query:$query,after:$after){nodes{id login} pageInfo{hasNextPage endCursor}}}
    }''',
      {'owner': owner, 'repo': repo, 'query': query, 'after': after},
    );
    final result = data['repository']['assignableUsers'];
    final info = result['pageInfo'];
    return (
      users: _choices(result, 'login'),
      next: info['hasNextPage'] == true ? info['endCursor'] as String : null,
    );
  }

  Future<WorkItem> createConfiguredIssue({
    required String repository,
    required String repositoryId,
    required String title,
    required String body,
    required List<String> assignees,
    required List<String> labels,
    String? milestone,
    String? template,
    String? type,
  }) async {
    final result = await queryGraph(
      r'''mutation CreateIssue($input:CreateIssueInput!){createIssue(input:$input){issue{number title}}}''',
      {
        'input': {
          'repositoryId': repositoryId,
          'title': title,
          'body': body,
          if (assignees.isNotEmpty) 'assigneeIds': assignees,
          if (labels.isNotEmpty) 'labelIds': labels,
          'milestoneId': ?milestone,
          'issueTypeId': ?type,
          'issueTemplate': ?template,
        },
      },
    );
    final row = result['createIssue']?['issue'];
    if (row?['number'] is! int) {
      throw const FormatException('Unconfirmed issue');
    }
    return WorkItem.fromJson(row, fallbackRepo: repository);
  }
}
