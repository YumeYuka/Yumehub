import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:yumehub/data/models/github_models.dart';

class GitHubAuthConstants {
  static const clientId = String.fromEnvironment('GITHUB_CLIENT_ID');
  static const clientSecret = String.fromEnvironment('GITHUB_CLIENT_SECRET');
  static const redirectUri = 'github://com.github.android/oauth';
  static const scope =
      'user repo notifications admin:org read:discussion user:assets project workflow';
}

class GitHubClient {
  GitHubClient({String? token}) : _token = token {
    _dio = Dio(
      BaseOptions(
        baseUrl: 'https://api.github.com',
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
        headers: {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
        },
      ),
    );
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (_token != null && _token!.isNotEmpty) {
            options.headers['Authorization'] = 'Bearer $_token';
          }
          handler.next(options);
        },
      ),
    );
  }

  late final Dio _dio;
  String? _token;

  void setToken(String? token) {
    _token = token;
  }

  static Future<String> exchangeCodeForToken(String code) async {
    final dio = Dio();
    final res = await dio.post<Map<String, dynamic>>(
      'https://github.com/login/oauth/access_token',
      data: {
        'client_id': GitHubAuthConstants.clientId,
        'client_secret': GitHubAuthConstants.clientSecret,
        'code': code,
        'redirect_uri': GitHubAuthConstants.redirectUri,
      },
      options: Options(headers: {'Accept': 'application/json'}),
    );
    final token = res.data?['access_token'] as String?;
    if (token == null || token.isEmpty) {
      throw Exception(res.data?['error_description'] ?? 'OAuth token exchange failed');
    }
    return token;
  }

  Future<UserProfile> getCurrentUser() async {
    final res = await _dio.get<Map<String, dynamic>>('/user');
    return UserProfile.fromJson(res.data!);
  }

  Future<UserProfile> getUser(String login) async {
    final res = await _dio.get<Map<String, dynamic>>('/users/$login');
    return UserProfile.fromJson(res.data!);
  }

  Future<UserProfile> updateProfile({
    String? name,
    String? bio,
    String? company,
    String? location,
    String? blog,
  }) async {
    final res = await _dio.patch<Map<String, dynamic>>(
      '/user',
      data: {
        'name': ?name,
        'bio': ?bio,
        'company': ?company,
        'location': ?location,
        'blog': ?blog,
      },
    );
    return UserProfile.fromJson(res.data!);
  }

  Future<List<UserProfile>> getFollowers(String login, {int page = 1}) async {
    final res = await _dio.get<List<dynamic>>(
      '/users/$login/followers',
      queryParameters: {'page': page, 'per_page': 30},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(UserProfile.fromJson)
        .toList();
  }

  Future<List<UserProfile>> getFollowing(String login, {int page = 1}) async {
    final res = await _dio.get<List<dynamic>>(
      '/users/$login/following',
      queryParameters: {'page': page, 'per_page': 30},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(UserProfile.fromJson)
        .toList();
  }

  Future<List<FeedEventItem>> getReceivedEvents(String login, {int page = 1}) async {
    final res = await _dio.get<List<dynamic>>(
      '/users/$login/received_events',
      queryParameters: {'page': page, 'per_page': 30},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(FeedEventItem.fromJson)
        .toList();
  }

  Future<List<RepoItem>> getMyRepos({int page = 1}) async {
    final res = await _dio.get<List<dynamic>>(
      '/user/repos',
      queryParameters: {'sort': 'updated', 'page': page, 'per_page': 30},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(RepoItem.fromJson)
        .toList();
  }

  Future<List<RepoItem>> getUserRepos(String login, {int page = 1}) async {
    final res = await _dio.get<List<dynamic>>(
      '/users/$login/repos',
      queryParameters: {'sort': 'updated', 'page': page, 'per_page': 30},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(RepoItem.fromJson)
        .toList();
  }

  Future<List<RepoItem>> getStarredRepos(String? login, {int page = 1}) async {
    final path = (login == null || login.isEmpty)
        ? '/user/starred'
        : '/users/$login/starred';
    final res = await _dio.get<List<dynamic>>(
      path,
      queryParameters: {'page': page, 'per_page': 30},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(RepoItem.fromJson)
        .toList();
  }

  Future<List<NotificationItem>> getNotifications({
    bool all = false,
    bool participating = false,
    int page = 1,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/notifications',
      queryParameters: {
        'all': all,
        'participating': participating,
        'page': page,
        'per_page': 30,
      },
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(NotificationItem.fromJson)
        .toList();
  }

  Future<void> markNotificationRead(String id) async {
    await _dio.patch<void>('/notifications/threads/$id');
  }

  Future<void> markAllNotificationsRead() async {
    await _dio.put<void>('/notifications');
  }

  Future<List<RepoItem>> getTrendingRepos({
    String since = 'daily',
    String? language,
  }) async {
    final days = switch (since) {
      'weekly' => 7,
      'monthly' => 30,
      _ => 2,
    };
    final date = DateTime.now()
        .subtract(Duration(days: days))
        .toIso8601String()
        .split('T')
        .first;
    final langFilter =
        (language != null && language.isNotEmpty) ? ' language:$language' : '';
    return searchRepositories('created:>$date$langFilter', sort: 'stars');
  }

  Future<List<RepoItem>> searchRepositories(
    String query, {
    String sort = 'best-match',
    int page = 1,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/search/repositories',
      queryParameters: {
        'q': query,
        if (sort != 'best-match') 'sort': sort,
        'page': page,
        'per_page': 25,
      },
    );
    final items = res.data?['items'] as List? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(RepoItem.fromJson)
        .toList();
  }

  Future<List<UserProfile>> searchUsers(String query, {int page = 1}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/search/users',
      queryParameters: {'q': query, 'page': page, 'per_page': 25},
    );
    final items = res.data?['items'] as List? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(UserProfile.fromJson)
        .toList();
  }

  Future<List<WorkItem>> searchIssues(String query, {int page = 1}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/search/issues',
      queryParameters: {'q': query, 'page': page, 'per_page': 25},
    );
    final items = res.data?['items'] as List? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map((e) => WorkItem.fromJson(e))
        .toList();
  }

  Future<RepoItem> getRepository(String owner, String repo) async {
    final res = await _dio.get<Map<String, dynamic>>('/repos/$owner/$repo');
    var item = RepoItem.fromJson(res.data!);
    try {
      final starRes = await _dio.get<void>(
        '/user/starred/$owner/$repo',
        options: Options(validateStatus: (s) => s == 204 || s == 404),
      );
      item = item.copyWith(viewerHasStarred: starRes.statusCode == 204);
    } catch (_) {}
    return item;
  }

  Future<void> setStarred(String owner, String repo, bool star) async {
    if (star) {
      await _dio.put<void>('/user/starred/$owner/$repo');
    } else {
      await _dio.delete<void>('/user/starred/$owner/$repo');
    }
  }

  Future<RepoItem> forkRepository(String owner, String repo) async {
    final res = await _dio.post<Map<String, dynamic>>('/repos/$owner/$repo/forks');
    return RepoItem.fromJson(res.data!);
  }

  Future<String?> getReadme(String owner, String repo) async {
    try {
      final res = await _dio.get<String>(
        '/repos/$owner/$repo/readme',
        options: Options(
          headers: {'Accept': 'application/vnd.github.raw+json'},
          responseType: ResponseType.plain,
        ),
      );
      return res.data;
    } catch (_) {
      return null;
    }
  }

  Future<List<RepoContentItem>> getContents(
    String owner,
    String repo, {
    String path = '',
    String? ref,
  }) async {
    final cleanPath = path.isEmpty ? '' : '/$path';
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/contents$cleanPath',
      queryParameters: {if (ref != null && ref.isNotEmpty) 'ref': ref},
    );
    final items = res.data!
        .whereType<Map<String, dynamic>>()
        .map(RepoContentItem.fromJson)
        .toList();
    items.sort((a, b) {
      if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return items;
  }

  Future<String> getFileContent(
    String owner,
    String repo,
    String path, {
    String? ref,
  }) async {
    final res = await _dio.get<String>(
      '/repos/$owner/$repo/contents/$path',
      queryParameters: {if (ref != null && ref.isNotEmpty) 'ref': ref},
      options: Options(
        headers: {'Accept': 'application/vnd.github.raw+json'},
        responseType: ResponseType.plain,
      ),
    );
    return res.data ?? '';
  }

  Future<List<String>> getBranches(String owner, String repo) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/branches',
      queryParameters: {'per_page': 50},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map((e) => e['name'] as String? ?? '')
        .where((e) => e.isNotEmpty)
        .toList();
  }

  Future<List<CommitItem>> getCommits(
    String owner,
    String repo, {
    String? sha,
    int page = 1,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/commits',
      queryParameters: {
        if (sha != null && sha.isNotEmpty) 'sha': sha,
        'page': page,
        'per_page': 30,
      },
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(CommitItem.fromJson)
        .toList();
  }

  Future<CommitItem> getCommitDetail(String owner, String repo, String sha) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/repos/$owner/$repo/commits/$sha',
    );
    return CommitItem.fromJson(res.data!);
  }

  Future<List<ReleaseItem>> getReleases(String owner, String repo, {int page = 1}) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/releases',
      queryParameters: {'page': page, 'per_page': 20},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(ReleaseItem.fromJson)
        .toList();
  }

  Future<List<WorkflowRunItem>> getWorkflowRuns(
    String owner,
    String repo, {
    int page = 1,
  }) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/repos/$owner/$repo/actions/runs',
      queryParameters: {'page': page, 'per_page': 25},
    );
    final runs = res.data?['workflow_runs'] as List? ?? const [];
    return runs
        .whereType<Map<String, dynamic>>()
        .map(WorkflowRunItem.fromJson)
        .toList();
  }

  Future<List<FeedEventItem>> getRepoEvents(
    String owner,
    String repo, {
    int page = 1,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/events',
      queryParameters: {'page': page, 'per_page': 30},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(FeedEventItem.fromJson)
        .toList();
  }

  Future<List<UserProfile>> getContributors(String owner, String repo) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/contributors',
      queryParameters: {'per_page': 25},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(UserProfile.fromJson)
        .toList();
  }

  Future<List<WorkItem>> getRepoWorks(
    String owner,
    String repo, {
    required bool isPullRequest,
    String state = 'open',
    int page = 1,
  }) async {
    final path = isPullRequest
        ? '/repos/$owner/$repo/pulls'
        : '/repos/$owner/$repo/issues';
    final res = await _dio.get<List<dynamic>>(
      path,
      queryParameters: {'state': state, 'page': page, 'per_page': 30},
    );
    final items = res.data!
        .whereType<Map<String, dynamic>>()
        .map((e) => WorkItem.fromJson(e, fallbackRepo: '$owner/$repo'))
        .toList();
    if (!isPullRequest) {
      return items.where((e) => !e.isPullRequest).toList();
    }
    return items;
  }

  Future<WorkItem> getWorkDetail(
    String owner,
    String repo,
    int number, {
    required bool isPullRequest,
  }) async {
    final path = isPullRequest
        ? '/repos/$owner/$repo/pulls/$number'
        : '/repos/$owner/$repo/issues/$number';
    final res = await _dio.get<Map<String, dynamic>>(path);
    return WorkItem.fromJson(res.data!, fallbackRepo: '$owner/$repo');
  }

  Future<List<WorkComment>> getWorkComments(
    String owner,
    String repo,
    int number,
  ) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/issues/$number/comments',
      queryParameters: {'per_page': 50},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(WorkComment.fromJson)
        .toList();
  }

  Future<WorkComment> createComment(
    String owner,
    String repo,
    int number,
    String body,
  ) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/repos/$owner/$repo/issues/$number/comments',
      data: {'body': body},
    );
    return WorkComment.fromJson(res.data!);
  }

  Future<WorkItem> createIssue(
    String owner,
    String repo,
    String title,
    String body,
  ) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/repos/$owner/$repo/issues',
      data: {'title': title, 'body': body},
    );
    return WorkItem.fromJson(res.data!, fallbackRepo: '$owner/$repo');
  }

  Future<void> updateIssueState(
    String owner,
    String repo,
    int number,
    String state,
  ) async {
    await _dio.patch<void>(
      '/repos/$owner/$repo/issues/$number',
      data: {'state': state},
    );
  }

  Future<List<DiffFileItem>> getPullRequestFiles(
    String owner,
    String repo,
    int number,
  ) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/pulls/$number/files',
      queryParameters: {'per_page': 50},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(DiffFileItem.fromJson)
        .toList();
  }

  Future<List<CommitItem>> getPullRequestCommits(
    String owner,
    String repo,
    int number,
  ) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/pulls/$number/commits',
      queryParameters: {'per_page': 50},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(CommitItem.fromJson)
        .toList();
  }

  Future<void> mergePullRequest(String owner, String repo, int number) async {
    await _dio.put<void>('/repos/$owner/$repo/pulls/$number/merge');
  }

  Future<ContributionCalendar?> getContributionCalendar(String login) async {
    const query = r'''
      query($login: String!) {
        user(login: $login) {
          contributionsCollection {
            contributionCalendar {
              totalContributions
              weeks {
                contributionDays {
                  date
                  contributionCount
                  contributionLevel
                }
              }
            }
          }
        }
      }
    ''';
    try {
      final res = await _dio.post<Map<String, dynamic>>(
        '/graphql',
        data: {'query': query, 'variables': {'login': login}},
      );
      final cal = res.data?['data']?['user']?['contributionsCollection']
          ?['contributionCalendar'] as Map<String, dynamic>?;
      if (cal == null) return null;
      final weeksRaw = cal['weeks'] as List? ?? const [];
      final weeks = <List<ContributionDay>>[];
      for (final w in weeksRaw.whereType<Map<String, dynamic>>()) {
        final daysRaw = w['contributionDays'] as List? ?? const [];
        weeks.add(
          daysRaw.whereType<Map<String, dynamic>>().map((d) {
            final lvl = switch (d['contributionLevel'] as String? ?? 'NONE') {
              'FIRST_QUARTILE' => 1,
              'SECOND_QUARTILE' => 2,
              'THIRD_QUARTILE' => 3,
              'FOURTH_QUARTILE' => 4,
              _ => 0,
            };
            return ContributionDay(
              date: d['date'] as String? ?? '',
              count: (d['contributionCount'] as num?)?.toInt() ?? 0,
              level: lvl,
            );
          }).toList(),
        );
      }
      return ContributionCalendar(
        totalContributions: (cal['totalContributions'] as num?)?.toInt() ?? 0,
        weeks: weeks,
      );
    } catch (_) {
      return null;
    }
  }

  Future<List<DiscussionItem>> getDiscussions(String owner, String repo) async {
    const query = r'''
      query($owner: String!, $repo: String!) {
        repository(owner: $owner, name: $repo) {
          discussions(first: 25, orderBy: {field: UPDATED_AT, direction: DESC}) {
            nodes {
              number
              title
              body
              createdAt
              isAnswered
              author { login avatarUrl }
              category { name }
              comments { totalCount }
            }
          }
        }
      }
    ''';
    final res = await _dio.post<Map<String, dynamic>>(
      '/graphql',
      data: {'query': query, 'variables': {'owner': owner, 'repo': repo}},
    );
    final nodes = res.data?['data']?['repository']?['discussions']?['nodes']
            as List? ??
        const [];
    return nodes.whereType<Map<String, dynamic>>().map((n) {
      final author = n['author'] as Map<String, dynamic>?;
      final cat = n['category'] as Map<String, dynamic>?;
      final comments = n['comments'] as Map<String, dynamic>?;
      return DiscussionItem(
        number: (n['number'] as num?)?.toInt() ?? 0,
        title: n['title'] as String? ?? '',
        body: n['body'] as String? ?? '',
        authorLogin: author?['login'] as String? ?? 'ghost',
        authorAvatar: author?['avatarUrl'] as String?,
        categoryName: cat?['name'] as String? ?? '',
        createdAt: DateTime.tryParse(n['createdAt'] as String? ?? ''),
        commentsCount: (comments?['totalCount'] as num?)?.toInt() ?? 0,
        isAnswered: n['isAnswered'] as bool? ?? false,
      );
    }).toList();
  }

  static String encodeJson(Object obj) => jsonEncode(obj);
}
