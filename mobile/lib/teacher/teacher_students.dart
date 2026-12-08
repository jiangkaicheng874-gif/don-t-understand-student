import 'package:flutter/material.dart';

import '../data/api_models.dart';
import 'teacher_repository.dart';
import 'teacher_ui.dart';

class StudentListPage extends StatefulWidget {
  const StudentListPage(this.repo, this.group, this.open, {super.key});
  final TeacherRepository repo;
  final ApiClass group;
  final void Function(Widget) open;

  @override
  State<StudentListPage> createState() => _StudentListPageState();
}

class _StudentListPageState extends State<StudentListPage> {
  String query = '';
  String filter = '全部';
  bool descending = false;

  Future<({List<ApiUser> students, List<AssignmentReport> reports})>
      load() async {
    final repo = widget.repo;
    final id = widget.group.id;
    final (students, tasks) = await (
      repo.students(id),
      repo.assignments(classId: id),
    ).wait;
    return (
      students: students,
      reports: await Future.wait(tasks.map((a) => repo.report(a.id))),
    );
  }

  @override
  Widget build(BuildContext context) => LoadPanel(
        load: load,
        builder: (data, refresh) {
          final needle = query.trim().toLowerCase();
          final completed = <int, int>{};
          for (final report in data.reports) {
            for (final student in report.students.where((s) => s.completed)) {
              completed.update(student.id, (count) => count + 1,
                  ifAbsent: () => 1);
            }
          }
          final students = data.students.where((s) {
            final count = completed[s.id] ?? 0;
            return (s.displayName.toLowerCase().contains(needle) ||
                    s.username.toLowerCase().contains(needle)) &&
                switch (filter) {
                  '已完成全部' =>
                    data.reports.isNotEmpty && count == data.reports.length,
                  '有待完成' => count < data.reports.length,
                  _ => true,
                };
          }).toList()
            ..sort(
              (a, b) => descending
                  ? b.displayName.compareTo(a.displayName)
                  : a.displayName.compareTo(b.displayName),
            );

          return Section(
            '班级学生',
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 230,
                      child: TextFormField(
                        initialValue: query,
                        decoration: const InputDecoration(
                          labelText: '搜索姓名或账号',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (value) => setState(() => query = value),
                      ),
                    ),
                    DropdownButton<String>(
                      value: filter,
                      items: [
                        for (final value in ['全部', '已完成全部', '有待完成'])
                          DropdownMenuItem(value: value, child: Text(value)),
                      ],
                      onChanged: (value) => setState(() => filter = value!),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => descending = !descending),
                      icon: Icon(
                        descending ? Icons.arrow_downward : Icons.arrow_upward,
                      ),
                      label: const Text('姓名排序'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final username =
                            await askText(context, '添加已有学生', '学生账号');
                        if (username != null && context.mounted) {
                          await runAction(context, () async {
                            await widget.repo.enroll(widget.group.id, username);
                            if (context.mounted) refresh();
                          });
                        }
                      },
                      icon: const Icon(Icons.person_add_outlined),
                      label: const Text('添加学生'),
                    ),
                  ],
                ),
                DesktopTable(
                  const ['学生姓名', '账号', '已完成作业'],
                  [
                    for (final student in students)
                      row([
                        TextButton(
                          onPressed: () => widget.open(
                            DetailPage(
                              student.displayName,
                              StudentDetail(
                                  widget.repo, widget.group.id, student),
                            ),
                          ),
                          child: Text(student.displayName),
                        ),
                        Text(student.username),
                        Text(
                          '${completed[student.id] ?? 0} / ${data.reports.length}',
                        ),
                      ]),
                  ],
                ),
              ],
            ),
          );
        },
      );
}

class StudentDetail extends StatelessWidget {
  const StudentDetail(this.repo, this.classId, this.student, {super.key});
  final TeacherRepository repo;
  final int classId;
  final ApiUser student;

  @override
  Widget build(BuildContext context) => LoadPanel(
        load: () async {
          final tasks = await repo.assignments(classId: classId);
          return Future.wait(
            tasks.map((task) async {
              final (report, progress) = await (
                repo.report(task.id),
                repo.progress(task.id),
              ).wait;
              return (
                task.title,
                report.students.where((s) => s.id == student.id).firstOrNull,
                progress.where((s) => s.studentId == student.id).firstOrNull,
              );
            }),
          );
        },
        builder: (reports, _) => Section(
          '个人学习详情',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('账号  ${student.username}'),
              const Text('认知前测、初始认知水平及完整教学记录待接入。'),
              DesktopTable(
                const ['作业', '学习状态', '学习时长', '讲题轮数', '后测', '报告'],
                [
                  for (final (title, report, progress) in reports)
                    if (report != null)
                      row([
                        Text(title),
                        Text(
                          progress?.statusLabel ??
                              (report.completed ? '已完成' : '未完成'),
                        ),
                        Text('${report.seconds} 秒'),
                        Text('${report.turns}'),
                        Text(percent(report.score)),
                        TextButton(
                          onPressed: () => showStudentReport(context, report,
                              assignment: title),
                          child: const Text('查看报告'),
                        ),
                      ]),
                ],
              ),
            ],
          ),
        ),
      );
}
