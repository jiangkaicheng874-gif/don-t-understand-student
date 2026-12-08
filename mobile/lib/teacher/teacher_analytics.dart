import 'package:flutter/material.dart';

import '../data/api_models.dart';
import 'teacher_repository.dart';
import 'teacher_ui.dart';

class AnalyticsPage extends StatelessWidget {
  const AnalyticsPage(this.repo, this.group, this.open, {super.key});
  final TeacherRepository repo;
  final ApiClass group;
  final void Function(Widget) open;

  @override
  Widget build(BuildContext context) => LoadPanel(
        load: () => repo.classReport(group.id),
        builder: (data, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Section(
              '班级作业学情',
              DesktopTable(
                const ['作业', '完成率', '已交后测', '后测平均正确率', '详情'],
                [for (final assignment in data) _summaryRow(assignment)],
              ),
            ),
            const Section('前测及知识点分析', Text('前测分布、前后测变化、知识点掌握、常见误区和重点关注项待接入。')),
          ],
        ),
      );

  DataRow _summaryRow(Record task) {
    final summary = task['summary'] as Record;
    final count = parseInt(summary['students']);
    final completed = parseInt(summary['learning_completed']);
    return row([
      Text(task['title'] as String),
      Text(
        count == 0
            ? '暂无学生'
            : '${percent(100 * completed / count)}（$completed/$count）',
      ),
      Text('${summary['quiz_completed']}'),
      Text(percent(summary['average_accuracy_percent'] as num?)),
      TextButton(
        onPressed: () => open(
          DetailPage(
            task['title'] as String,
            ResultDistribution(repo, task['assignment_id'] as int),
          ),
        ),
        child: const Text('成绩分布与报告'),
      ),
    ]);
  }
}

class ResultDistribution extends StatelessWidget {
  const ResultDistribution(this.repo, this.id, {super.key});
  final TeacherRepository repo;
  final int id;
  @override
  Widget build(BuildContext context) => LoadPanel(
        load: () => repo.report(id),
        builder: (report, _) {
          final scores =
              report.students.map((s) => s.score).whereType<num>().toList();
          final buckets = [
            ('0–59%', scores.where((s) => s < 60).length),
            ('60–79%', scores.where((s) => s >= 60 && s < 80).length),
            ('80–100%', scores.where((s) => s >= 80).length),
          ];
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Section(
                '后测成绩分布',
                scores.isEmpty
                    ? const Text('暂无后测成绩')
                    : Column(
                        children: [
                          for (final (label, count) in buckets)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                children: [
                                  SizedBox(width: 80, child: Text(label)),
                                  Expanded(
                                    child: LinearProgressIndicator(
                                      value: count / scores.length,
                                      semanticsLabel: '$label，$count 人',
                                    ),
                                  ),
                                  SizedBox(
                                    width: 64,
                                    child: Text(
                                      '$count 人',
                                      textAlign: TextAlign.end,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
              ),
              Section(
                '个人学习报告',
                DesktopTable(
                  const ['学生', '学习状态', '后测正确率', '报告'],
                  [
                    for (final student in report.students)
                      row([
                        Text(student.name),
                        Text(student.completed ? '已完成' : '待完成'),
                        Text(percent(student.score)),
                        TextButton(
                          onPressed: () => showStudentReport(context, student),
                          child: const Text('查看报告'),
                        ),
                      ]),
                  ],
                ),
              ),
            ],
          );
        },
      );
}
