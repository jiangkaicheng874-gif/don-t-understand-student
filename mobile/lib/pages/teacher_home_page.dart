import 'package:flutter/material.dart';

import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/assignment_list.dart';
import '../widgets/common.dart';
import '../widgets/adaptive_shell.dart';

/// 教师端：作业（含完成情况入口）/ 我的
class TeacherHomePage extends StatefulWidget {
  const TeacherHomePage({super.key});

  @override
  State<TeacherHomePage> createState() => _TeacherHomePageState();
}

class _TeacherHomePageState extends State<TeacherHomePage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);

    final assignmentsPage = LargeTitleScaffold(
      title: '我的作业',
      maxContentWidth: AppLayout.reading,
      children: const [
        Text('打开作业可查看学生的完成情况。', style: AppText.footnote),
        SizedBox(height: AppSpace.lg),
        AssignmentList(),
      ],
    );

    final mePage = LargeTitleScaffold(
      title: '个人中心',
      maxContentWidth: AppLayout.form,
      children: [
        InsetGroup(children: [
          GroupRow(
            leading: const IconTile(Icons.person_outline),
            title: auth.user?.displayName ?? '老师',
            subtitle: '教师 · ${auth.user?.username ?? ''}',
          ),
          GroupRow(
            leading: const IconTile(Icons.dns_outlined),
            title: '连接设置',
            onTap: auth.onServerSettings,
          ),
          GroupRow(
            leading: const IconTile(Icons.logout, color: AppColors.red),
            title: '退出登录',
            onTap: auth.logout,
          ),
        ]),
      ],
    );

    return AdaptiveShell(
      title: '教师工作台',
      subtitle: auth.user?.displayName,
      selected: _tab,
      onSelect: (index) => setState(() => _tab = index),
      destinations: const [
        (Icons.assignment_outlined, '作业'),
        (Icons.person_outline, '我的'),
      ],
      child: IndexedStack(index: _tab, children: [assignmentsPage, mePage]),
    );
  }
}
