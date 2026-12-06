import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/ai_profile_state.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/nickname_sheet.dart';

/// 设置页：账号、服务地址、个性化、关于
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final profile = AiProfileScope.of(context);
    final user = auth.user;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('设置')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            // 账号
            const SectionHeader('账号'),
            SoftCard(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  const IconTile(CupertinoIcons.person_crop_circle_fill, color: AppColors.blue, size: 52),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(user?.displayName ?? '未登录', style: AppText.headline.copyWith(fontSize: 17)),
                        const SizedBox(height: 3),
                        Text(
                          '${user?.username ?? ''} · ${auth.isTeacher ? '教师' : '学生'}',
                          style: AppText.footnote,
                        ),
                      ],
                    ),
                  ),
                  Pill(auth.isTeacher ? '教师' : '学生', color: auth.isTeacher ? AppColors.green : AppColors.blue),
                ],
              ),
            ),

            // 服务
            const SectionHeader('服务'),
            SoftCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(
                children: [
                  GroupRow(
                    leading: const IconTile(CupertinoIcons.antenna_radiowaves_left_right, color: AppColors.teal, size: 34),
                    title: '服务器地址',
                    subtitle: auth.api.baseUrl,
                    onTap: () => _editServer(context, auth),
                  ),
                  const Divider(height: 1, thickness: 0.5, color: AppColors.separator),
                  GroupRow(
                    leading: const IconTile(CupertinoIcons.arrow_clockwise, color: AppColors.orange, size: 34),
                    title: '重新登录',
                    subtitle: '改完地址后需要重新登录一次',
                    onTap: () => _logout(context, auth),
                  ),
                ],
              ),
            ),

            // 个性化
            const SectionHeader('个性化'),
            SoftCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: GroupRow(
                leading: const IconTile(CupertinoIcons.pencil, color: AppColors.purple, size: 34),
                title: 'AI 同学昵称',
                subtitle: profile.nickname,
                onTap: () => showNicknameSheet(context),
              ),
            ),

            // 关于
            const SectionHeader('关于'),
            const SoftCard(
              padding: EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('不懂同学 v0.4.0', style: AppText.headline),
                  SizedBox(height: 6),
                  Text(
                    'AI 主动学习系统 · 以教促学\nFlutter 客户端原型（第一周）',
                    style: AppText.footnote,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 28),
            SizedBox(
              height: 52,
              child: OutlinedButton.icon(
                onPressed: () => _logout(context, auth),
                icon: const Icon(CupertinoIcons.square_arrow_left, size: 20),
                label: const Text('退出登录'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.red,
                  side: const BorderSide(color: AppColors.red, width: 1.4),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  textStyle: AppText.headline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 退出登录：登录页替换的是底层 home，先把压在上面的路由弹掉才看得到
  Future<void> _logout(BuildContext context, AuthState auth) async {
    final navigator = Navigator.of(context);
    await auth.logout();
    if (context.mounted) navigator.popUntil((route) => route.isFirst);
  }

  Future<void> _editServer(BuildContext context, AuthState auth) async {
    final controller = TextEditingController(text: auth.api.baseUrl);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('服务器地址'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '接口前缀',
                hintText: 'http://10.0.2.2:8000/api/v1',
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '模拟器用 10.0.2.2，真机用电脑的局域网 IP。',
              style: AppText.caption,
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, controller.text), child: const Text('保存')),
        ],
      ),
    );
    controller.dispose();
    if (result == null || result.trim().isEmpty) return;
    await auth.changeBaseUrl(result);
  }
}
