import 'dart:ui' show PlatformDispatcher;

enum AppLanguage { zhHans, en, system }

class AppStrings {
  const AppStrings(this.lang);

  final AppLanguage lang;

  bool get isZh =>
      lang == AppLanguage.zhHans ||
      (lang == AppLanguage.system &&
          PlatformDispatcher.instance.locale.languageCode == 'zh');

  // Tabs & Navigation
  String get tabHome => isZh ? '首页' : 'Home';
  String get tabNotifications => isZh ? '通知' : 'Notifications';
  String get tabExplore => isZh ? '探索' : 'Explore';
  String get profile => isZh ? '个人主页' : 'Profile';

  // Common
  String get retry => isZh ? '重试' : 'Retry';
  String get cancel => isZh ? '取消' : 'Cancel';
  String get confirm => isZh ? '确认' : 'Confirm';
  String get save => isZh ? '保存' : 'Save';
  String get close => isZh ? '关闭' : 'Close';
  String get search => isZh ? '搜索' : 'Search';
  String get copy => isZh ? '复制' : 'Copy';
  String get copied => isZh ? '已复制' : 'Copied';
  String get openInBrowser => isZh ? '在浏览器打开' : 'Open in Browser';
  String get share => isZh ? '分享' : 'Share';
  String get loading => isZh ? '加载中...' : 'Loading...';
  String get noData => isZh ? '暂无内容' : 'Nothing here yet';
  String get loadFailed => isZh ? '加载失败' : 'Failed to load';
  String get submit => isZh ? '提交' : 'Submit';
  String get edit => isZh ? '编辑' : 'Edit';
  String get delete => isZh ? '删除' : 'Delete';

  // Auth
  String get loginTitle => 'Yumehub';
  String get loginSubtitle =>
      isZh ? '轻量、原生感十足的 GitHub 客户端' : 'A clean, native-feeling GitHub client';
  String get signInWithGithub => isZh ? '使用 GitHub 登录' : 'Sign in with GitHub';
  String get signInWithToken =>
      isZh ? '使用 Personal Access Token 登录' : 'Sign in with Token';
  String get tokenHint =>
      isZh ? '输入 ghp_... 或 github_pat_...' : 'Enter ghp_... or github_pat_...';
  String get addAccount => isZh ? '添加账号' : 'Add Account';
  String get switchAccount => isZh ? '切换账号' : 'Switch Account';
  String get signOut => isZh ? '退出登录' : 'Sign Out';
  String get accounts => isZh ? '账号管理' : 'Accounts';

  // Home
  String get myWork => isZh ? '我的工作' : 'My Work';
  String get issues => isZh ? '议题' : 'Issues';
  String get pullRequests => isZh ? '拉取请求' : 'Pull Requests';
  String get discussions => isZh ? '讨论' : 'Discussions';
  String get repositories => isZh ? '仓库' : 'Repositories';
  String get starred => isZh ? '已加星标' : 'Starred';
  String get favorites => isZh ? '快捷收藏' : 'Favorites';
  String get recentActivity => isZh ? '动态' : 'Activity';
  String get editFavorites => isZh ? '管理收藏' : 'Manage Favorites';

  // Notifications
  String get inbox => isZh ? '收件箱' : 'Inbox';
  String get unread => isZh ? '未读' : 'Unread';
  String get participating => isZh ? '参与的' : 'Participating';
  String get all => isZh ? '全部' : 'All';
  String get markAllRead => isZh ? '全部标为已读' : 'Mark all read';
  String get markRead => isZh ? '标为已读' : 'Mark as read';

  // Explore & Search
  String get trending => isZh ? '热门仓库' : 'Trending';
  String get discover => isZh ? '发现' : 'Discover';
  String get searchHint =>
      isZh ? '搜索仓库、用户、Issue...' : 'Search repos, users, issues...';
  String get users => isZh ? '用户' : 'Users';
  String get code => isZh ? '代码' : 'Code';
  String get today => isZh ? '今日' : 'Today';
  String get thisWeek => isZh ? '本周' : 'This Week';
  String get thisMonth => isZh ? '本月' : 'This Month';

  // Repository
  String get overview => isZh ? '概览' : 'Overview';
  String get readme => 'README';
  String get files => isZh ? '文件' : 'Files';
  String get commits => isZh ? '提交' : 'Commits';
  String get releases => 'Releases';
  String get actions => 'Actions';
  String get activity => isZh ? '动态' : 'Activity';
  String get star => isZh ? '星标' : 'Star';
  String get unstar => isZh ? '取消星标' : 'Unstar';
  String get fork => 'Fork';
  String get watch => isZh ? '关注' : 'Watch';
  String get branch => isZh ? '分支' : 'Branch';
  String get license => isZh ? '协议' : 'License';
  String get contributors => isZh ? '贡献者' : 'Contributors';

  // Work / Issue / PR
  String get open => isZh ? '开启' : 'Open';
  String get closed => isZh ? '已关闭' : 'Closed';
  String get merged => isZh ? '已合并' : 'Merged';
  String get draft => isZh ? '草稿' : 'Draft';
  String get comments => isZh ? '评论' : 'Comments';
  String get addComment => isZh ? '添加评论...' : 'Add a comment...';
  String get changedFiles => isZh ? '变更文件' : 'Files Changed';
  String get newIssue => isZh ? '新建 Issue' : 'New Issue';
  String get closeIssue => isZh ? '关闭' : 'Close';
  String get reopenIssue => isZh ? '重新开启' : 'Reopen';
  String get mergePr => isZh ? '合并 PR' : 'Merge PR';

  // Profile
  String get followers => isZh ? '关注者' : 'Followers';
  String get following => isZh ? '正在关注' : 'Following';
  String get contributions => isZh ? '年度贡献' : 'Contributions';
  String get editProfile => isZh ? '编辑资料' : 'Edit Profile';
  String get bio => isZh ? '简介' : 'Bio';
  String get company => isZh ? '公司' : 'Company';
  String get location => isZh ? '地区' : 'Location';
  String get website => isZh ? '网站' : 'Website';
  String get collections => isZh ? '合集' : 'Collections';

  // Settings
  String get settings => isZh ? '设置' : 'Settings';
  String get appearance => isZh ? '外观' : 'Appearance';
  String get themeMode => isZh ? '深浅模式' : 'Theme Mode';
  String get themeSystem => isZh ? '跟随系统' : 'System';
  String get themeLight => isZh ? '浅色' : 'Light';
  String get themeDark => isZh ? '深色' : 'Dark';
  String get accentColor => isZh ? '强调色' : 'Accent Color';
  String get language => isZh ? '语言' : 'Language';
  String get clearCache => isZh ? '清除缓存' : 'Clear Cache';
  String get cacheCleared => isZh ? '缓存已清除' : 'Cache cleared';
  String get about => isZh ? '关于' : 'About';
}
