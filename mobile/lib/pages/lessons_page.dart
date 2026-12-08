import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/api_models.dart';
import '../data/course_catalog.dart';
import '../data/mock_data.dart';
import '../data/repository.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/assignment_list.dart';
import '../widgets/common.dart';
import '../widgets/course_grid.dart';
import 'prep_page.dart';
import 'teach_page.dart';

/// 进入当前知识点：有进行中的会话则直接继续，否则先备课
void openLesson(BuildContext context) {
  final active = AppScope.of(context).sessionActive;
  Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => active ? const TeachPage() : const PrepPage()));
}

class LessonsPage extends StatefulWidget {
  const LessonsPage({super.key});

  @override
  State<LessonsPage> createState() => _LessonsPageState();
}

class _LessonsPageState extends State<LessonsPage> {
  bool _ready = false;
  bool _loading = true;
  String? _error;
  List<ApiCourse> _courses = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_ready) {
      _ready = true;
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final courses = await Repository(AuthScope.of(context).api).courses();
      if (!mounted) return;
      setState(() {
        _courses = courses;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  void _addCourse() {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('添加课程'),
        content: const Text(
          '课程由老师在教师端发布，学生端暂不支持自行添加。\n\n教师端正在建设中，敬请期待。',
          style: AppText.callout,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('知道了')),
        ],
      ),
    );
  }

  /// 真实课程在前（可点），本地示例课程在后（标"未开发"）
  List<CourseEntry> _entries() {
    return [
      for (final c in _courses)
        CourseEntry(title: c.title, subject: '课程', available: true, note: '已开放'),
      for (final c in courseCatalog)
        if (c.available == false) c,
    ];
  }

  Widget _courseArea() {
    if (_loading) {
      return const SoftCard(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(child: CupertinoActivityIndicator(radius: 10)),
      );
    }
    if (_error != null) {
      return SoftCard(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined, color: AppColors.orange),
            const SizedBox(width: 12),
            Expanded(child: Text(_error!, style: AppText.footnote)),
            TextButton(onPressed: _load, child: const Text('重试')),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CourseGrid(
          entries: _entries(),
          onPick: (_) => openLesson(context),
          onAdd: _addCourse,
        ),
        const SizedBox(height: 14),
        Text(
          _courses.isEmpty ? '老师还没有建课程，下面是未开发的示例。' : '灰底的两门课程还没开发，正在准备中。',
          style: AppText.footnote,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final nickname = AiProfileScope.of(context).nickname;

    final flowCard = SoftCard(
      padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 8),
      child: Row(children: [
        const Expanded(child: _Step(icon: CupertinoIcons.doc_text_fill, color: AppColors.teal, label: '智能备课')),
        const Icon(CupertinoIcons.chevron_forward, size: 14, color: AppColors.separator),
        Expanded(child: _Step(icon: CupertinoIcons.mic_fill, color: AppColors.blue, label: '讲给$nickname')),
        const Icon(CupertinoIcons.chevron_forward, size: 14, color: AppColors.separator),
        const Expanded(child: _Step(icon: CupertinoIcons.chart_bar_alt_fill, color: AppColors.green, label: '学习报告')),
      ]),
    );

    final tipCard = SoftCard(
      padding: const EdgeInsets.all(22),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const IconTile(CupertinoIcons.lightbulb_fill, color: AppColors.orange, size: 44),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('怎么讲效果最好', style: AppText.headline.copyWith(fontSize: 16)),
                const SizedBox(height: 8),
                Text(
                  '先写讲解提纲（至少 10 个字），讲的时候多举例；讲完再做独立测验，才算真的学会。',
                  style: AppText.footnote.copyWith(height: 1.55),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return LargeTitleScaffold(
      title: '授课',
      maxContentWidth: 1200,
      wideSingleColumn: true,
      children: [
        flowCard,

        // 老师发布的作业（真接口）
        const SizedBox(height: 18),
        const SectionHeader('我的作业'),
        const SizedBox(height: 12),
        const AssignmentList(),

        // 进行中的讲题
        if (s.sessionActive) ...[
          const SizedBox(height: 18),
          const SectionHeader('进行中'),
          const SizedBox(height: 12),
          SoftCard(
            onTap: () => openLesson(context),
            padding: const EdgeInsets.all(22),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(width: 9, height: 9, decoration: const BoxDecoration(color: AppColors.green, shape: BoxShape.circle)),
                const SizedBox(width: 9),
                Expanded(child: Text('正在教授 ${s.point.title}', style: AppText.headline.copyWith(fontSize: 16))),
                const Pill('继续', color: AppColors.green),
              ]),
              const SizedBox(height: 18),
              SoftProgress(value: s.covered.length / demoConcepts.length, color: AppColors.green),
              const SizedBox(height: 10),
              Text('已讲清 ${s.covered.length}/${demoConcepts.length} 个要点', style: AppText.footnote),
            ]),
          ),
        ],

        const SizedBox(height: 20),
        SectionHeader('课程库', trailing: Text(_courses.isEmpty ? '' : '共 ${_courses.length} 门', style: AppText.caption)),
        const SizedBox(height: 14),
        _courseArea(),

        const SizedBox(height: 24),
        tipCard,
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.color, required this.label});

  final IconData icon;
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      IconTile(icon, color: color, size: 42),
      const SizedBox(height: 9),
      Text(label, style: AppText.caption.copyWith(color: AppColors.label)),
    ]);
  }
}
