import 'package:flutter/material.dart';

import '../data/api_models.dart';
import 'teacher_repository.dart';
import 'teacher_ui.dart';

class AssignmentsPage extends StatelessWidget {
  const AssignmentsPage(this.repo, this.open, {super.key, this.classId});
  final TeacherRepository repo;
  final void Function(Widget) open;
  final int? classId;

  @override
  Widget build(BuildContext context) => LoadPanel(
        load: () => repo.assignments(classId: classId),
        builder: (tasks, refresh) => Section(
          '教学作业',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  await Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PublishPage(repo, classId: classId),
                    ),
                  );
                  if (context.mounted) refresh();
                },
                icon: const Icon(Icons.add),
                label: const Text('发布作业'),
              ),
              DesktopTable(
                const ['作业', '发布时间', '截止时间'],
                [
                  for (final task in tasks)
                    row([
                      TextButton(
                        onPressed: () => open(AssignmentPage(repo, task)),
                        child: Text(task.title),
                      ),
                      Text(localDate(task.publishedAt)),
                      Text(localDate(task.dueAt)),
                    ]),
                ],
              ),
            ],
          ),
        ),
      );
}

class AssignmentPage extends StatelessWidget {
  const AssignmentPage(this.repo, this.task, {super.key});
  final TeacherRepository repo;
  final ApiAssignment task;

  @override
  Widget build(BuildContext context) => DetailPage(
        task.title,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LoadPanel(
              load: () => repo.assignment(task.id),
              builder: (data, _) => Section(
                '作业信息',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(data.question),
                    if (data.requirements.isNotEmpty)
                      Text('教学要求  ${data.requirements}'),
                    if (data.knowledgePointId case final String knowledge)
                      Text('知识点  $knowledge'),
                    Text('截止  ${localDate(data.dueAt)}'),
                  ],
                ),
              ),
            ),
            Section(
              '测验配置',
              Wrap(
                spacing: 16,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('认知前测待接入'),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => QuizPage(repo, task.id),
                      ),
                    ),
                    child: const Text('配置教学后独立测验'),
                  ),
                ],
              ),
            ),
            LoadPanel(
              load: () async =>
                  (await repo.progress(task.id), await repo.report(task.id)),
              builder: (result, _) {
                final reports = {
                  for (final student in result.$2.students) student.id: student,
                };
                return Section(
                  '学生完成情况',
                  DesktopTable(
                    const ['学生', '学习阶段', '备课保存时间', '后测正确率', '学习报告'],
                    [
                      for (final progress in result.$1)
                        row([
                          Text(progress.displayName),
                          Text(
                            progress.status == 'in_progress'
                                ? '学习中'
                                : progress.statusLabel,
                          ),
                          Text(localDate(progress.planUpdatedAt)),
                          Text(percent(reports[progress.studentId]?.score)),
                          if (reports[progress.studentId]
                              case final StudentReport report)
                            TextButton(
                              onPressed: () =>
                                  showStudentReport(context, report),
                              child: const Text('查看报告'),
                            )
                          else
                            const Text('暂无报告'),
                        ]),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      );
}

class PublishPage extends StatefulWidget {
  const PublishPage(this.repo, {super.key, this.classId});
  final TeacherRepository repo;
  final int? classId;

  @override
  State<PublishPage> createState() => _PublishPageState();
}

class _PublishPageState extends State<PublishPage> {
  final form = GlobalKey<FormState>();
  final title = TextEditingController();
  final question = TextEditingController();
  final requirements = TextEditingController();
  final knowledge = TextEditingController();
  final quiz = GlobalKey<_QuizEditorState>();
  DateTime? due;
  ApiCourse? course;
  ApiClass? group;
  ApiAssignment? published;
  bool busy = false;
  bool includeQuiz = false;
  String? error;

  @override
  void dispose() {
    for (final controller in [title, question, requirements, knowledge]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> chooseDue() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: due ?? now,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(now.year + 3),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: due == null
          ? const TimeOfDay(hour: 22, minute: 0)
          : TimeOfDay.fromDateTime(due!),
    );
    if (time != null && mounted) {
      setState(
        () => due = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        ),
      );
    }
  }

  Future<void> submit() async {
    if (busy || !form.currentState!.validate()) return;
    if (published == null && group == null) {
      setState(() => error = '请选择要发布到的班级。');
      return;
    }
    if (due != null && published == null && !due!.isAfter(DateTime.now())) {
      setState(() => error = '截止时间必须晚于当前时间。');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final questions = includeQuiz ? quiz.currentState!.readQuestions() : null;
      final task = published ??
          await widget.repo.publish(
            classId: group!.id,
            title: title.text.trim(),
            question: question.text.trim(),
            requirements: requirements.text.trim(),
            knowledge: knowledge.text.trim(),
            due: due,
          );
      if (!mounted) return;
      setState(() => published = task);
      if (questions != null) {
        await widget.repo.saveQuestions(task.id, questions);
      }
      if (mounted) Navigator.pop(context);
    } catch (problem) {
      if (mounted) setState(() => error = problem.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget field(
    TextEditingController controller,
    String label,
    int limit, {
    bool required = false,
    int lines = 1,
  }) =>
      Padding(
        padding: const EdgeInsets.only(top: 14),
        child: TextFormField(
          controller: controller,
          enabled: !busy && published == null,
          maxLength: limit,
          maxLines: lines,
          decoration: InputDecoration(labelText: label),
          validator: (text) =>
              required && text!.trim().isEmpty ? '请填写$label' : null,
        ),
      );

  @override
  Widget build(BuildContext context) => DetailPage(
        '发布作业',
        Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Section(
                '作业信息',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (published case final ApiAssignment task)
                      Text('作业已发布（编号 ${task.id}）。可在此继续保存后测题库。')
                    else
                      LoadPanel(
                        showRefresh: false,
                        load: () async {
                          final courses = await widget.repo.courses();
                          return Future.wait(
                            courses.map(
                              (c) async => (c, await widget.repo.classes(c.id)),
                            ),
                          );
                        },
                        builder: (courses, _) {
                          final selectedCourse = course ??
                              courses
                                  .where(
                                    (entry) => entry.$2
                                        .any((g) => g.id == widget.classId),
                                  )
                                  .firstOrNull
                                  ?.$1;
                          final classes = courses
                                  .where(
                                    (entry) =>
                                        entry.$1.id == selectedCourse?.id,
                                  )
                                  .firstOrNull
                                  ?.$2 ??
                              [];
                          final selectedGroup = group ??
                              classes
                                  .where((g) => g.id == widget.classId)
                                  .firstOrNull;
                          return Column(
                            children: [
                              DropdownButtonFormField<int>(
                                initialValue: selectedCourse?.id,
                                decoration:
                                    const InputDecoration(labelText: '课程'),
                                items: courses
                                    .map(
                                      (c) => DropdownMenuItem(
                                        value: c.$1.id,
                                        child: Text(c.$1.title),
                                      ),
                                    )
                                    .toList(),
                                onChanged: busy
                                    ? null
                                    : (id) => setState(() {
                                          course = courses
                                              .firstWhere((c) => c.$1.id == id)
                                              .$1;
                                          group = null;
                                        }),
                                validator: (id) => id == null ? '请选择课程' : null,
                              ),
                              const SizedBox(height: 12),
                              DropdownButtonFormField<int>(
                                key: ValueKey(selectedCourse?.id),
                                initialValue: selectedGroup?.id,
                                decoration:
                                    const InputDecoration(labelText: '班级'),
                                items: classes
                                    .map(
                                      (g) => DropdownMenuItem(
                                        value: g.id,
                                        child: Text(g.name),
                                      ),
                                    )
                                    .toList(),
                                onChanged: busy
                                    ? null
                                    : (id) => setState(
                                          () => group = classes.firstWhere(
                                            (g) => g.id == id,
                                          ),
                                        ),
                                onSaved: (id) => group = classes
                                    .where((g) => g.id == id)
                                    .firstOrNull,
                                validator: (id) => id == null ? '请选择班级' : null,
                              ),
                            ],
                          );
                        },
                      ),
                    field(title, '作业标题', 120, required: true),
                    field(question, '原题内容', 2000, required: true, lines: 4),
                    field(knowledge, '知识点标识', 80),
                    field(requirements, '教学目标与要求', 2000, lines: 3),
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed:
                              busy || published != null ? null : chooseDue,
                          child: const Text('选择截止时间'),
                        ),
                        Text(localDate(due)),
                        if (due != null && published == null)
                          IconButton(
                            onPressed:
                                busy ? null : () => setState(() => due = null),
                            tooltip: '清除截止时间',
                            icon: const Icon(Icons.clear),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              Section(
                '测验配置',
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('认知前测待接入'),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('配置教学后独立测验'),
                      value: includeQuiz,
                      onChanged: busy || published != null
                          ? null
                          : (value) => setState(() => includeQuiz = value),
                    ),
                    if (includeQuiz) _QuizEditor(key: quiz, enabled: !busy),
                  ],
                ),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton(
                  onPressed: busy
                      ? null
                      : () {
                          form.currentState?.save();
                          submit();
                        },
                  child: Text(
                    busy
                        ? '正在保存…'
                        : published == null
                            ? '发布作业'
                            : '重试保存后测',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

class QuizPage extends StatelessWidget {
  const QuizPage(this.repo, this.id, {super.key});
  final TeacherRepository repo;
  final int id;
  @override
  Widget build(BuildContext context) => DetailPage(
        '配置独立测验',
        LoadPanel(
          load: () => repo.questions(id),
          showRefresh: false,
          builder: (questions, _) => QuizForm(repo, id, questions),
        ),
      );
}

class QuizForm extends StatefulWidget {
  const QuizForm(this.repo, this.id, this.questions, {super.key});
  final TeacherRepository repo;
  final int id;
  final List<QuizQuestion> questions;
  @override
  State<QuizForm> createState() => _QuizFormState();
}

class _QuizFormState extends State<QuizForm> {
  final editor = GlobalKey<_QuizEditorState>();
  bool saving = false;

  Future<void> save() async {
    setState(() => saving = true);
    await runAction(context, () async {
      await widget.repo.saveQuestions(
        widget.id,
        editor.currentState!.readQuestions(),
      );
      if (mounted) Navigator.pop(context);
    });
    if (mounted) setState(() => saving = false);
  }

  @override
  Widget build(BuildContext context) => Section(
        '后测单选题',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('有学生开始测验后，题库将锁定。单题知识点和认知维度待接入。'),
            _QuizEditor(
                key: editor, initial: widget.questions, enabled: !saving),
            FilledButton(
              onPressed: saving ? null : save,
              child: const Text('保存题库'),
            ),
          ],
        ),
      );
}

class _QuizEditor extends StatefulWidget {
  const _QuizEditor({super.key, this.initial = const [], this.enabled = true});
  final List<QuizQuestion> initial;
  final bool enabled;
  @override
  State<_QuizEditor> createState() => _QuizEditorState();
}

class _QuizEditorState extends State<_QuizEditor> {
  late final List<_QuestionDraft> _drafts =
      widget.initial.map(_QuestionDraft.new).toList();

  List<QuizQuestion> readQuestions() {
    if (_drafts.isEmpty) throw const FormatException('请添加至少一道后测题。');
    return [
      for (var index = 0; index < _drafts.length; index++)
        _drafts[index].read(index + 1),
    ];
  }

  @override
  void dispose() {
    for (final draft in _drafts) {
      draft.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (index, draft) in _drafts.indexed)
            Padding(
              key: ObjectKey(draft),
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text('第 ${index + 1} 题'),
                      IconButton(
                        tooltip: '删除题目',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: !widget.enabled
                            ? null
                            : () {
                                setState(() => _drafts.remove(draft));
                                WidgetsBinding.instance.addPostFrameCallback(
                                  (_) => draft.dispose(),
                                );
                              },
                      ),
                    ],
                  ),
                  TextField(
                    controller: draft.prompt,
                    enabled: widget.enabled,
                    maxLength: 600,
                    decoration: const InputDecoration(labelText: '题干'),
                  ),
                  for (final (option, controller) in draft.options.indexed)
                    Padding(
                      key: ObjectKey(controller),
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: controller,
                              enabled: widget.enabled,
                              maxLength: 240,
                              decoration: InputDecoration(
                                labelText: '选项 ${option + 1}',
                              ),
                            ),
                          ),
                          if (draft.options.length > 2)
                            IconButton(
                              tooltip: '删除选项',
                              icon: const Icon(Icons.remove_circle_outline),
                              onPressed: !widget.enabled
                                  ? null
                                  : () {
                                      setState(() {
                                        draft.options.removeAt(option);
                                        if (draft.correct == option) {
                                          draft.correct = 0;
                                        } else if (draft.correct > option) {
                                          draft.correct--;
                                        }
                                      });
                                      WidgetsBinding.instance
                                          .addPostFrameCallback(
                                        (_) => controller.dispose(),
                                      );
                                    },
                            ),
                        ],
                      ),
                    ),
                  Wrap(
                    spacing: 14,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('正确选项'),
                      DropdownButton<int>(
                        value: draft.correct,
                        items: [
                          for (var i = 0; i < draft.options.length; i++)
                            DropdownMenuItem(value: i, child: Text('${i + 1}')),
                        ],
                        onChanged: !widget.enabled
                            ? null
                            : (i) => setState(() => draft.correct = i!),
                      ),
                      if (draft.options.length < 6)
                        TextButton(
                          onPressed: !widget.enabled
                              ? null
                              : () => setState(
                                    () => draft.options
                                        .add(TextEditingController()),
                                  ),
                          child: const Text('添加选项'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          OutlinedButton.icon(
            onPressed: !widget.enabled || _drafts.length >= 30
                ? null
                : () => setState(
                      () => _drafts.add(
                        _QuestionDraft(const QuizQuestion('', ['', ''], 0)),
                      ),
                    ),
            icon: const Icon(Icons.add),
            label: const Text('添加单选题'),
          ),
        ],
      );
}

class _QuestionDraft {
  _QuestionDraft(QuizQuestion question)
      : prompt = TextEditingController(text: question.prompt),
        options = question.options
            .map((value) => TextEditingController(text: value))
            .toList(),
        correct = question.correct;

  final TextEditingController prompt;
  final List<TextEditingController> options;
  int correct;

  QuizQuestion read(int number) {
    final title = prompt.text.trim();
    final values = options.map((option) => option.text.trim()).toList();
    if (title.isEmpty ||
        values.any((value) => value.isEmpty) ||
        values.toSet().length != values.length) {
      throw FormatException('第 $number 题需填写题干及互不重复的选项。');
    }
    return QuizQuestion(title, values, correct);
  }

  void dispose() {
    prompt.dispose();
    for (final option in options) {
      option.dispose();
    }
  }
}
