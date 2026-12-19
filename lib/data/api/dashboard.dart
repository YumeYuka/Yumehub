import 'package:dio/dio.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import 'package:yumehub/data/models/github_models.dart';
import 'dashboard_query.dart';
import 'github_client.dart';

typedef DashboardPage = ({List<DashboardEvent> items, String? cursor});

// Match the spaces inserted by Jsoup's body().text() between block elements.
// Preserve inline adjacency (e.g. "<b>v</b>1") and decode entities only once.
String _releaseText(String value) {
  const blocks = {
    'address',
    'article',
    'aside',
    'blockquote',
    'br',
    'dd',
    'div',
    'dl',
    'dt',
    'figcaption',
    'figure',
    'footer',
    'h1',
    'h2',
    'h3',
    'h4',
    'h5',
    'h6',
    'header',
    'hr',
    'li',
    'main',
    'ol',
    'p',
    'pre',
    'section',
    'summary',
    'table',
    'td',
    'th',
    'tr',
    'ul',
  };
  final text = StringBuffer();
  void visit(dom.Node node) {
    if (node is dom.Text) {
      text.write(node.data);
      return;
    }
    final tag = node is dom.Element ? node.localName : null;
    if (tag == 'script' || tag == 'style' || tag == 'template') return;
    final block = blocks.contains(tag);
    if (block) text.write(' ');
    node.nodes.forEach(visit);
    if (block) text.write(' ');
  }

  visit(html.parseFragment(value));
  return text.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

String? repositoryPreviewUrl(String? value) {
  if (value == null) return null;
  final url = Uri.tryParse(value);
  const hosts = {
    'opengraph.githubassets.com',
    'repository-images.githubusercontent.com',
    'opengraph-images.githubusercontent.com',
  };
  if (url == null ||
      url.scheme != 'https' ||
      url.port != 443 ||
      url.userInfo.isNotEmpty ||
      !hosts.contains(url.host)) {
    return null;
  }
  return url.toString();
}

class DashboardEvent {
  const DashboardEvent(
    this.event, {
    this.cover,
    this.title,
    this.description,
    this.avatar,
    this.number,
    this.selected,
    this.language,
    this.stars,
    this.contributors,
    this.repositories,
    this.followers,
    this.target,
  });
  final FeedEventItem event;
  final String? cover, title, description, avatar, language, target;
  final int? number, stars, contributors, repositories, followers;
  final bool? selected;
  String get group => switch (event.type) {
    'WatchEvent' => 'Stars',
    'ReleaseEvent' => 'Releases',
    'FollowEvent' => 'Follows',
    'RepositoryRecommendationEvent' ||
    'FollowRecommendationEvent' => 'Suggestions',
    'DiscussionEvent' || 'PullRequestEvent' || 'IssuesEvent' => 'Announcements',
    _ => 'Repositories',
  };
  static DashboardEvent? fromGraph(Map<String, dynamic> node) {
    const types = {
      'CreatedDiscussionFeedItem': 'DiscussionEvent',
      'CreatedRepositoryFeedItem': 'CreateEvent',
      'FollowRecommendationFeedItem': 'FollowRecommendationEvent',
      'FollowedUserFeedItem': 'FollowEvent',
      'ForkedRepositoryFeedItem': 'ForkEvent',
      'MergedPullRequestFeedItem': 'PullRequestEvent',
      'PublishedReleaseFeedItem': 'ReleaseEvent',
      'RepositoryRecommendationFeedItem': 'RepositoryRecommendationEvent',
      'StarredRepositoryFeedItem': 'WatchEvent',
    };
    final type = types[node['__typename']];
    final id = node['identifier'];
    if (type == null || id is! String || id.isEmpty) return null;
    final actor = node['actor'] ?? node['follower'];
    final work = node['pullRequest'] ?? node['discussion'];
    final user = node['followee'];
    final release = node['release'];
    final repo =
        node['repository'] ?? work?['repository'] ?? release?['repository'];
    if (user?['login'] == null &&
        (repo?['name'] == null || repo?['owner']?['login'] == null)) {
      return null;
    }
    final summary = release?['shortDescriptionHTML'];
    final name = release?['name'] as String?;
    final recommended =
        type == 'RepositoryRecommendationEvent' ||
        type == 'FollowRecommendationEvent';
    return DashboardEvent(
      FeedEventItem(
        id: id,
        type: type,
        actorLogin: actor?['login'] ?? '',
        actorAvatar: recommended
            ? 'https://github.com/github.png'
            : actor?['avatarUrl'],
        repoName: repo == null
            ? ''
            : '${repo['owner']['login']}/${repo['name']}',
        createdAt: DateTime.tryParse(node['createdAt'] ?? ''),
        actionText: type,
      ),
      title:
          (name?.trim().isNotEmpty == true ? name : null) ??
          release?['tagName'] ??
          work?['title'] ??
          user?['name'],
      description: summary is String
          ? _releaseText(summary)
          : work?['bodyText'] ??
                repo?['description'] ??
                user?['bio'] ??
                user?['description'],
      avatar: user?['avatarUrl'] ?? repo?['owner']?['avatarUrl'],
      target: user?['login'],
      cover: repositoryPreviewUrl(release?['repository']?['openGraphImageUrl']),
      selected: user?['viewerIsFollowing'] ?? repo?['viewerHasStarred'],
      number: work?['number'],
      language: repo?['primaryLanguage']?['name'],
      stars: repo?['stargazerCount'],
      contributors: repo?['contributorsCount'],
      followers: user?['followers']?['totalCount'],
      repositories: user?['repositories']?['totalCount'],
    );
  }
}

extension DashboardRequests on GitHubClient {
  Future<DashboardPage> dashboard(String login, {String? cursor}) async {
    if (cursor?.startsWith('rest:') != true) {
      try {
        final root = await queryGraph(dashboardQuery, {
          'first': 25,
          'after': cursor,
        });
        final connection = root['viewer']?['dashboard']?['feed']?['items'];
        if (connection?['nodes'] is! List) {
          throw const FormatException('Dashboard not supported');
        }
        final items = <String, DashboardEvent>{};
        for (final node
            in (connection['nodes'] as List)
                .whereType<Map<String, dynamic>>()) {
          for (final raw in [
            node,
            ...?node['relatedItems'] as List?,
          ].whereType<Map<String, dynamic>>()) {
            final item = DashboardEvent.fromGraph(raw);
            if (item != null) items[item.event.id] = item;
          }
        }
        final page = connection['pageInfo'];
        return (
          items: items.values.toList(),
          cursor: page?['hasNextPage'] == true
              ? page['endCursor'] as String?
              : null,
        );
      } on DioException catch (e) {
        if (cursor != null || e.response == null) rethrow;
      } on FormatException {
        if (cursor != null) rethrow;
      }
    }
    final page = cursor == null ? 1 : int.parse(cursor.substring(5));
    final items = await getReceivedEvents(login, page: page);
    return (
      items: items.map(DashboardEvent.new).toList(),
      cursor: items.length == 30 ? 'rest:${page + 1}' : null,
    );
  }
}
