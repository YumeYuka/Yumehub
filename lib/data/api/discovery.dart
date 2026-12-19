import 'package:flutter/foundation.dart' show compute, setEquals;
import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html;
import 'package:yumehub/data/models/github_models.dart';
import 'dashboard.dart' show repositoryPreviewUrl;
import 'github_client.dart';

typedef RepositoryBatch = ({List<RepoItem> items, String? next});
typedef DiscoveryLanguages = ({
  List<String> programming,
  Map<String, String> spoken,
});

const _fields = '''
  databaseId name owner { login avatarUrl } description primaryLanguage { name }
  stargazerCount forkCount isPrivate isFork openGraphImageUrl
''';
const _trending =
    r'''
query ExploreTrending($period: TrendingPeriod, $language: String, $spokenLanguageCode: String) {
  trendingRepositories(period: $period, language: $language, spokenLanguageCode: $spokenLanguageCode, mobileSortOrder: true) {
'''
    '$_fields } }';
const _featured =
    r'''
query ExploreAwesomeTopics($after: String, $order: RepositoryOrderField!) {
  topic(name: "awesome") {
    repositories(first: 30, after: $after, orderBy: {field: $order, direction: DESC}) {
      pageInfo { hasNextPage endCursor } nodes {
'''
    '$_fields } } } }';
const _search =
    r'''
query SearchAwesomeTopics($query: String!, $after: String) {
  search(query: $query, type: REPOSITORY, first: 30, after: $after) {
    pageInfo { hasNextPage endCursor } nodes { ... on Repository {
'''
    '$_fields } } } }';
const _languages = r'''
query ExploreFilterLanguages($spoken: Boolean!) {
  programmingLanguages(suggested: true) { name }
  spokenLanguages @include(if: $spoken) { code name }
}''';

List<RepoItem> _items(dynamic rows) {
  if (rows is! List) throw const FormatException('Missing repositories');
  return rows.whereType<Map>().map((r) {
    final owner = r['owner']?['login'] as String?;
    final name = r['name'] as String?;
    if (owner == null || name == null) {
      throw const FormatException('Missing repository name');
    }
    return RepoItem(
      id: r['databaseId'] ?? 0,
      name: name,
      owner: owner,
      fullName: '$owner/$name',
      ownerAvatar: r['owner']['avatarUrl'],
      description: r['description'],
      language: r['primaryLanguage']?['name'],
      stars: r['stargazerCount'] ?? 0,
      forks: r['forkCount'] ?? 0,
      isPrivate: r['isPrivate'] == true,
      isFork: r['isFork'] == true,
      coverUrl: repositoryPreviewUrl(r['openGraphImageUrl']),
    );
  }).toList();
}

extension DiscoveryApi on GitHubClient {
  Future<RepositoryBatch> featuredRepos({
    required String query,
    required bool updated,
    String? language,
    String? after,
  }) async {
    final search = query.isNotEmpty || language != null;
    final data = await queryGraph(search ? _search : _featured, {
      'after': ?after,
      if (search)
        'query': [
          if (query.isNotEmpty) query,
          if (language != null) 'language:"$language"',
          'topic:awesome',
          updated ? 'sort:updated-desc' : 'sort:stars-desc',
        ].join(' ')
      else
        'order': updated ? 'UPDATED_AT' : 'STARGAZERS',
    });
    final page = search ? data['search'] : data['topic']?['repositories'];
    return _connection(page, after);
  }

  RepositoryBatch _connection(dynamic page, String? after) =>
      (items: _items(page?['nodes']), next: _cursor(page, after));
  String? _cursor(dynamic page, String? after) {
    final info = page?['pageInfo'];
    if (info?['hasNextPage'] is! bool) {
      throw const FormatException('Missing page info');
    }
    final next = info['hasNextPage'] == true
        ? info['endCursor'] as String?
        : null;
    if (info['hasNextPage'] == true &&
        (next == null || next.isEmpty || next == after)) {
      throw const FormatException('Invalid cursor');
    }
    return next;
  }

  Future<List<StarList>> starLists(String login) async {
    const catalog = r'''
    query UserLists($login:String!, $after:String) {
      user(login:$login) { lists(first:100,after:$after) {
        pageInfo {hasNextPage endCursor} nodes {id name slug description isPrivate items {totalCount}}
      } }
    }''';
    final lists = <String, StarList>{};
    final seen = <String>{};
    String? cursor;
    do {
      final data = await queryGraph(catalog, {
        'login': login,
        'after': ?cursor,
      });
      final page = data['user']?['lists'];
      final nodes = page?['nodes'];
      if (nodes is! List) throw const FormatException('Missing star lists');
      for (final node in nodes) {
        final group = StarList.fromGraph(node);
        lists[group.id] = group;
      }
      cursor = _cursor(page, cursor);
      if (cursor != null && (!seen.add(cursor) || seen.length >= 1000)) {
        throw const FormatException('Invalid star list pagination');
      }
    } while (cursor != null);
    return lists.values.toList();
  }

  Future<RepositoryBatch> starListItems(
    String login,
    String slug,
    String? after,
  ) async {
    const query =
        r'''
    query FetchList($login:String!, $slug:String!, $after:String) {
      list(login:$login,slug:$slug) { items(first:30,after:$after) {
        pageInfo {hasNextPage endCursor} nodes { ... on Repository {
    '''
        '$_fields } } } } }';
    final data = await queryGraph(query, {
      'login': login,
      'slug': slug,
      'after': ?after,
    });
    return _connection(data['list']?['items'], after);
  }

  /// Read every membership, including ones not visible on the first page of
  /// the list picker. The update mutation replaces the entire set.
  Future<({String id, Set<String> lists})> repositoryMemberships(
    String owner,
    String name,
  ) async {
    const query = r'''
    query RepositoryUserLists($owner:String!, $name:String!, $after:String) {
      repository(owner:$owner,name:$name) { id lists(first:100,after:$after,onlyOwnedByViewer:true) {
        pageInfo {hasNextPage endCursor} nodes {id}
      } }
    }''';
    final cursors = <String>{}, ids = <String>{};
    String? cursor, repositoryId;
    do {
      final data = await queryGraph(query, {
        'owner': owner,
        'name': name,
        'after': ?cursor,
      });
      final repository = data['repository'];
      final id = repository?['id'];
      if (id is! String ||
          id.isEmpty ||
          (repositoryId != null && id != repositoryId)) {
        throw const FormatException('Invalid repository');
      }
      repositoryId = id;
      final page = repository['lists'];
      ids.addAll(_listIds(page));
      cursor = _cursor(page, cursor);
      if (cursor != null && (!cursors.add(cursor) || cursors.length >= 1000)) {
        throw const FormatException('Invalid membership pagination');
      }
    } while (cursor != null);
    return (id: repositoryId, lists: ids);
  }

  Set<String> _listIds(dynamic connection) {
    final nodes = connection?['nodes'];
    if (nodes is! List) throw const FormatException('Missing memberships');
    return nodes.map((node) {
      final id = node?['id'];
      if (id is! String || id.isEmpty) {
        throw const FormatException('Invalid list ID');
      }
      return id;
    }).toSet();
  }

  Future<void> saveMemberships(
    String owner,
    String name,
    String id,
    Set<String> selected,
  ) async {
    const mutation = r'''
    mutation UpdateUserListsForItem($input:UpdateUserListsForItemInput!) {
      updateUserListsForItem(input:$input){item{ ... on Repository {
        id lists(first:100,onlyOwnedByViewer:true){pageInfo{hasNextPage endCursor} nodes{id}}
      } }}
    }''';
    final desired = Set<String>.of(selected);
    final data = await queryGraph(mutation, {
      'input': {
        'itemId': id,
        'listIds': desired.toList()..sort(),
        'suggestedListIds': <String>[],
      },
    });
    final item = data['updateUserListsForItem']?['item'];
    if (item?['id'] != id) throw const FormatException('Unexpected repository');
    final lists = item['lists'];
    final confirmed = _cursor(lists, null) == null
        ? (id: id, lists: _listIds(lists))
        : await repositoryMemberships(owner, name);
    if (confirmed.id != id || !setEquals(confirmed.lists, desired)) {
      throw const FormatException('Membership change not confirmed');
    }
  }

  Future<StarList> createStarList(String name) async {
    if (name.trim().isEmpty) throw ArgumentError('Missing list name');
    const mutation = r'''
    mutation CreateNewList($input:CreateUserListInput!) {
      createUserList(input:$input){list {id name slug description isPrivate items {totalCount}}}
    }''';
    final data = await queryGraph(mutation, {
      'input': {'name': name.trim(), 'description': '', 'isPrivate': false},
    });
    return StarList.fromGraph(data['createUserList']?['list']);
  }

  Future<List<RepoItem>> trendingRepos({
    required String period,
    String? language,
    String? spoken,
  }) async {
    try {
      final data = await queryGraph(_trending, {
        'period': period.toUpperCase(),
        'language': ?language,
        'spokenLanguageCode': ?spoken,
      });
      return _items(data['trendingRepositories']);
    } on FormatException {
      // Mobile discovery fields are not present in every public GraphQL schema.
      // Use GitHub's actual public ranking, not a search for newly created repos.
      return compute(
        parseTrending,
        await _publicRanking(period, language, spoken),
      );
    }
  }

  Future<DiscoveryLanguages> discoveryLanguages({required bool spoken}) async {
    try {
      final data = await queryGraph(_languages, {'spoken': spoken});
      final programming = data['programmingLanguages'];
      final languages = data['spokenLanguages'];
      if (programming is! List || (spoken && languages is! List)) {
        throw const FormatException('Missing languages');
      }
      return (
        programming: <String>{
          for (final item in programming) item['name'] as String,
        }.toList()..sort(),
        spoken: <String, String>{
          if (spoken)
            for (final item in languages) item['code']: item['name'],
        },
      );
    } on FormatException {
      return compute(_parseLanguages, (
        await _publicRanking('daily', null, null),
        spoken,
      ));
    }
  }
}

// Separate, unauthenticated client: never send the API authorization to www.
Future<String> _publicRanking(
  String period,
  String? language,
  String? spoken,
) async {
  final client = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 25),
    ),
  );
  try {
    final url = Uri(
      scheme: 'https',
      host: 'github.com',
      pathSegments: [
        'trending',
        if (language != null) language.toLowerCase().replaceAll(' ', '-'),
      ],
      queryParameters: {'since': period, 'spoken_language_code': ?spoken},
    );
    return (await client.getUri<String>(
          url,
          options: Options(responseType: ResponseType.plain),
        )).data ??
        '';
  } finally {
    client.close();
  }
}

List<RepoItem> parseTrending(String source) {
  final doc = html.parse(source);
  final items = <RepoItem>[];
  for (final row in doc.querySelectorAll('article.Box-row')) {
    final name = row.querySelector('h2 a')?.attributes['href'];
    if (name == null || !RegExp(r'^/[\w.-]+/[\w.-]+$').hasMatch(name)) continue;
    int count(String part) =>
        int.tryParse(
          row
                  .querySelector('a[href="$name/$part"]')
                  ?.text
                  .replaceAll(RegExp(r'[^0-9]'), '') ??
              '',
        ) ??
        0;
    items.add(
      RepoItem.fromJson({
        'full_name': name.substring(1),
        'description': row.querySelector('p')?.text.trim(),
        'language': row
            .querySelector('[itemprop="programmingLanguage"]')
            ?.text
            .trim(),
        'stargazers_count': count('stargazers'),
        'forks_count': count('forks'),
      }),
    );
  }
  if (items.isEmpty && doc.querySelector('.blankslate') == null) {
    throw const FormatException('Unavailable ranking');
  }
  return items;
}

DiscoveryLanguages _parseLanguages((String, bool) args) =>
    parseRankingLanguages(args.$1, spoken: args.$2);

DiscoveryLanguages parseRankingLanguages(
  String source, {
  required bool spoken,
}) {
  final programming = <String>{}, languages = <String, String>{};
  for (final link in html.parse(source).querySelectorAll('a[href]')) {
    final uri = Uri.tryParse(link.attributes['href']!);
    if (uri == null ||
        !uri.path.startsWith('/trending') ||
        uri.path == '/trending/developers') {
      continue;
    }
    final label = link.text.trim();
    if (label.isEmpty) continue;
    final code = uri.queryParameters['spoken_language_code'];
    if (spoken && code != null && code.isNotEmpty) languages[code] = label;
    if (uri.pathSegments.length == 2 &&
        uri.pathSegments.first == 'trending' &&
        uri.pathSegments.last.isNotEmpty) {
      programming.add(label);
    }
  }
  if (programming.isEmpty) throw const FormatException('Unavailable languages');
  return (programming: programming.toList()..sort(), spoken: languages);
}

class StarList {
  const StarList(
    this.id,
    this.name,
    this.slug,
    this.description,
    this.count,
    this.isPrivate,
  );
  final String id, name, slug, description;
  final int count;
  final bool isPrivate;
  factory StarList.fromGraph(dynamic node) {
    String requiredField(String key) {
      final value = node?[key];
      if (value is! String || value.isEmpty) {
        throw const FormatException('Invalid star list');
      }
      return value;
    }

    return StarList(
      requiredField('id'),
      requiredField('name'),
      requiredField('slug'),
      node['description'] ?? '',
      node['items']?['totalCount'] ?? 0,
      node['isPrivate'] == true,
    );
  }
}
