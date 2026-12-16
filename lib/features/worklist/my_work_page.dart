import 'package:flutter/material.dart';
import 'work_list_page.dart';

class MyWorkPage extends StatelessWidget {
  const MyWorkPage({super.key, required this.isPullRequest});
  final bool isPullRequest;
  @override
  Widget build(BuildContext context) =>
      WorkListPage.personal(isPullRequest: isPullRequest);
}
