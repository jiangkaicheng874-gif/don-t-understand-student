import 'package:flutter/material.dart';

import '../data/api_models.dart';
import 'teacher_repository.dart';
import 'teacher_ui.dart';

class ExperimentPage extends StatelessWidget {
  const ExperimentPage(this.repo, this.open, {super.key});
  final TeacherRepository repo;
  final void Function(Widget) open;
  @override
  Widget build(BuildContext context) => LoadPanel(
        load: repo.assignments,
        builder: (tasks, _) => Section(
          '作业关联教学实验',
          tasks.isEmpty
              ? const Text('发布作业后可配置教学实验。')
              : Column(
                  children: [
                    for (final task in tasks)
                      ListTile(
                        title: Text(task.title),
                        subtitle: const Text('普通学习组 / 反向教学组'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => open(
                          DetailPage(task.title, ExperimentDetail(repo, task)),
                        ),
                      ),
                  ],
                ),
        ),
      );
}

class ExperimentDetail extends StatelessWidget {
  const ExperimentDetail(this.repo, this.task, {super.key});
  final TeacherRepository repo;
  final ApiAssignment task;

  @override
  Widget build(BuildContext context) => LoadPanel(
        load: () => (
          repo.experiment(task.id),
          repo.students(task.classId),
          repo.report(task.id),
        ).wait,
        builder: (value, refresh) {
          final (experiment, members, report) = value;
          final rawGroups = experiment?['groups'] as Record? ?? {};
          final groups = <int, String>{
            for (final mode in ['regular', 'teaching'])
              for (final id in (rawGroups[mode] as List? ?? []).cast<int>())
                id: mode,
          };
          final statistics = experiment?['statistics'] as Record? ?? {};
          final difference =
              experiment?['teaching_minus_regular_percentage_points'] as num?;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Section(
                '实验分组',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (experiment == null) const Text('当前作业尚未配置实验。'),
                    if (members.isEmpty)
                      const Text('班级暂无可分组学生。')
                    else
                      FilledButton(
                        onPressed: () async {
                          final saved = await showDialog<bool>(
                            context: context,
                            barrierDismissible: false,
                            builder: (_) =>
                                GroupsDialog(repo, task.id, members, groups),
                          );
                          if (saved == true && context.mounted) refresh();
                        },
                        child: const Text('配置分组'),
                      ),
                    DesktopTable(
                      const ['学生', '实验组'],
                      [
                        for (final member in members)
                          row([
                            Text(member.displayName),
                            Text(switch (groups[member.id]) {
                              'regular' => '普通学习组',
                              'teaching' => '反向教学组',
                              _ => '未分组',
                            }),
                          ]),
                      ],
                    ),
                  ],
                ),
              ),
              if (experiment != null)
                Section(
                  '组间学习效果',
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DesktopTable(
                        const ['组别', '已完成学习', '平均学习时长', '已完成后测', '后测正确率'],
                        [
                          for (final mode in ['regular', 'teaching'])
                            _experimentRow(
                              mode,
                              statistics[mode] as Record?,
                              report,
                            ),
                        ],
                      ),
                      Text(
                        difference == null
                            ? '两组均提交后测后显示正确率差。'
                            : '反向教学组减普通学习组  ${difference.toStringAsFixed(1)} 个百分点',
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      );

  DataRow _experimentRow(
    String mode,
    Record? statistics,
    AssignmentReport report,
  ) {
    final completed =
        report.students.where((s) => s.mode == mode && s.completed).toList();
    final average = completed.isEmpty
        ? null
        : completed.fold<int>(0, (sum, s) => sum + s.seconds) /
            completed.length;
    return row([
      Text(mode == 'regular' ? '普通学习组' : '反向教学组'),
      Text(
        '${statistics?['learning_completed'] ?? 0} / ${statistics?['students'] ?? 0}',
      ),
      Text(average == null ? '暂无记录' : '${average.toStringAsFixed(0)} 秒'),
      Text('${statistics?['quiz_completed'] ?? 0}'),
      Text(percent(statistics?['average_accuracy_percent'] as num?)),
    ]);
  }
}

class GroupsDialog extends StatefulWidget {
  const GroupsDialog(
    this.repo,
    this.id,
    this.members,
    this.initial, {
    super.key,
  });
  final TeacherRepository repo;
  final int id;
  final List<ApiUser> members;
  final Map<int, String> initial;

  @override
  State<GroupsDialog> createState() => _GroupsDialogState();
}

class _GroupsDialogState extends State<GroupsDialog> {
  late final groups = Map<int, String>.of(widget.initial);
  bool saving = false;
  String? error;

  Future<void> save() async {
    if (groups.length != widget.members.length) {
      setState(() => error = '请为所有学生分组。');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.repo.saveExperiment(widget.id, {
        for (final mode in ['regular', 'teaching'])
          mode: groups.entries
              .where((s) => s.value == mode)
              .map((s) => s.key)
              .toList(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (problem) {
      if (mounted) setState(() => error = problem.toString());
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('配置实验分组'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final member in widget.members)
                  ListTile(
                    title: Text(member.displayName),
                    trailing: DropdownButton<String>(
                      value: groups[member.id],
                      hint: const Text('选择组别'),
                      items: const [
                        DropdownMenuItem(
                            value: 'regular', child: Text('普通学习组')),
                        DropdownMenuItem(
                            value: 'teaching', child: Text('反向教学组')),
                      ],
                      onChanged: saving
                          ? null
                          : (value) =>
                              setState(() => groups[member.id] = value!),
                    ),
                  ),
                if (error != null)
                  Text(
                    error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: saving ? null : () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
              onPressed: saving ? null : save, child: const Text('保存分组')),
        ],
      );
}
