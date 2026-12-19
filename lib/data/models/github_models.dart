class GitHubAccount {
  const GitHubAccount({
    required this.login,
    required this.avatarUrl,
    this.name,
    this.bio,
  });

  final String login;
  final String avatarUrl;
  final String? name;
  final String? bio;

  Map<String, dynamic> toJson() => {
    'login': login,
    'avatarUrl': avatarUrl,
    'name': name,
    'bio': bio,
  };

  factory GitHubAccount.fromJson(Map<String, dynamic> json) => GitHubAccount(
    login: json['login'] as String? ?? '',
    avatarUrl: json['avatarUrl'] as String? ?? '',
    name: json['name'] as String?,
    bio: json['bio'] as String?,
  );
}

class UserProfile {
  const UserProfile({
    required this.login,
    this.name,
    required this.avatarUrl,
    this.bio,
    this.company,
    this.location,
    this.blog,
    this.email,
    this.twitterUsername,
    this.hireable = false,
    this.isOrganization = false,
    required this.followers,
    required this.following,
    required this.publicRepos,
    this.createdAt,
  });

  final String login;
  final String? name;
  final String avatarUrl;
  final String? bio;
  final String? company;
  final String? location;
  final String? blog;
  final String? email;
  final String? twitterUsername;
  final bool hireable, isOrganization;
  final int followers;
  final int following;
  final int publicRepos;
  final DateTime? createdAt;

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    login: json['login'] as String? ?? '',
    name: json['name'] as String?,
    avatarUrl: json['avatar_url'] as String? ?? '',
    bio: json['bio'] as String?,
    company: json['company'] as String?,
    location: json['location'] as String?,
    blog: json['blog'] as String?,
    email: json['email'] as String?,
    hireable: json['hireable'] == true,
    isOrganization: json['type'] == 'Organization',
    twitterUsername: json['twitter_username'] as String?,
    followers: (json['followers'] as num?)?.toInt() ?? 0,
    following: (json['following'] as num?)?.toInt() ?? 0,
    publicRepos: (json['public_repos'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
  );
}

class RepoItem {
  const RepoItem({
    required this.id,
    required this.owner,
    required this.name,
    required this.fullName,
    this.description,
    this.isPrivate = false,
    this.isFork = false,
    this.hasIssues = true,
    this.hasDiscussions = false,
    this.hasProjects = true,
    this.archived = false,
    this.language,
    this.stars = 0,
    this.forks = 0,
    this.openIssues = 0,
    this.watchers = 0,
    this.defaultBranch = 'main',
    this.licenseName,
    this.homepage,
    this.topics = const [],
    this.updatedAt,
    this.ownerAvatar,
    this.viewerHasStarred = false,
    this.coverUrl,
  });

  final int id;
  final String owner;
  final String name;
  final String fullName;
  final String? description;
  final bool isPrivate;
  final bool isFork;
  final bool hasIssues, hasDiscussions, hasProjects, archived;
  final String? language;
  final int stars;
  final int forks;
  final int openIssues;
  final int watchers;
  final String defaultBranch;
  final String? licenseName;
  final String? homepage;
  final List<String> topics;
  final DateTime? updatedAt;
  final String? ownerAvatar;
  final bool viewerHasStarred;
  final String? coverUrl;

  RepoItem copyWith({bool? viewerHasStarred, int? stars}) => RepoItem(
    id: id,
    owner: owner,
    name: name,
    fullName: fullName,
    description: description,
    isPrivate: isPrivate,
    isFork: isFork,
    hasIssues: hasIssues,
    hasDiscussions: hasDiscussions,
    hasProjects: hasProjects,
    archived: archived,
    language: language,
    stars: stars ?? this.stars,
    forks: forks,
    openIssues: openIssues,
    watchers: watchers,
    defaultBranch: defaultBranch,
    licenseName: licenseName,
    homepage: homepage,
    topics: topics,
    updatedAt: updatedAt,
    ownerAvatar: ownerAvatar,
    viewerHasStarred: viewerHasStarred ?? this.viewerHasStarred,
    coverUrl: coverUrl,
  );

  factory RepoItem.fromJson(Map<String, dynamic> json) {
    final ownerMap = json['owner'] as Map<String, dynamic>?;
    final licenseMap = json['license'] as Map<String, dynamic>?;
    final fullName = json['full_name'] as String? ?? '';
    final parts = fullName.split('/');
    return RepoItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      owner:
          ownerMap?['login'] as String? ?? (parts.isNotEmpty ? parts[0] : ''),
      name: json['name'] as String? ?? (parts.length > 1 ? parts[1] : ''),
      fullName: fullName,
      description: json['description'] as String?,
      isPrivate: json['private'] as bool? ?? false,
      isFork: json['fork'] as bool? ?? false,
      hasIssues: json['has_issues'] != false,
      hasProjects: json['has_projects'] != false,
      hasDiscussions: json['has_discussions'] == true,
      archived: json['archived'] == true,
      language: json['language'] as String?,
      stars: (json['stargazers_count'] as num?)?.toInt() ?? 0,
      forks: (json['forks_count'] as num?)?.toInt() ?? 0,
      openIssues: (json['open_issues_count'] as num?)?.toInt() ?? 0,
      watchers:
          (json['subscribers_count'] as num?)?.toInt() ??
          (json['watchers_count'] as num?)?.toInt() ??
          0,
      defaultBranch: json['default_branch'] as String? ?? 'main',
      licenseName:
          licenseMap?['spdx_id'] as String? ?? licenseMap?['name'] as String?,
      homepage: json['homepage'] as String?,
      topics:
          (json['topics'] as List?)?.whereType<String>().toList() ?? const [],
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? ''),
      ownerAvatar: ownerMap?['avatar_url'] as String?,
    );
  }
}

class LabelBadge {
  const LabelBadge({required this.name, required this.colorHex});
  final String name;
  final String colorHex;

  factory LabelBadge.fromJson(Map<String, dynamic> json) => LabelBadge(
    name: json['name'] as String? ?? '',
    colorHex: json['color'] as String? ?? '8E8E93',
  );
}

class WorkItem {
  const WorkItem({
    required this.number,
    required this.title,
    required this.state,
    required this.isPullRequest,
    this.isMerged = false,
    this.isDraft = false,
    required this.authorLogin,
    this.authorAvatar,
    required this.repoFullName,
    this.body,
    this.labels = const [],
    this.commentsCount = 0,
    this.stateReason,
    this.participantCount,
    this.participantAvatars = const [],
    this.subIssuesTotal = 0,
    this.subIssuesDone = 0,
    this.createdAt,
    this.updatedAt,
    this.headRef,
    this.baseRef,
    this.additions,
    this.deletions,
    this.changedFiles,
    this.nodeId,
    this.headSha,
    this.commitCount,
    this.issueType,
    this.milestone,
    this.assignees = const [],
    this.reviewers = const [],
    this.locked = false,
  });

  final int number;
  final String title;
  final String state;
  final bool isPullRequest;
  final bool isMerged;
  final bool isDraft;
  final String authorLogin;
  final String? authorAvatar;
  final String repoFullName;
  final String? body;
  final List<LabelBadge> labels;
  final int commentsCount;
  final String? stateReason;
  final int? participantCount;
  final List<String> participantAvatars;
  final int subIssuesTotal, subIssuesDone;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? headRef;
  final String? baseRef;
  final int? additions;
  final int? deletions;
  final int? changedFiles;
  final String? nodeId, headSha, issueType, milestone;
  final int? commitCount;
  final List<String> assignees, reviewers;
  final bool locked;

  factory WorkItem.fromGraph(Map<String, dynamic> row) {
    final pull = row['__typename'] == 'PullRequest';
    final people = row['participants'];
    return WorkItem(
      number: row['number'],
      title: row['title'],
      state: row['state'] == 'OPEN' ? 'open' : 'closed',
      isPullRequest: pull,
      isMerged: row['merged'] == true,
      isDraft: row['isDraft'] == true,
      stateReason: row['stateReason'] as String?,
      authorLogin: row['author']?['login'] ?? 'ghost',
      authorAvatar: row['author']?['avatarUrl'],
      repoFullName: row['repository']['nameWithOwner'],
      createdAt: DateTime.tryParse(row['createdAt'] ?? ''),
      updatedAt: DateTime.tryParse(row['updatedAt'] ?? ''),
      commentsCount:
          row['totalCommentsCount'] ?? row['comments']?['totalCount'] ?? 0,
      participantCount: people?['totalCount'],
      participantAvatars: [
        for (final person in people?['nodes'] as List? ?? const [])
          if (person?['avatarUrl'] is String) person['avatarUrl'] as String,
      ],
      subIssuesTotal: row['subIssuesSummary']?['total'] ?? 0,
      subIssuesDone: row['subIssuesSummary']?['completed'] ?? 0,
    );
  }

  factory WorkItem.fromJson(Map<String, dynamic> json, {String? fallbackRepo}) {
    final user = json['user'] as Map<String, dynamic>?;
    final pr = json['pull_request'] as Map<String, dynamic>?;
    final head = json['head'] as Map<String, dynamic>?;
    final base = json['base'] as Map<String, dynamic>?;
    final repoUrl = json['repository_url'] as String? ?? '';
    var repoName = fallbackRepo ?? '';
    if (repoName.isEmpty && repoUrl.contains('/repos/')) {
      repoName = repoUrl.split('/repos/').last;
    }
    return WorkItem(
      number: (json['number'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '',
      state: json['state'] as String? ?? 'open',
      isPullRequest: pr != null || head != null,
      isMerged:
          pr?['merged_at'] != null ||
          json['merged_at'] != null ||
          (json['merged'] as bool? ?? false),
      isDraft: json['draft'] as bool? ?? false,
      authorLogin: user?['login'] as String? ?? 'ghost',
      authorAvatar: user?['avatar_url'] as String?,
      repoFullName: repoName,
      body: json['body'] as String?,
      labels:
          (json['labels'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(LabelBadge.fromJson)
              .toList() ??
          const [],
      commentsCount: (json['comments'] as num?)?.toInt() ?? 0,
      stateReason: json['state_reason'] as String?,
      subIssuesTotal: json['sub_issues_summary']?['total'] as int? ?? 0,
      subIssuesDone: json['sub_issues_summary']?['completed'] as int? ?? 0,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? ''),
      nodeId: json['node_id'],
      headSha: head?['sha'],
      commitCount: json['commits'],
      issueType: json['type']?['name'],
      milestone: json['milestone']?['title'],
      locked: json['locked'] == true,
      assignees: [
        for (final user in json['assignees'] as List? ?? const [])
          if (user?['login'] is String) user['login'],
      ],
      reviewers: [
        for (final user in json['requested_reviewers'] as List? ?? const [])
          if (user?['login'] is String) user['login'],
        for (final team in json['requested_teams'] as List? ?? const [])
          if (team?['name'] is String) team['name'],
      ],
      headRef: head?['ref'] as String?,
      baseRef: base?['ref'] as String?,
      additions: (json['additions'] as num?)?.toInt(),
      deletions: (json['deletions'] as num?)?.toInt(),
      changedFiles: (json['changed_files'] as num?)?.toInt(),
    );
  }
}

class WorkComment {
  const WorkComment({
    required this.id,
    required this.authorLogin,
    this.authorAvatar,
    required this.body,
    this.createdAt,
  });

  final int id;
  final String authorLogin;
  final String? authorAvatar;
  final String body;
  final DateTime? createdAt;

  factory WorkComment.fromJson(Map<String, dynamic> json) {
    final user = json['user'] as Map<String, dynamic>?;
    return WorkComment(
      id: (json['id'] as num?)?.toInt() ?? 0,
      authorLogin: user?['login'] as String? ?? 'ghost',
      authorAvatar: user?['avatar_url'] as String?,
      body: json['body'] as String? ?? '',
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
    );
  }
}

class NotificationItem {
  const NotificationItem({
    required this.id,
    this.graph = false,
    this.draft = false,
    this.stateReason,
    this.avatar,
    this.authorLogin,
    this.preview,
    this.status,
    required this.reason,
    required this.unread,
    this.updatedAt,
    required this.title,
    required this.type,
    this.url,
    required this.repoFullName,
  });

  final bool graph, draft;
  final String? stateReason;
  final String? avatar, authorLogin, preview, status;
  final String id;
  factory NotificationItem.fromGraph(Map<String, dynamic> data) {
    final subject = data['subject'];
    final repo = subject?['repository'] ?? data['list'];
    final check = subject?['checkSuite'] ?? subject;
    return NotificationItem(
      graph: true,
      draft: subject?['isDraft'] == true,
      stateReason: subject?['stateReason'],
      id: data['id'],
      reason: (data['reason'] ?? '').toString().toLowerCase(),
      unread: data['isUnread'] == true,
      updatedAt: DateTime.tryParse(data['lastUpdatedAt'] ?? ''),
      title: data['title'] ?? '',
      type: subject?['__typename'] ?? data['threadType'] ?? '',
      url:
          subject?['workflowRun']?['url'] ??
          subject?['url'] ??
          subject?['permalink'] ??
          subject?['notificationsPermalink'] ??
          data['url'],
      repoFullName: repo?['owner']?['login'] == null
          ? ''
          : '${repo['owner']['login']}/${repo['name']}',
      avatar: data['summaryItemAuthor']?['avatarUrl'],
      authorLogin: data['summaryItemAuthor']?['login'],
      preview: (data['summaryItemBody'] as String?)
          ?.replaceAll(RegExp(r'\s+'), ' ')
          .trim(),
      status:
          subject?['issueState'] ??
          subject?['pullRequestState'] ??
          check?['conclusion'] ??
          check?['status'],
    );
  }
  final String reason;
  final bool unread;
  final DateTime? updatedAt;
  final String title;
  final String type;
  final String? url;
  final String repoFullName;

  int? get issueNumber {
    if (url == null) return null;
    final seg = Uri.tryParse(url!)?.pathSegments.lastOrNull ?? '';
    return int.tryParse(seg);
  }

  NotificationItem copyWith({bool? unread}) => NotificationItem(
    graph: graph,
    draft: draft,
    stateReason: stateReason,
    avatar: avatar,
    authorLogin: authorLogin,
    preview: preview,
    status: status,
    id: id,
    reason: reason,
    unread: unread ?? this.unread,
    updatedAt: updatedAt,
    title: title,
    type: type,
    url: url,
    repoFullName: repoFullName,
  );

  factory NotificationItem.fromJson(Map<String, dynamic> json) {
    final subject = json['subject'] as Map<String, dynamic>? ?? const {};
    final repo = json['repository'] as Map<String, dynamic>? ?? const {};
    return NotificationItem(
      id: json['id'] as String? ?? '',
      reason: json['reason'] as String? ?? '',
      unread: json['unread'] as bool? ?? false,
      updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? ''),
      title: subject['title'] as String? ?? '',
      type: subject['type'] as String? ?? '',
      url: subject['url'] as String?,
      repoFullName: repo['full_name'] as String? ?? '',
    );
  }
}

class FeedEventItem {
  const FeedEventItem({
    required this.id,
    required this.type,
    required this.actorLogin,
    this.actorAvatar,
    required this.repoName,
    this.createdAt,
    required this.actionText,
  });

  final String id;
  final String type;
  final String actorLogin;
  final String? actorAvatar;
  final String repoName;
  final DateTime? createdAt;
  final String actionText;

  factory FeedEventItem.fromJson(Map<String, dynamic> json) {
    final actor = json['actor'] as Map<String, dynamic>? ?? const {};
    final repo = json['repo'] as Map<String, dynamic>? ?? const {};
    final payload = json['payload'] as Map<String, dynamic>? ?? const {};
    final type = json['type'] as String? ?? '';
    final action = switch (type) {
      'WatchEvent' => 'starred',
      'ForkEvent' => 'forked',
      'PushEvent' => 'pushed to',
      'IssuesEvent' => '${payload['action'] ?? 'updated'} issue in',
      'PullRequestEvent' => '${payload['action'] ?? 'updated'} PR in',
      'CreateEvent' => 'created ${payload['ref_type'] ?? 'branch'} in',
      'ReleaseEvent' => '${payload['action'] ?? 'published'} release in',
      _ => type.replaceAll('Event', ''),
    };
    return FeedEventItem(
      id: json['id'] as String? ?? '',
      type: type,
      actorLogin: actor['login'] as String? ?? '',
      actorAvatar: actor['avatar_url'] as String?,
      repoName: repo['name'] as String? ?? '',
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      actionText: action,
    );
  }
}

class RepoContentItem {
  const RepoContentItem({
    required this.name,
    required this.path,
    required this.type,
    required this.size,
    required this.sha,
    this.downloadUrl,
  });

  final String name;
  final String path;
  final String type;
  final int size;
  final String sha;
  final String? downloadUrl;

  bool get isDir => type == 'dir';

  factory RepoContentItem.fromJson(Map<String, dynamic> json) =>
      RepoContentItem(
        name: json['name'] as String? ?? '',
        path: json['path'] as String? ?? '',
        type: json['type'] as String? ?? 'file',
        size: (json['size'] as num?)?.toInt() ?? 0,
        sha: json['sha'] as String? ?? '',
        downloadUrl: json['download_url'] as String?,
      );
}

class CommitItem {
  const CommitItem({
    required this.sha,
    required this.message,
    required this.authorName,
    this.authorLogin,
    this.authorAvatar,
    this.date,
    this.additions,
    this.deletions,
    this.files = const [],
  });

  final String sha;
  final String message;
  final String authorName;
  final String? authorLogin;
  final String? authorAvatar;
  final DateTime? date;
  final int? additions;
  final int? deletions;
  final List<DiffFileItem> files;

  String get shortSha => sha.length > 7 ? sha.substring(0, 7) : sha;
  String get title => message.split('\n').first;

  factory CommitItem.fromJson(Map<String, dynamic> json) {
    final commit = json['commit'] as Map<String, dynamic>? ?? const {};
    final author = commit['author'] as Map<String, dynamic>? ?? const {};
    final ghAuthor = json['author'] as Map<String, dynamic>?;
    final stats = json['stats'] as Map<String, dynamic>?;
    return CommitItem(
      sha: json['sha'] as String? ?? '',
      message: commit['message'] as String? ?? '',
      authorName:
          author['name'] as String? ?? ghAuthor?['login'] as String? ?? '',
      authorLogin: ghAuthor?['login'] as String?,
      authorAvatar: ghAuthor?['avatar_url'] as String?,
      date: DateTime.tryParse(author['date'] as String? ?? ''),
      additions: (stats?['additions'] as num?)?.toInt(),
      deletions: (stats?['deletions'] as num?)?.toInt(),
      files:
          (json['files'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(DiffFileItem.fromJson)
              .toList() ??
          const [],
    );
  }
}

class DiffFileItem {
  const DiffFileItem({
    required this.filename,
    required this.status,
    required this.additions,
    required this.deletions,
    this.patch,
  });

  final String filename;
  final String status;
  final int additions;
  final int deletions;
  final String? patch;

  factory DiffFileItem.fromJson(Map<String, dynamic> json) => DiffFileItem(
    filename: json['filename'] as String? ?? '',
    status: json['status'] as String? ?? 'modified',
    additions: (json['additions'] as num?)?.toInt() ?? 0,
    deletions: (json['deletions'] as num?)?.toInt() ?? 0,
    patch: json['patch'] as String?,
  );
}

class ReleaseItem {
  const ReleaseItem({
    required this.id,
    required this.tagName,
    required this.name,
    this.body,
    required this.prerelease,
    required this.draft,
    this.publishedAt,
    this.authorLogin,
    this.assets = const [],
  });

  final int id;
  final String tagName;
  final String name;
  final String? body;
  final bool prerelease;
  final bool draft;
  final DateTime? publishedAt;
  final String? authorLogin;
  final List<ReleaseAsset> assets;

  factory ReleaseItem.fromJson(Map<String, dynamic> json) {
    final author = json['author'] as Map<String, dynamic>?;
    return ReleaseItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      tagName: json['tag_name'] as String? ?? '',
      name: (json['name'] as String?)?.isNotEmpty == true
          ? json['name'] as String
          : (json['tag_name'] as String? ?? ''),
      body: json['body'] as String?,
      prerelease: json['prerelease'] as bool? ?? false,
      draft: json['draft'] as bool? ?? false,
      publishedAt: DateTime.tryParse(json['published_at'] as String? ?? ''),
      authorLogin: author?['login'] as String?,
      assets:
          (json['assets'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(ReleaseAsset.fromJson)
              .toList() ??
          const [],
    );
  }
}

class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.size,
    required this.downloadCount,
    required this.browserDownloadUrl,
  });

  final String name;
  final int size;
  final int downloadCount;
  final String browserDownloadUrl;

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) => ReleaseAsset(
    name: json['name'] as String? ?? '',
    size: (json['size'] as num?)?.toInt() ?? 0,
    downloadCount: (json['download_count'] as num?)?.toInt() ?? 0,
    browserDownloadUrl: json['browser_download_url'] as String? ?? '',
  );
}

class WorkflowRunItem {
  const WorkflowRunItem({
    required this.id,
    required this.name,
    required this.headBranch,
    required this.event,
    required this.status,
    this.conclusion,
    required this.runNumber,
    this.createdAt,
    this.actorLogin,
    this.htmlUrl,
  });

  final int id;
  final String name;
  final String headBranch;
  final String event;
  final String status;
  final String? conclusion;
  final int runNumber;
  final DateTime? createdAt;
  final String? actorLogin;
  final String? htmlUrl;

  factory WorkflowRunItem.fromJson(Map<String, dynamic> json) {
    final actor = json['actor'] as Map<String, dynamic>?;
    return WorkflowRunItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      headBranch: json['head_branch'] as String? ?? '',
      event: json['event'] as String? ?? '',
      status: json['status'] as String? ?? '',
      conclusion: json['conclusion'] as String?,
      runNumber: (json['run_number'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['created_at'] as String? ?? ''),
      actorLogin: actor?['login'] as String?,
      htmlUrl: json['html_url'] as String?,
    );
  }
}

class DiscussionItem {
  const DiscussionItem({
    required this.number,
    required this.title,
    required this.body,
    required this.authorLogin,
    this.authorAvatar,
    required this.categoryName,
    this.createdAt,
    required this.commentsCount,
    required this.isAnswered,
  });

  final int number;
  final String title;
  final String body;
  final String authorLogin;
  final String? authorAvatar;
  final String categoryName;
  final DateTime? createdAt;
  final int commentsCount;
  final bool isAnswered;
}

class ContributionCalendar {
  const ContributionCalendar({
    required this.totalContributions,
    required this.weeks,
    this.years = const [],
    this.hasBreakdown = true,
    this.commits = 0,
    this.issues = 0,
    this.pulls = 0,
    this.reviews = 0,
  });

  final int totalContributions;
  final List<List<ContributionDay>> weeks;
  final List<int> years;
  final bool hasBreakdown;
  final int commits, issues, pulls, reviews;
  ({int active, int longest}) get streak {
    var active = 0, longest = 0, run = 0;
    DateTime? last;
    for (final day in weeks.expand((w) => w)) {
      final date = DateTime.tryParse('${day.date}T00:00:00Z');
      if (day.count == 0 || date == null) {
        run = 0;
        continue;
      }
      active++;
      run = last != null && date.difference(last).inDays == 1 ? run + 1 : 1;
      if (run > longest) longest = run;
      last = date;
    }
    return (active: active, longest: longest);
  }
}

class ContributionDay {
  const ContributionDay({
    required this.date,
    required this.count,
    required this.level,
  });

  final String date;
  final int count;
  final int level;
}

/// A code result carries the indexed revision so tapping a search hit doesn't
/// silently open a different revision when a branch has moved.
class CodeHit {
  const CodeHit({
    required this.repo,
    required this.path,
    required this.revision,
    required this.fragment,
    required this.matches,
  });
  final RepoItem repo;
  final String path, revision, fragment;
  final List<String> matches;
  factory CodeHit.fromJson(Map<String, dynamic> json) {
    final repo = RepoItem.fromJson(json['repository'] as Map<String, dynamic>);
    final uri = Uri.tryParse(json['html_url'] as String? ?? '');
    final parts = uri?.pathSegments ?? [];
    final revision = parts.length >= 5 && parts[2] == 'blob'
        ? parts[3]
        : repo.defaultBranch;
    final text = (json['text_matches'] as List? ?? [])
        .whereType<Map>()
        .where((e) => e['property'] == 'content')
        .firstOrNull;
    final fragment = text?['fragment'] as String? ?? '';
    return CodeHit(
      repo: repo,
      path: json['path'] as String,
      revision: revision,
      fragment: fragment,
      matches: [
        for (final match in (text?['matches'] as List? ?? []).whereType<Map>())
          if (match['text'] is String && (match['text'] as String).isNotEmpty)
            match['text'] as String,
      ],
    );
  }
}
