import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yumehub/data/api/workspace_edit.dart';
import 'package:yumehub/features/workspaces/edit_file.dart';
import 'fixture.dart';

const source = '# Example\n\nBefore Before';
final target = EditTarget(
  owner: 'org',
  repo: 'repo',
  branch: 'main',
  path: 'docs/a.md',
  originalBlob: blobId(source),
);

class EditApi extends FixtureClient {
  String current = target.originalBlob;
  final mutations = <Map>[];
  void Function()? afterRead;
  @override
  Future<Map<String, dynamic>> queryGraph(
    String query, [
    Map<String, dynamic> variables = const {},
  ]) async {
    calls.add(variables);
    if (query.contains('query WorkspaceEditBase')) {
      afterRead?.call();
      return {
        'repository': {
          'ref': {
            'target': {
              'oid': 'latest-sha',
              'file': {'type': 'blob', 'oid': current},
            },
          },
        },
      };
    }
    if (query.contains('mutation CreateCommitOnBranch')) {
      final input = variables['input'] as Map;
      mutations.add(input);
      if (failWrite) throw StateError('offline');
      final contents =
          input['fileChanges']['additions'][0]['contents'] as String;
      final id = blobId(utf8.decode(base64Decode(contents)));
      return {
        'createCommitOnBranch': {
          'commit': {
            'oid': 'new-sha',
            'file': {'oid': id},
          },
        },
      };
    }
    throw StateError('Unexpected operation');
  }
}

Future<void> open(WidgetTester t, EditApi api, {bool reset = true}) async {
  await mount(
    t,
    Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => EditFilePage(
              target: target,
              source: source,
              login: 'example',
              session: 0,
            ),
          ),
        ),
        child: const Text('edit'),
      ),
    ),
    client: api,
    reset: reset,
  );
  await tap(t, find.text('edit'));
}

void main() {
  test(
    'Edit writes exactly one validated blob against the latest branch tip',
    () async {
      final api = EditApi();
      expect(blobId(''), 'e69de29bb2d1d6434b8b29ae775ad8c2e48c5391');
      expect(target.draftKey('example'), isNot(target.draftKey('other')));
      final result = await api.commitEdit(
        target,
        branch: 'fix/a',
        text: '示例',
        title: ' Change ',
        body: '',
        active: () => true,
      );
      expect(result, 'new-sha');
      expect(api.calls.first['ref'], 'refs/heads/fix/a');
      expect(api.mutations.single['expectedHeadOid'], 'latest-sha');
      expect(api.mutations.single['branch']['branchName'], 'fix/a');
      expect(api.mutations.single['message'], {'headline': 'Change'});
    },
  );
  test(
    'Stale blob or changed account stops the edit before mutation',
    () async {
      final api = EditApi()..current = 'different';
      bool active = true;
      Future<String> save() => api.commitEdit(
        target,
        branch: 'main',
        text: 'new',
        title: 'Change',
        body: '',
        active: () => active,
      );
      await expectLater(save(), throwsA(isA<WorkspaceConflict>()));
      api.current = target.originalBlob;
      api.afterRead = () => active = false;
      await expectLater(save(), throwsA(isA<WorkspaceSessionChanged>()));
      expect(api.mutations, isEmpty);
    },
  );
  testWidgets(
    'Find, replace all, preview, restore draft and discard stay local',
    (t) async {
      final api = EditApi();
      await open(t, api);
      final field = find.byKey(const ValueKey('source-editor'));
      await tap(t, find.byTooltip('搜索'));
      await t.enterText(find.byType(TextField).first, 'Before');
      await t.enterText(find.byType(TextField).at(1), 'After');
      await tap(t, find.text('全部替换'));
      expect(
        t.widget<TextField>(field).controller!.text,
        contains('After After'),
      );
      await tap(t, find.byTooltip('切换预览'));
      expect(find.text('After After'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tap(t, find.text('edit'));
      expect(
        t.widget<TextField>(field).controller!.text,
        contains('After After'),
      );
      await tap(t, find.byTooltip('丢弃草稿'));
      await tap(t, find.text('丢弃'));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(target.draftKey('example')), isFalse);
      expect(api.calls, isEmpty);
    },
  );
  testWidgets(
    'Commit requires confirmation, keeps draft on conflict or failure and removes it on success',
    (t) async {
      final api = EditApi()..current = 'newer';
      await open(t, api);
      await t.enterText(find.byKey(const ValueKey('source-editor')), 'changed');
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('提交更改'));
      expect(api.calls, isEmpty);
      final confirm = find.text('确认提交到 main');
      await t.ensureVisible(confirm);
      await tap(t, confirm);
      expect(api.mutations, isEmpty);
      expect(find.textContaining('未提交'), findsOneWidget);
      api.current = target.originalBlob;
      api.failWrite = true;
      await t.ensureVisible(confirm);
      await tap(t, confirm);
      expect(find.textContaining('未能确认提交'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(target.draftKey('example')), isTrue);
      api.failWrite = false;
      await t.ensureVisible(confirm);
      await tap(t, confirm);
      expect(find.text('edit'), findsOneWidget);
      expect(prefs.containsKey(target.draftKey('example')), isFalse);
    },
  );
}
