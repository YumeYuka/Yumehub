import 'package:flutter/foundation.dart';
import 'package:integration_test/integration_test.dart';
import '../test/dashboard_test.dart' as dashboard;
import '../test/profile_feed_test.dart' as profile;
import '../test/settings_reader_test.dart' as settings;
import '../test/markdown_test.dart' as markdown;
import '../test/svg_scene_test.dart' as svg;
import '../test/search_test.dart' as search;
import '../test/repository_test.dart' as repo;
import '../test/workspaces_test.dart' as workspaces;
import '../test/oauth_test.dart' as oauth;
import '../test/edit_file_test.dart' as edit;
import '../test/work_list_test.dart' as work;

import '../test/work_detail_test.dart' as detail;
import '../test/theme_motion_test.dart' as theme_motion;
import '../test/navigation_test.dart' as navigation;
import '../test/segmented_test.dart' as segmented;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.allTestsPassed.future.then((success) {
    debugPrint(
      'Yumehub integration: $success, ${binding.reportData?.length ?? 0} reports',
    );
  });
  dashboard.main();
  profile.main();
  settings.main();
  markdown.main();
  svg.main();
  search.main();
  repo.main();
  workspaces.main();
  oauth.main();
  edit.main();
  work.main();
  detail.main();
  theme_motion.main();
  navigation.main();
  segmented.main();
}
