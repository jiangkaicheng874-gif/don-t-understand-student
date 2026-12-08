import 'package:flutter/material.dart';

import '../data/api_models.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import 'teacher_analytics.dart';
import 'teacher_assignments.dart';
import 'teacher_experiments.dart';
import 'teacher_repository.dart';
import 'teacher_students.dart';
import 'teacher_ui.dart';

const destinations = [
  ('工作台', Icons.dashboard_outlined),
  ('课程管理', Icons.school_outlined),
  ('作业管理', Icons.assignment_outlined),
  ('学生管理', Icons.groups_outlined),
  ('学情分析', Icons.insights_outlined),
  ('教学实验', Icons.science_outlined),
  ('系统设置', Icons.settings_outlined),
];

class TeacherWorkspace extends StatefulWidget {
  const TeacherWorkspace({super.key, required this.repository});
  final TeacherRepository repository;

  @override
  State<TeacherWorkspace> createState() => _TeacherWorkspaceState();
}

class _TeacherWorkspaceState extends State<TeacherWorkspace> {
  int index = 0;

  void open(Widget page) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final repo = widget.repository;
    return LayoutBuilder(
      builder: (context, size) {
        final expanded = size.maxWidth >= 1000;
        final rail = size.maxWidth >= 700;
        final navigation = NavigationRail(
          extended: expanded,
          selectedIndex: index,
          onDestinationSelected: (value) => setState(() => index = value),
          leading: expanded
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('不懂同学 · 教师端', style: AppText.headline),
                )
              : null,
          destinations: [
            for (final (label, icon) in destinations)
              NavigationRailDestination(icon: Icon(icon), label: Text(label)),
          ],
        );
        return Scaffold(
          drawer: rail
              ? null
              : Drawer(
                  child: SafeArea(
                    child: ListView(
                      children: [
                        for (var i = 0; i < destinations.length; i++)
                          ListTile(
                            title: Text(destinations[i].$1),
                            leading: Icon(destinations[i].$2),
                            selected: i == index,
                            onTap: () {
                              Navigator.pop(context);
                              setState(() => index = i);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
          appBar: AppBar(
            title: Text(destinations[index].$1),
            actions: [
              Text(auth.user!.displayName),
              const SizedBox(width: 16),
              TextButton(onPressed: auth.logout, child: const Text('退出登录')),
              const SizedBox(width: 12),
            ],
          ),
          body: Row(
            children: [
              if (rail) ...[navigation, const VerticalDivider(width: 1)],
              Expanded(
                child: ContentBody(
                  child: KeyedSubtree(
                    key: ValueKey(index),
                    child: switch (index) {
                      0 => Dashboard(
                          repo,
                          () => setState(() => index = 2),
                          open,
                        ),
                      1 => CoursesPage(repo, open),
                      2 => AssignmentsPage(repo, open),
                      3 => ClassesPage(
                          repo,
                          (group) => StudentListPage(repo, group, open),
                          '选择班级',
                        ),
                      4 => ClassesPage(
                          repo,
                          (group) => AnalyticsPage(repo, group, open),
                          '选择班级查看学情',
                        ),
                      5 => ExperimentPage(repo, open),
                      _ => Section(
                          '当前账号',
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('姓名  ${auth.user!.displayName}'),
                              Text('账号  ${auth.user!.username}'),
                              const Text('角色  教师'),
                              SelectableText('教学服务  ${repo.api.baseUrl}'),
                            ],
                          ),
                        ),
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class Dashboard extends StatelessWidget {
  const Dashboard(this.repo, this.goAssignments, this.open, {super.key});
  final TeacherRepository repo;
  final VoidCallback goAssignments;
  final void Function(Widget) open;

  Future<
      ({
        List<ApiCourse> courses,
        List<ApiClass> groups,
        List<ApiAssignment> tasks,
        Set<int> students,
        int assigned,
        int completed,
        int pendingTasks,
        int correct,
        int questions,
      })> load() async {
    final courses = await repo.courses();
    final groups = (await Future.wait(courses.map((c) => repo.classes(c.id))))
        .expand((g) => g)
        .toList();
    final tasks = await repo.assignments();
    final students = (await Future.wait(groups.map((g) => repo.students(g.id))))
        .expand((members) => members.map((s) => s.id))
        .toSet();
    final reports = await Future.wait(tasks.map((a) => repo.report(a.id)));
    final summaries = reports.map((report) => report.summary).toList();
    final attempts = reports
        .expand((r) => r.students)
        .where((s) => s.score != null)
        .toList();
    return (
      courses: courses,
      groups: groups,
      tasks: tasks,
      students: students,
      assigned: summaries.fold(0, (sum, r) => sum + parseInt(r['students'])),
      completed: summaries.fold(
        0,
        (sum, r) => sum + parseInt(r['learning_completed']),
      ),
      pendingTasks: summaries
          .where(
            (summary) =>
                parseInt(summary['students']) >
                parseInt(summary['learning_completed']),
          )
          .length,
      correct: attempts.fold(0, (sum, s) => sum + (s.correct ?? 0)),
      questions: attempts.fold(0, (sum, s) => sum + (s.count ?? 0)),
    );
  }

  @override
  Widget build(BuildContext context) => LoadPanel(
        load: load,
        builder: (data, refresh) {
          final metrics = {
            '负责课程': '${data.courses.length}',
            '班级': '${data.groups.length}',
            '学生人数': '${data.students.length}',
            '已发布作业': '${data.tasks.length}',
            '仍有学生待完成的作业': '${data.pendingTasks}',
            '待完成学生人次': '${data.assigned - data.completed}',
            '作业完成率': data.assigned == 0
                ? '暂无数据'
                : '${percent(100 * data.completed / data.assigned)}（${data.completed}/${data.assigned}）',
            '后测平均正确率（按题）': percent(
              data.questions == 0 ? null : 100 * data.correct / data.questions,
            ),
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Section(
                '教学概况',
                Wrap(
                  spacing: 36,
                  runSpacing: 18,
                  children: [
                    for (final item in metrics.entries)
                      SizedBox(
                        width: 160,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item.key),
                            Text(item.value, style: AppText.title),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              Section(
                '课程与班级',
                data.courses.isEmpty
                    ? const Text('暂无课程')
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final course in data.courses)
                            ListTile(
                              title: Text(course.title),
                              subtitle: Text(
                                data.groups
                                    .where(
                                        (group) => group.courseId == course.id)
                                    .map((group) => group.name)
                                    .join('、'),
                              ),
                            ),
                        ],
                      ),
              ),
              Section(
                '最近发布的作业',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => PublishPage(repo),
                          ),
                        );
                        if (context.mounted) refresh();
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('发布新作业'),
                    ),
                    if (data.tasks.isEmpty)
                      const ListTile(title: Text('暂无已发布作业')),
                    for (final task in data.tasks.take(6))
                      ListTile(
                        title: Text(task.title),
                        subtitle: Text(localDate(task.publishedAt)),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => open(AssignmentPage(repo, task)),
                      ),
                    TextButton(
                      onPressed: goAssignments,
                      child: const Text('查看全部作业'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      );
}

class CoursesPage extends StatelessWidget {
  const CoursesPage(this.repo, this.open, {super.key});
  final TeacherRepository repo;
  final void Function(Widget) open;

  @override
  Widget build(BuildContext context) => LoadPanel(
        load: repo.courses,
        builder: (courses, refresh) => Section(
          '课程',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  final name = await askText(context, '创建课程', '课程名称');
                  if (name != null && context.mounted) {
                    await runAction(context, () async {
                      await repo.createCourse(name);
                      if (context.mounted) refresh();
                    });
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('创建课程'),
              ),
              if (courses.isEmpty) const ListTile(title: Text('暂无课程')),
              for (final course in courses)
                ListTile(
                  title: Text(course.title),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open(
                    DetailPage(course.title, CourseClasses(repo, course, open)),
                  ),
                ),
            ],
          ),
        ),
      );
}

class CourseClasses extends StatelessWidget {
  const CourseClasses(this.repo, this.course, this.open, {super.key});
  final TeacherRepository repo;
  final ApiCourse course;
  final void Function(Widget) open;
  @override
  Widget build(BuildContext context) => LoadPanel(
        load: () => repo.classes(course.id),
        builder: (groups, refresh) => Section(
          '班级',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  final name = await askText(context, '创建班级', '班级名称');
                  if (name != null && context.mounted) {
                    await runAction(context, () async {
                      await repo.createClass(course.id, name);
                      if (context.mounted) refresh();
                    });
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('创建班级'),
              ),
              if (groups.isEmpty) const ListTile(title: Text('暂无班级')),
              for (final group in groups)
                ListTile(
                  title: Text(group.name),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => open(
                    DetailPage(
                      group.name,
                      Column(
                        children: [
                          StudentListPage(repo, group, open),
                          AssignmentsPage(repo, open, classId: group.id),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
}

class ClassesPage extends StatelessWidget {
  const ClassesPage(this.repo, this.content, this.title, {super.key});
  final TeacherRepository repo;
  final Widget Function(ApiClass) content;
  final String title;

  @override
  Widget build(BuildContext context) => LoadPanel(
        load: () async {
          final courses = await repo.courses();
          return (await Future.wait(
            courses.map(
              (course) async => (course.title, await repo.classes(course.id)),
            ),
          ))
              .expand((entry) => entry.$2.map((group) => (entry.$1, group)))
              .toList();
        },
        builder: (groups, _) => Section(
          title,
          groups.isEmpty
              ? const Text('请先在课程管理中创建课程和班级。')
              : Column(
                  children: [
                    for (final (course, group) in groups)
                      ListTile(
                        title: Text(group.name),
                        subtitle: Text(course),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                DetailPage(group.name, content(group)),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      );
}
