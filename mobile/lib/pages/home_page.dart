import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/course_catalog.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/xiaozhi.dart';
import '../widgets/assignment_list.dart';
import 'lessons_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const String _topicKey = 'home.topicIndex';

  int _topicIndex = 0;

  @override
  void initState() {
    super.initState();
    _restoreTopic();
  }

  Future<void> _restoreTopic() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_topicKey);
      if (!mounted || saved == null) return;
      if (saved >= 0 && saved < courseCatalog.length) {
        setState(() => _topicIndex = saved);
      }
    } catch (_) {}
  }

  Future<void> _pickTopic(int index) async {
    setState(() => _topicIndex = index);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_topicKey, index);
    } catch (_) {}
  }

  Future<void> _showTopicPicker() async {
    final picked = await showModalBottomSheet<int>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('今天想讲哪一课？',
                  style: AppText.title, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              for (var i = 0; i < courseCatalog.length; i++)
                GroupRow(
                  leading: IconTile(
                    CupertinoIcons.book_fill,
                    color: courseCatalog[i].available
                        ? AppColors.blue
                        : AppColors.secondary,
                  ),
                  title: courseCatalog[i].title,
                  subtitle: courseCatalog[i].available
                      ? '${courseCatalog[i].subject} · ${courseCatalog[i].note ?? ''}'
                      : '${courseCatalog[i].subject} · 未开发',
                  enabled: courseCatalog[i].available,
                  onTap: () => Navigator.pop(sheetContext, i),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) await _pickTopic(picked);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final nickname = AiProfileScope.of(context).nickname;
    final topic = courseCatalog[_topicIndex.clamp(0, courseCatalog.length - 1)];
    final online = state.onlineTeaching;
    final hasSession = state.sessionActive;
    final sessionTitle = state.remoteTopic ?? state.point.title;
    final canShowAssignments = AuthScope.maybeOf(context)?.isLoggedIn ?? false;

    final entry = SoftCard(
      color: AppColors.brandTint,
      padding: const EdgeInsets.all(AppSpace.section),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(hasSession ? '继续上次讲题' : '今天想讲什么？', style: AppText.title),
                const SizedBox(height: AppSpace.sm),
                Text(hasSession ? sessionTitle : '选个主题，讲给$nickname听。',
                    style: AppText.callout),
              ])),
          const SizedBox(width: AppSpace.lg),
          const XiaozhiImage(height: 76, width: 76),
        ]),
        const SizedBox(height: AppSpace.lg),
        Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
          FilledButton.icon(
            onPressed: hasSession
                ? () => openLesson(context)
                : online
                    ? () => startFreeLesson(context)
                    : () => state.selectTab(1),
            icon: Icon(
                hasSession ? Icons.arrow_forward : Icons.edit_note_outlined),
            label: Text(hasSession
                ? '继续讲题'
                : online
                    ? '开始自由讲题'
                    : '开始讲课'),
          ),
          if (online)
            TextButton(
              onPressed: hasSession
                  ? () => startFreeLesson(context)
                  : () => resumeSavedLesson(context, state),
              child: Text(hasSession ? '开始自由讲题' : '找回未完成讲题'),
            ),
        ]),
      ]),
    );
    final assignments = <Widget>[
      SectionHeader('教师作业',
          trailing: TextButton(
              onPressed: () => state.selectTab(1), child: const Text('查看授课'))),
      if (canShowAssignments)
        const AssignmentList()
      else
        const AppNotice('连接服务器并登录后可查看老师发布的作业。'),
    ];
    final example = <Widget>[
      SectionHeader('推荐题目 · 演示',
          trailing: TextButton(
              onPressed: _showTopicPicker, child: const Text('换一个'))),
      InsetGroup(children: [
        GroupRow(
          leading: const IconTile(Icons.menu_book_outlined),
          title: topic.title,
          subtitle: topic.available
              ? '${topic.subject} · ${topic.note ?? ''}'
              : '${topic.subject} · 未开放',
          enabled: topic.available,
          onTap: () => state.selectTab(1),
        ),
      ]),
      if (!online) ...[
        const SizedBox(height: AppSpace.lg),
        const Text('本地演示进度与测验可在「报告」查看。', style: AppText.footnote),
      ],
    ];

    return LargeTitleScaffold(
      title: '不懂同学',
      trailing: IconButton(
        tooltip: '个人中心',
        onPressed: () => state.selectTab(3),
        icon: const XiaozhiAvatar(size: 34),
      ),
      children: [entry, ...assignments, ...example],
      wideLeft: [entry, ...example],
      wideRight: assignments,
    );
  }
}
