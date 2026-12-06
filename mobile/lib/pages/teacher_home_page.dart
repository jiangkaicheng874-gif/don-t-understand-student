import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/assignment_list.dart';
import '../widgets/common.dart';
import 'teacher_publish_page.dart';

/// 教师端：作业（含完成情况入口）/ 我的
class TeacherHomePage extends StatefulWidget {
  const TeacherHomePage({super.key});

  @override
  State<TeacherHomePage> createState() => _TeacherHomePageState();
}

class _TeacherHomePageState extends State<TeacherHomePage> {
  int _tab = 0;
  int _refreshKey = 0;

  Future<void> _publish() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(builder: (_) => const TeacherPublishPage()),
    );
    if (created == true && mounted) {
      setState(() => _refreshKey++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);

    final assignmentsPage = ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        const SectionHeader('我发布的作业'),
        const SizedBox(height: 12),
        AssignmentList(key: ValueKey('assignments-$_refreshKey')),
        const SizedBox(height: 16),
        const Text(
          '点任意一条可以看学生的完成情况；右上角「+」发布新作业。',
          style: AppText.footnote,
        ),
      ],
    );

    final mePage = ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        SoftCard(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const IconTile(CupertinoIcons.person_crop_circle_fill, color: AppColors.blue, size: 64),
              const SizedBox(height: 14),
              Text(auth.user?.displayName ?? '老师', style: AppText.title),
              const SizedBox(height: 4),
              Text(auth.user?.username ?? '', style: AppText.footnote),
              const SizedBox(height: 6),
              const Pill('教师', color: AppColors.green),
            ],
          ),
        ),
        const SizedBox(height: 24),
        PrimaryButton(label: '退出登录', onPressed: auth.logout),
      ],
    );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(_tab == 0 ? '我的作业' : '我的'),
        actions: [
          if (_tab == 0)
            IconButton(
              tooltip: '发布作业',
              onPressed: _publish,
              icon: const Icon(CupertinoIcons.add_circled),
            ),
          if (_tab == 0)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(child: Pill(auth.user?.displayName ?? '教师', color: AppColors.blue)),
            ),
        ],
      ),
      body: SafeArea(child: IndexedStack(index: _tab, children: [assignmentsPage, mePage])),
      bottomNavigationBar: CupertinoTabBar(
        currentIndex: _tab,
        onTap: (i) => setState(() => _tab = i),
        activeColor: AppColors.blue,
        inactiveColor: AppColors.secondary,
        backgroundColor: AppColors.card,
        border: Border(top: BorderSide(color: AppColors.separator.withValues(alpha: 0.6), width: 0.5)),
        items: const [
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.doc_text), activeIcon: Icon(CupertinoIcons.doc_text_fill), label: '作业'),
          BottomNavigationBarItem(icon: Icon(CupertinoIcons.person_crop_circle), activeIcon: Icon(CupertinoIcons.person_crop_circle_fill), label: '我的'),
        ],
      ),
    );
  }
}
