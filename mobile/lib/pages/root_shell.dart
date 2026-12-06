import 'package:flutter/material.dart';

import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/nickname_sheet.dart';
import '../widgets/xiaozhi.dart';
import 'home_page.dart';
import 'lessons_page.dart';
import 'profile_page.dart';
import 'reports_page.dart';

/// 导航外壳：窄屏（手机）用底部标签栏，宽屏（平板）用左侧边栏 + 双栏内容
class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  static const List<Widget> _pages = [
    HomePage(),
    LessonsPage(),
    ReportsPage(),
    ProfilePage()
  ];

  @override
  void initState() {
    super.initState();
    // 登录后第一次进主界面，问一次昵称
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAskNickname());
  }

  Future<void> _maybeAskNickname() async {
    if (!mounted || AuthScope.maybeOf(context) == null) return;
    var profile = AiProfileScope.of(context);
    if (!profile.loaded) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      profile = AiProfileScope.of(context);
    }
    if (!profile.needsNaming) return;
    await showNicknameSheet(context);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nickname = AiProfileScope.of(context).nickname;
    return AdaptiveShell(
      title: '不懂同学',
      subtitle: 'AI 主动学习系统',
      selected: s.tab,
      onSelect: s.selectTab,
      destinations: [
        (Icons.home_outlined, '首页'),
        (Icons.menu_book_outlined, '授课'),
        (Icons.bar_chart_outlined, '报告'),
        (Icons.person_outline, nickname),
      ],
      footer: ListTile(
        onTap: () => s.selectTab(3),
        leading: const XiaozhiAvatar(size: 36),
        title: Text(nickname, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: const Text('我的小知'),
      ),
      child: IndexedStack(index: s.tab, children: _pages),
    );
  }
}
