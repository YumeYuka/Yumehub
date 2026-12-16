import 'dart:typed_data';
import 'public_calendar.dart';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:yumehub/data/models/github_models.dart';

class GitHubAuthConstants {
  static const clientId = String.fromEnvironment('GITHUB_CLIENT_ID');
  static const clientSecret = String.fromEnvironment('GITHUB_CLIENT_SECRET');
  static bool get oauthConfigured =>
      clientId.isNotEmpty && clientSecret.isNotEmpty;
  static const redirectUri = 'github://com.github.android/oauth';
  static const scope =
      'user repo notifications admin:org read:discussion user:assets project workflow';
}

class GitHubClient {
  GitHubClient({String? token}) : _token = token {
    _dio = Dio(
      BaseOptions(
        baseUrl: 'https://api.github.com',
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 30),
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'Yumehub-Flutter',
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

  static Future<String> exchangeCodeForToken(
    String code, {
    required String verifier,
  }) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        followRedirects: false,
      ),
    );
    try {
      final res = await dio.post<Map<String, dynamic>>(
        'https://github.com/login/oauth/access_token',
        data: {
          'client_id': GitHubAuthConstants.clientId,
          'client_secret': GitHubAuthConstants.clientSecret,
          'code': code,
          'code_verifier': verifier,
          'redirect_uri': GitHubAuthConstants.redirectUri,
        },
        options: Options(headers: {'Accept': 'application/json'}),
      );
      final token = res.data?['access_token'] as String?;
      if (token == null || token.isEmpty) {
        throw Exception(
          res.data?['error_description'] ?? 'OAuth token exchange failed',
        );
      }
      return token;
    } finally {
      dio.close();
    }
  }

  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    final result = await _dio.post<Map<String, dynamic>>(
      '/graphql',
      data: {'query': query, 'variables': variables},
    );
    final data = result.data?['data'];
    if (data is! Map<String, dynamic> ||
        data.values.every((value) => value == null)) {
      throw const FormatException('GitHub GraphQL');
    }
    return data;
  }

  Future<List<UserProfile>> getOrganizations(
    String? login, {
    int page = 1,
  }) async {
    final response = await _dio.get<List<dynamic>>(
      login == null ? '/user/orgs' : '/users/$login/orgs',
      queryParameters: {'page': page, 'per_page': 30},
    );
    return response.data!
        .whereType<Map<String, dynamic>>()
        .map(UserProfile.fromJson)
        .toList();
  }

  Future<List<Map<String, dynamic>>> viewerProjects() async {
    final data = await queryGraph(
      'query { viewer { projectsV2(first:50) { nodes { title url shortDescription closed number } } } }',
    );
    return (data['viewer']['projectsV2']['nodes'] as List)
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<List<Map<String, dynamic>>> viewerDiscussions(String login) async {
    final data = await queryGraph(
      r'''query($q:String!){search(type:DISCUSSION,query:$q,first:40){ nodes { ... on Discussion { title number body createdAt isAnswered author { login avatarUrl } comments { totalCount } repository {nameWithOwner} category{name} } } }}''',
      {'q': 'involves:$login sort:updated-desc'},
    );
    return (data['search']['nodes'] as List)
        .whereType<Map<String, dynamic>>()
        .toList();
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
    String? email,
    String? twitter,
    bool? hireable,
  }) async {
    final res = await _dio.patch<Map<String, dynamic>>(
      '/user',
      data: {
        'name': ?name,
        'bio': ?bio,
        'company': ?company,
        'location': ?location,
        'blog': ?blog,
        'email': ?email,
        'twitter_username': ?twitter,
        'hireable': ?hireable,
      },
    );
    return UserProfile.fromJson(res.data!);
  }

  Future<List<String>> socialLinks() async {
    final response = await _dio.get<List<dynamic>>('/user/social_accounts');
    return response.data!.map((e) => e['url']).whereType<String>().toList();
  }

  Future<void> changeSocialLink(String url, {required bool add}) async {
    await _dio.request<dynamic>(
      '/user/social_accounts',
      options: Options(method: add ? 'POST' : 'DELETE'),
      data: {
        'account_urls': [url],
      },
    );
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

  Future<List<FeedEventItem>> getReceivedEvents(
    String login, {
    int page = 1,
  }) async {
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
    final langFilter = (language != null && language.isNotEmpty)
        ? ' language:$language'
        : '';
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

  Future<List<CodeHit>> searchCode(String query, {int page = 1}) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/search/code',
      queryParameters: {'q': query, 'page': page, 'per_page': 25},
      options: Options(
        headers: {'Accept': 'application/vnd.github.text-match+json'},
      ),
    );
    return (res.data?['items'] as List? ?? [])
        .whereType<Map<String, dynamic>>()
        .map(CodeHit.fromJson)
        .toList();
  }

  Future<RepoItem> getRepository(String owner, String repo) async {
    final res = await _dio.get<Map<String, dynamic>>('/repos/$owner/$repo');
    var item = RepoItem.fromJson(res.data!);
    if (_token == null || _token!.isEmpty) return item;
    try {
      final starRes = await _dio.get<void>(
        '/user/starred/$owner/$repo',
        options: Options(validateStatus: (s) => s == 204 || s == 404),
      );
      item = item.copyWith(viewerHasStarred: starRes.statusCode == 204);
    } catch (_) {}
    return item;
  }

  Future<Map<String, int>> repositoryCounts(String owner, String repo) async {
    if (_token?.isNotEmpty == true) {
      try {
        final data = await queryGraph(
          r'''query RepositoryHome($owner:String!, $name:String!){
          repository(owner:$owner,name:$name){issues(states:OPEN){totalCount} pullRequests(states:OPEN){totalCount} discussions{totalCount} releases{totalCount} watchers{totalCount}}
        }''',
          {'owner': owner, 'name': repo},
        );
        final node = data['repository'] as Map;
        return {
          for (final e in node.entries)
            if (e.value is Map && e.value['totalCount'] is int)
              e.key as String: e.value['totalCount'] as int,
        };
      } on Exception {
        /* A restricted token may still read REST counts. */
      }
    }
    // REST open_issues_count combines issues and pull requests. Request only
    // one record per collection and use the last-page link when available.
    final counts = <String, int>{};
    await Future.wait(
      ['pulls', 'releases'].map((path) async {
        try {
          final response = await _dio.get<List<dynamic>>(
            '/repos/$owner/$repo/$path',
            queryParameters: {
              'per_page': 1,
              if (path == 'pulls') 'state': 'open',
            },
          );
          final count = repositoryPageCount(
            response.headers.value('link'),
            response.data?.length ?? 0,
          );
          if (count != null) {
            counts[path == 'pulls' ? 'pullRequests' : path] = count;
          }
        } on DioException {
          /* Counts are optional, not a reason to hide the repository. */
        }
      }),
    );
    return counts;
  }

  Future<List<UserProfile>> repositoryPeople(
    String owner,
    String repo, {
    required bool watchers,
    int page = 1,
  }) async {
    final result = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/${watchers ? "subscribers" : "contributors"}',
      queryParameters: {'per_page': 30, 'page': page},
    );
    return result.data!
        .whereType<Map<String, dynamic>>()
        .map(UserProfile.fromJson)
        .toList();
  }

  Future<String> repositoryLicense(String owner, String repo) async {
    final result = await _dio.get<String>(
      '/repos/$owner/$repo/license',
      options: Options(
        headers: {'Accept': 'application/vnd.github.raw+json'},
        responseType: ResponseType.plain,
      ),
    );
    return result.data ?? '';
  }

  Future<void> setFollowing(String login, bool follow) async {
    final path = '/user/following/$login';
    if (follow) {
      await _dio.put<void>(path);
    } else {
      await _dio.delete<void>(path);
    }
  }

  Future<void> setStarred(String owner, String repo, bool star) async {
    if (star) {
      await _dio.put<void>('/user/starred/$owner/$repo');
    } else {
      await _dio.delete<void>('/user/starred/$owner/$repo');
    }
  }

  Future<RepoItem> forkRepository(String owner, String repo) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/repos/$owner/$repo/forks',
    );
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
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<List<RepoContentItem>> getContents(
    String owner,
    String repo, {
    String path = '',
    String? ref,
  }) async {
    final cleanPath = path.isEmpty ? '' : '/${encodeRepoPath(path)}';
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
    final res = await _dio.get<ResponseBody>(
      '/repos/$owner/$repo/contents/${encodeRepoPath(path)}',
      queryParameters: {if (ref != null && ref.isNotEmpty) 'ref': ref},
      options: Options(
        headers: {'Accept': 'application/vnd.github.raw+json'},
        responseType: ResponseType.stream,
      ),
    );
    return readSource(res.data!.stream);
  }

  bool get authenticated => _token?.isNotEmpty == true;

  Future<List<String>> getBranches(
    String owner,
    String repo, {
    int page = 1,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/branches',
      queryParameters: {'per_page': 50, 'page': page},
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
    String? path,
    int perPage = 30,
    int page = 1,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/commits',
      queryParameters: {
        if (sha != null && sha.isNotEmpty) 'sha': sha,
        'page': page,
        'per_page': perPage,
        if (path != null && path.isNotEmpty) 'path': path,
      },
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(CommitItem.fromJson)
        .toList();
  }

  Future<CommitItem> getCommitDetail(
    String owner,
    String repo,
    String sha,
  ) async {
    final res = await _dio.get<Map<String, dynamic>>(
      '/repos/$owner/$repo/commits/$sha',
    );
    return CommitItem.fromJson(res.data!);
  }

  Future<List<ReleaseItem>> getReleases(
    String owner,
    String repo, {
    int page = 1,
  }) async {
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

  Future<List<String>> workOptions(
    String owner,
    String repo, {
    required bool labels,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/${labels ? 'labels' : 'milestones'}',
      queryParameters: {'per_page': 100, if (!labels) 'state': 'all'},
    );
    return res.data!
        .whereType<Map>()
        .map((item) => item[labels ? 'name' : 'title'])
        .whereType<String>()
        .toList();
  }

  Future<WorkItem> createPull(
    String owner,
    String repo, {
    required String title,
    required String body,
    required String head,
    required String base,
    required bool draft,
  }) async {
    final res = await _dio.post<Map<String, dynamic>>(
      '/repos/$owner/$repo/pulls',
      data: {
        'title': title,
        'body': body,
        'head': head,
        'base': base,
        'draft': draft,
      },
    );
    return WorkItem.fromJson(res.data!, fallbackRepo: '$owner/$repo');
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

  Future<List<Map<String, dynamic>>> workActivity(
    String owner,
    String repo,
    int number, {
    required int page,
    required bool commentsOnly,
  }) async {
    final response = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/issues/$number/${commentsOnly ? 'comments' : 'timeline'}',
      queryParameters: {'per_page': 50, 'page': page},
    );
    return response.data!.whereType<Map<String, dynamic>>().toList();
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
    int number, {
    int page = 1,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/pulls/$number/files',
      queryParameters: {'per_page': 50, 'page': page},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(DiffFileItem.fromJson)
        .toList();
  }

  Future<List<CommitItem>> getPullRequestCommits(
    String owner,
    String repo,
    int number, {
    int page = 1,
  }) async {
    final res = await _dio.get<List<dynamic>>(
      '/repos/$owner/$repo/pulls/$number/commits',
      queryParameters: {'per_page': 50, 'page': page},
    );
    return res.data!
        .whereType<Map<String, dynamic>>()
        .map(CommitItem.fromJson)
        .toList();
  }

  Future<ContributionCalendar?> getContributionCalendar(
    String login, {
    int? year,
  }) async {
    const query = r'''
      query($login: String!, $from: DateTime, $to: DateTime) {
        user(login: $login) {
          contributionsCollection(from:$from,to:$to) {
            contributionYears totalCommitContributions totalIssueContributions
            totalPullRequestContributions totalPullRequestReviewContributions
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
      final result = await queryGraph(query, {
        'login': login,
        if (year != null) ...{
          'from': '$year-01-01T00:00:00Z',
          'to': '$year-12-31T23:59:59Z',
        },
      });
      final collection = result['user']?['contributionsCollection'];
      final cal = collection?['contributionCalendar'];
      if (cal == null) throw const FormatException('No calendar');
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
        years: (collection['contributionYears'] as List? ?? const [])
            .whereType<int>()
            .toList(),
        commits: collection['totalCommitContributions'] ?? 0,
        issues: collection['totalIssueContributions'] ?? 0,
        pulls: collection['totalPullRequestContributions'] ?? 0,
        reviews: collection['totalPullRequestReviewContributions'] ?? 0,
      );
    } on DioException catch (e) {
      if (![401, 403].contains(e.response?.statusCode)) return null;
      return publicCalendar(login, year);
    } on FormatException {
      return publicCalendar(login, year);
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
      data: {
        'query': query,
        'variables': {'owner': owner, 'repo': repo},
      },
    );
    final nodes =
        res.data?['data']?['repository']?['discussions']?['nodes'] as List? ??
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

int? repositoryPageCount(String? links, int length) {
  if (links == null || links.isEmpty) return length;
  final match = RegExp(r'<([^>]+)>;\s*rel="last"').firstMatch(links);
  if (match == null) return null;
  return int.tryParse(Uri.tryParse(match[1]!)?.queryParameters['page'] ?? '');
}

String encodeRepoPath(String path) {
  final parts = path.split('/');
  if (parts.any(
    (part) =>
        part.isEmpty || part == '.' || part == '..' || part.contains('\u0000'),
  )) {
    throw ArgumentError('Invalid repository path');
  }
  return parts.map(Uri.encodeComponent).join('/');
}

class UnsupportedSource implements Exception {
  const UnsupportedSource({this.oversized = false});
  final bool oversized;
}

/// Don't turn a binary or incomplete response into editable text.
Future<String> readSource(
  Stream<List<int>> stream, {
  int limit = 4 * 1024 * 1024,
}) async {
  final bytes = BytesBuilder(copy: false);
  await for (final block in stream) {
    if (bytes.length + block.length > limit) {
      throw const UnsupportedSource(oversized: true);
    }
    if (block.contains(0)) throw const UnsupportedSource();
    bytes.add(block);
  }
  final raw = bytes.takeBytes();
  try {
    final text = utf8.decode(raw);
    // Dart strips the UTF-8 BOM. Preserve it for faithful file copies and blob IDs.
    return raw.length >= 3 && raw[0] == 0xef && raw[1] == 0xbb && raw[2] == 0xbf
        ? '\ufeff$text'
        : text;
  } on FormatException {
    throw const UnsupportedSource();
  }
}
