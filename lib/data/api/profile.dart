import 'package:dio/dio.dart';
import 'github_client.dart';

class ProfileDetails {
  const ProfileDetails({
    this.repos,
    this.stars,
    this.organizations,
    this.following,
    this.status,
    this.links = const [],
  });
  final int? repos, stars, organizations;
  final bool? following;
  final Map<String, dynamic>? status;
  final List<String> links;
}

extension ProfileRequests on GitHubClient {
  Future<String?> profileReadme(
    String login, {
    required bool organization,
  }) async {
    if (!organization) return getReadme(login, login);
    try {
      return await getFileContent(login, '.github', 'profile/README.md');
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<ProfileDetails> profileDetails(String login) async {
    final data = await queryGraph(
      r'''query Profile($login:String!) {
   user(login:$login) {
    repositories(ownerAffiliations:[OWNER]) {totalCount} starredRepositories {totalCount} organizations {totalCount} viewerIsFollowing
    status {emoji message indicatesLimitedAvailability expiresAt organization {id login}}
    socialAccounts(first:4) {nodes {url}}
   }
  }''',
      {'login': login},
    );
    final u = data['user'];
    return ProfileDetails(
      repos: u?['repositories']?['totalCount'],
      stars: u?['starredRepositories']?['totalCount'],
      organizations: u?['organizations']?['totalCount'],
      following: u?['viewerIsFollowing'],
      status: u?['status'],
      links: (u?['socialAccounts']?['nodes'] as List? ?? [])
          .map((e) => e?['url'])
          .whereType<String>()
          .toList(),
    );
  }

  Future<Map<String, dynamic>?> changeStatus({
    String? message,
    String? emoji,
    bool busy = false,
    DateTime? expires,
    String? organization,
  }) async {
    final data = await queryGraph(
      r'''mutation Status($input: ChangeUserStatusInput!) {changeUserStatus(input:$input){status{emoji message indicatesLimitedAvailability expiresAt organization{id login}}}}''',
      {
        'input': {
          'message': message,
          'emoji': emoji,
          'indicatesLimitedAvailability': busy,
          'expiresAt': expires?.toUtc().toIso8601String(),
          'organizationId': organization,
        },
      },
    );
    if (data['changeUserStatus'] == null) {
      throw const FormatException('Status not saved');
    }
    return data['changeUserStatus']['status'];
  }
}
