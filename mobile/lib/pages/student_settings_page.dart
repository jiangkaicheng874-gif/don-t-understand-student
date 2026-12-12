import 'package:flutter/material.dart';

import '../data/api_models.dart';
import '../data/student_workspace.dart';
import '../interaction/voice.dart';
import '../interaction/voice_settings_page.dart';
import '../state/ai_profile_state.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/nickname_sheet.dart';
import '../widgets/xiaozhi.dart';
import 'lessons_page.dart';
import 'profile_page.dart';
import 'reports_page.dart';

class StudentSettingsPage extends StatelessWidget {
  const StudentSettingsPage(
      {super.key,
      required this.space,
      required this.onChanged,
      required this.courses});
  final LearningSpace space;
  final ValueChanged<LearningSpace> onChanged;
  final List<ApiCourse> courses;

  void _open(BuildContext context, Widget page) =>
      Navigator.push<void>(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.maybeOf(context);
    final user = auth?.user;
    final nickname = AiProfileScope.of(context).nickname;
    return LargeTitleScaffold(
      title: '我的',
      maxContentWidth: AppLayout.reading,
      children: [
        const Text('学习空间', style: AppText.headline),
        const SizedBox(height: AppSpace.sm),
        InsetGroup(children: [
          RadioGroup<LearningSpace>(
            groupValue: space,
            onChanged: (choice) {
              if (choice != null) onChanged(choice);
            },
            child: Column(children: [
              for (final item in LearningSpace.values)
                RadioListTile<LearningSpace>(
                  value: item,
                  title: Text(item.label),
                  subtitle: Text(item == LearningSpace.campus
                      ? '课程、教师任务与教学报告'
                      : '自由讲题与个人学习记录'),
                ),
            ]),
          ),
        ]),
        const SectionHeader('个人信息'),
        InsetGroup(children: [
          GroupRow(
              leading: const IconTile(Icons.person_outline),
              title: user?.displayName ?? '本地体验',
              subtitle: user?.username),
          GroupRow(
              leading: const IconTile(Icons.school_outlined),
              title: '学校与班级',
              subtitle:
                  courses.isEmpty ? '暂无校园课程信息' : '已加入 ${courses.length} 门课程',
              onTap: user == null
                  ? null
                  : () => showDialog<void>(
                      context: context,
                      builder: (_) => AlertDialog(
                          title: const Text('学校与班级'),
                          content: Text(courses.isEmpty
                              ? '暂无校园课程信息。'
                              : '学校信息待学校接入。班级信息可以在课程详情查看。\n\n${courses.map((course) => course.title).join('、')}')))),
        ]),
        const SectionHeader('我的小知'),
        InsetGroup(children: [
          GroupRow(
              leading: const XiaozhiAvatar(size: 45),
              title: nickname,
              subtitle: '教学伙伴',
              trailing: TextButton(
                  onPressed: () => showNicknameSheet(context),
                  child: const Text('修改昵称'))),
          if (user != null && auth != null)
            GroupRow(
                leading: const IconTile(Icons.record_voice_over_outlined),
                title: '声音设置',
                subtitle: '音色、语速、自动朗读与动画',
                onTap: () => _open(
                    context,
                    VoiceSettingsPage(
                        api: VoiceApi(auth.api),
                        preferences:
                            VoicePreferences(auth.api.baseUrl, user.id)))),
        ]),
        const SectionHeader('系统'),
        InsetGroup(children: [
          if (auth != null) ...[
            GroupRow(
                leading: const IconTile(Icons.dns_outlined),
                title: '连接设置',
                onTap: auth.onServerSettings),
            GroupRow(
                leading: const IconTile(Icons.logout, color: AppColors.red),
                title: '退出登录',
                onTap: auth.logout),
          ] else ...[
            GroupRow(
                leading: const IconTile(Icons.menu_book_outlined),
                title: '课程演示',
                onTap: () => _open(context, const LessonsPage())),
            GroupRow(
                leading: const IconTile(Icons.bar_chart_outlined),
                title: '报告演示',
                onTap: () => _open(context, const ReportsPage())),
            GroupRow(
                leading: const IconTile(Icons.person_outline),
                title: '小知档案演示',
                onTap: () => _open(context, const ProfilePage())),
          ],
        ]),
      ],
    );
  }
}
