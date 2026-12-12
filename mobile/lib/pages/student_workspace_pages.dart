import 'package:flutter/material.dart';

import '../data/api_models.dart';
import '../data/repository.dart';
import '../data/student_workspace.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/xiaozhi.dart';
import 'prep_page.dart';
import 'report_page.dart';
import 'student_task_page.dart';
import 'teach_page.dart';

String workspaceDate(DateTime? time) {
  if (time == null) return '未设置截止时间';
  String two(int value) => value.toString().padLeft(2, '0');
  return '${time.year}.${two(time.month)}.${two(time.day)} ${two(time.hour)}:${two(time.minute)}';
}

Future<void> openStudentActivity(BuildContext context, StudentActivity activity,
    {StudentTask? task}) async {
  await openStudentSession(context, activity.id, activity.title,
      ended: activity.ended, task: task);
}

Future<void> openStudentSession(BuildContext context, int id, String title,
    {required bool ended, StudentTask? task}) async {
  final state = AppScope.of(context);
  try {
    await state.openSavedSession(
        {'id': id, 'title': title, 'status': ended ? 'completed' : 'active'});
    if (!context.mounted) return;
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) =>
                ended ? ReportPage(task: task) : TeachPage(task: task)));
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$error')));
    }
  }
}

Future<void> openFreeTeaching(BuildContext context) => Navigator.push<void>(
    context,
    MaterialPageRoute(
        builder: (_) => PrepPage(free: AppScope.of(context).onlineTeaching)));

class StudentWorkspacePage extends StatelessWidget {
  const StudentWorkspacePage(
      {super.key,
      required this.space,
      required this.tab,
      required this.snapshot,
      required this.refresh});

  final LearningSpace space;
  final int tab;
  final AsyncSnapshot<StudentWorkspace> snapshot;
  final VoidCallback refresh;

  Future<void> _visit(Future<void> route) async {
    await route;
    refresh();
  }

  void _task(BuildContext context, StudentTask task, ApiCourse? course) =>
      _visit(Navigator.push<void>(
          context,
          MaterialPageRoute(
              builder: (_) => StudentTaskPage(initial: task, course: course))));

  List<Widget> _tasks(BuildContext context, StudentWorkspace data,
          Iterable<StudentTask> items) =>
      [
        for (final task in items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.md),
            child: StudentTaskCard(
                task: task,
                course: data.course(task.assignment.courseId),
                onAction: () => _task(
                    context, task, data.course(task.assignment.courseId))),
          ),
      ];

  Widget _activityList(BuildContext context, List<StudentActivity> records,
      StudentWorkspace data, String empty) {
    if (records.isEmpty) return AppNotice(empty);
    return InsetGroup(children: [
      for (final record in records)
        GroupRow(
          leading: IconTile(record.ended
              ? Icons.description_outlined
              : Icons.play_arrow_outlined),
          title: record.title,
          subtitle:
              '${record.ended ? '授课已结束' : '可继续'} · ${workspaceDate(record.date)}',
          onTap: () => _visit(openStudentActivity(context, record,
              task: data.task(record.assignmentId))),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final campus = space == LearningSpace.campus;
    final data = snapshot.data ?? StudentWorkspace.empty;
    final records = data.records(space);
    final active = records.where((record) => !record.ended).toList();
    final ended = records.where((record) => record.ended).toList();
    final loaded = snapshot.hasData && !snapshot.hasError;
    final title = switch (tab) {
      0 => campus ? '学习工作台' : '我的学习',
      1 => space.tab,
      _ => '学情'
    };
    final status = snapshot.hasError
        ? AppNotice('${snapshot.error}',
            error: true,
            action: TextButton(onPressed: refresh, child: const Text('重试')))
        : const LinearProgressIndicator();
    void free() => _visit(openFreeTeaching(context));
    final List<Widget> contents;
    List<Widget>? side;

    if (tab == 0 && campus) {
      contents = [
        Text(space.label, style: AppText.footnote),
        if (loaded)
          _TaskOverview(tasks: data.tasks)
        else
          Padding(
              padding: const EdgeInsets.only(top: AppSpace.md), child: status),
        const SectionHeader('教师任务'),
        if (loaded && data.tasks.isEmpty) const AppNotice('老师发布任务后会显示在这里。'),
        ..._tasks(context, data, data.tasks.take(6)),
        if (data.tasks.length > 6)
          TextButton(
              onPressed: () => state.selectTab(1),
              child: const Text('查看全部课程任务')),
        const SizedBox(height: AppSpace.md),
        Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
                onPressed: free,
                icon: const Icon(Icons.edit_note_outlined),
                label: const Text('自由讲题'))),
        const Text('自由讲题保存到个人学习空间。', style: AppText.footnote),
      ];
    } else if (tab == 0) {
      final action = SoftCard(
        color: AppColors.brandTint,
        padding: const EdgeInsets.all(AppSpace.section),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Expanded(child: Text('讲给小知听', style: AppText.title)),
            XiaozhiImage(height: 78, width: 78),
          ]),
          const SizedBox(height: AppSpace.md),
          Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
            FilledButton.icon(
                onPressed: free,
                icon: const Icon(Icons.edit_note_outlined),
                label: Text(state.onlineTeaching ? '开始自由讲题' : '开始本地讲题演示')),
            if (active.isNotEmpty)
              OutlinedButton(
                  onPressed: () =>
                      _visit(openStudentActivity(context, active.first)),
                  child: const Text('继续上次学习')),
          ]),
        ]),
      );
      final history = [
        SectionHeader('最近学习记录',
            trailing: TextButton(
                onPressed: () => state.selectTab(2),
                child: const Text('个人学习报告'))),
        if (loaded)
          _activityList(context, records.take(4).toList(), data, '还没有自主学习记录。')
        else
          status,
      ];
      contents = [
        Text(space.label, style: AppText.footnote),
        const SizedBox(height: AppSpace.sm),
        action,
        ...history
      ];
      side = history;
    } else if (tab == 1 && campus) {
      contents = [
        if (!loaded)
          status
        else if (data.courses.isEmpty)
          const AppNotice('目前没有已加入的课程。')
        else
          InsetGroup(children: [
            for (final course in data.courses)
              GroupRow(
                leading: const IconTile(Icons.menu_book_outlined),
                title: course.title,
                subtitle: course.teacherName,
                onTap: () => _visit(Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                        builder: (_) =>
                            _StudentCoursePage(course: course, data: data)))),
              ),
          ]),
      ];
    } else if (tab == 1) {
      contents = [
        Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
                onPressed: free,
                child: Text(state.onlineTeaching ? '开始自由讲题' : '开始本地讲题演示'))),
        const SectionHeader('进行中的主题'),
        if (loaded)
          _activityList(context, active, data, '暂无进行中的自主学习。')
        else
          status,
        const SectionHeader('历史主题'),
        if (loaded) _activityList(context, ended, data, '暂无已结束的自主学习。'),
      ];
    } else {
      contents = [
        Text(campus ? '课程学习与教学记录' : '自主学习与复习记录', style: AppText.headline),
        const SizedBox(height: AppSpace.md),
        if (loaded)
          _activityList(context, ended, data, '还没有新的学习报告')
        else
          status,
        if (campus && loaded && data.tasks.any((task) => task.phase.ended)) ...[
          const SectionHeader('任务报告'),
          ..._tasks(
              context, data, data.tasks.where((task) => task.phase.ended)),
        ],
        const SizedBox(height: AppSpace.lg),
        Text(campus ? '课程评分、知识薄弱点及前后测采用教师任务实际数据。' : '可打开讲题记录查看评价与复习反馈。',
            style: AppText.footnote),
        if (tab == 2 &&
            loaded &&
            data.activities.any((record) => record.space == null))
          const AppNotice('部分记录缺少空间信息。更新教学服务器后可按空间查看。'),
      ];
    }

    return LargeTitleScaffold(
      title: title,
      trailing: state.onlineTeaching
          ? IconButton(
              tooltip: '刷新',
              onPressed: refresh,
              icon: const Icon(Icons.refresh))
          : null,
      children: contents,
      wideLeft: side == null ? null : contents.take(3).toList(),
      wideRight: side,
      maxContentWidth: campus && tab == 0 || side != null
          ? AppLayout.content
          : AppLayout.reading,
    );
  }
}

class _TaskOverview extends StatelessWidget {
  const _TaskOverview({required this.tasks});
  final List<StudentTask> tasks;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: AppSpace.md),
        child: SoftCard(
            child: Row(children: [
          for (final (label, count) in [
            (
              '待完成',
              tasks.where((task) => task.phase == TaskPhase.notStarted).length
            ),
            ('进行中', tasks.where((task) => task.phase.inProgress).length),
            ('授课结束', tasks.where((task) => task.phase.ended).length),
          ])
            Expanded(
                child: Column(children: [
              Text('$count', style: AppText.number),
              const SizedBox(height: AppSpace.xs),
              Text(label, textAlign: TextAlign.center, style: AppText.footnote),
            ])),
        ])),
      );
}

class StudentTaskCard extends StatelessWidget {
  const StudentTaskCard(
      {super.key, required this.task, this.course, required this.onAction});
  final StudentTask task;
  final ApiCourse? course;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => SoftCard(
        padding: const EdgeInsets.all(AppSpace.lg),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(course?.title ?? '教师任务', style: AppText.footnote),
          const SizedBox(height: AppSpace.xs),
          Text(task.assignment.title, style: AppText.headline),
          const SizedBox(height: AppSpace.xs),
          Text('${workspaceDate(task.assignment.dueAt)} · ${task.phase.label}',
              style: AppText.footnote),
          const SizedBox(height: AppSpace.md),
          TaskSteps(phase: task.phase),
          const SizedBox(height: AppSpace.md),
          Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                  onPressed: onAction, child: Text(task.phase.action))),
        ]),
      );
}

class TaskSteps extends StatelessWidget {
  const TaskSteps({super.key, required this.phase});
  final TaskPhase phase;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final (index, label) in ['备课', '授课', '评价'].indexed)
          Expanded(
              child: Semantics(
            selected: index == phase.step,
            child: Row(children: [
              Icon(
                  index < phase.step
                      ? Icons.check_circle_outline
                      : index == phase.step
                          ? Icons.radio_button_checked
                          : Icons.circle_outlined,
                  size: 16,
                  color: index <= phase.step
                      ? AppColors.blue
                      : AppColors.secondary),
              const SizedBox(width: AppSpace.xs),
              Flexible(child: Text(label, style: AppText.caption)),
            ]),
          )),
      ]);
}

class _StudentCoursePage extends StatefulWidget {
  const _StudentCoursePage({required this.course, required this.data});
  final ApiCourse course;
  final StudentWorkspace data;
  @override
  State<_StudentCoursePage> createState() => _StudentCoursePageState();
}

class _StudentCoursePageState extends State<_StudentCoursePage> {
  Future<List<ApiClass>>? _classes;
  Future<StudentWorkspace>? _data;

  Repository get _repo => Repository(AuthScope.of(context).api);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _classes ??= _repo.classes(widget.course.id);
  }

  void _reload() {
    final data = StudentWorkspace.load(_repo);
    setState(() {
      _data = data;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('课程详情')),
        body: SafeArea(
            child: AppContent(
          width: AppLayout.reading,
          child: FutureBuilder<StudentWorkspace>(
            future: _data,
            initialData: widget.data,
            builder: (context, snapshot) {
              final data = snapshot.data ?? widget.data;
              final tasks = data.tasks.where(
                  (task) => task.assignment.courseId == widget.course.id);
              final records = data.records(LearningSpace.campus).where(
                  (record) =>
                      record.courseId == widget.course.id && record.ended);
              return ListView(
                padding: EdgeInsets.all(AppLayout.pageInset(context)),
                children: [
                  Text(widget.course.title, style: AppText.title),
                  const SizedBox(height: AppSpace.sm),
                  Text('任课教师 · ${widget.course.teacherName ?? '暂未提供'}',
                      style: AppText.footnote),
                  FutureBuilder<List<ApiClass>>(
                      future: _classes,
                      builder: (context, classes) {
                        if (classes.hasError)
                          return AppNotice('${classes.error}',
                              error: true,
                              action: TextButton(
                                  onPressed: () {
                                    final classes =
                                        _repo.classes(widget.course.id);
                                    setState(() {
                                      _classes = classes;
                                    });
                                  },
                                  child: const Text('重试')));
                        if (!classes.hasData)
                          return const LinearProgressIndicator();
                        return Text(
                            '已加入班级 · ${classes.data!.map((item) => item.name).join('、')}',
                            style: AppText.footnote);
                      }),
                  if (snapshot.hasError)
                    AppNotice('${snapshot.error}',
                        error: true,
                        action: TextButton(
                            onPressed: _reload, child: const Text('重试'))),
                  for (final (title, complete) in [
                    ('待完成任务', false),
                    ('已结束授课的任务', true)
                  ]) ...[
                    SectionHeader(title),
                    if (!tasks.any((task) => task.phase.ended == complete))
                      const AppNotice('暂无记录。'),
                    for (final task
                        in tasks.where((task) => task.phase.ended == complete))
                      Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.md),
                          child: StudentTaskCard(
                              task: task,
                              course: widget.course,
                              onAction: () async {
                                await Navigator.push<void>(
                                    context,
                                    MaterialPageRoute(
                                        builder: (_) => StudentTaskPage(
                                            initial: task,
                                            course: widget.course)));
                                if (mounted) _reload();
                              })),
                  ],
                  const SectionHeader('历史学习记录'),
                  if (records.isEmpty) const AppNotice('这门课暂无已结束的授课记录。'),
                  for (final record in records)
                    ListTile(
                        title: Text(record.title),
                        subtitle: Text(workspaceDate(record.date)),
                        onTap: () => openStudentActivity(context, record,
                            task: data.task(record.assignmentId))),
                ],
              );
            },
          ),
        )),
      );
}
