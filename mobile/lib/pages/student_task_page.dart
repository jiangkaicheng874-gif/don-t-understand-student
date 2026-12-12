import 'package:flutter/material.dart';

import '../data/api_models.dart';
import '../data/repository.dart';
import '../data/student_workspace.dart';
import '../state/auth_state.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'prep_page.dart';
import 'student_workspace_pages.dart';

class StudentTaskPage extends StatefulWidget {
  const StudentTaskPage({super.key, required this.initial, this.course});
  final StudentTask initial;
  final ApiCourse? course;

  @override
  State<StudentTaskPage> createState() => _StudentTaskPageState();
}

class _StudentTaskPageState extends State<StudentTaskPage> {
  late StudentTask _task = widget.initial;
  bool _busy = false;
  String? _error;

  Repository get _repository => Repository(AuthScope.of(context).api);

  Future<void> _reload() async {
    final rows = (await _repository.api.get('/assignments',
            query: {'include': 'student_progress'}) as List)
        .cast<Map<String, dynamic>>();
    final row = rows
        .where((item) => item['id'] == widget.initial.assignment.id)
        .firstOrNull;
    if (row == null) throw StateError('该任务已不可用。');
    if (mounted) setState(() => _task = StudentTask(row));
  }

  Future<void> _run(Future<void> Function() open) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await open();
      if (mounted) await _reload();
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  (int?, bool)? _lastSession;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = AppScope.of(context);
    final session = (app.remoteSessionId, app.sessionActive);
    final changed = _lastSession != null && session != _lastSession;
    _lastSession = session;
    if (changed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_busy) _run(() async {});
      });
    }
  }

  Future<void> _prepare() async {
    final route =
        MaterialPageRoute<bool>(builder: (_) => TaskMaterialsPage(task: _task));
    final ready = await Navigator.push(context, route);
    if (ready != true) return;
    await route.completed;
    if (mounted) await _start();
  }

  Future<void> _start() async {
    final plan = await _repository.lessonPlan(_task.assignment.id);
    if (!mounted) return;
    if ((plan?.content.trim().length ?? 0) < 10) {
      await _prepare();
      return;
    }
    await Navigator.push<void>(
        context,
        MaterialPageRoute(
            builder: (_) => PrepPage(
                assignment: _task.assignment,
                task: _task,
                savedOutline: plan!.content)));
  }

  Future<void> _primary() async {
    final task = _task;
    switch (task.phase) {
      case TaskPhase.teaching:
        if (task.activeSession case final int session) {
          await openStudentSession(context, session, task.assignment.title,
              ended: false, task: task);
        }
      case TaskPhase.teachingEnded || TaskPhase.submitted || TaskPhase.scored:
        if (task.endedSession case final int session) {
          await openStudentSession(context, session, task.assignment.title,
              ended: true, task: task);
        } else {
          await _statusDialog('任务报告', '当前任务暂无可打开的授课记录。');
        }
      case TaskPhase.prepared:
        await _start();
      case TaskPhase.reviewing || TaskPhase.changesRequested:
        await _prepare();
      case TaskPhase.evaluating:
        await _statusDialog('评价进度', '评价进行中，稍后刷新任务状态查看。');
      case TaskPhase.notStarted || TaskPhase.draft:
        await _prepare();
    }
  }

  Future<void> _statusDialog(String title, String text) => showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(title: Text(title), content: Text(text)),
      );

  @override
  Widget build(BuildContext context) {
    final assignment = _task.assignment;
    return Scaffold(
      appBar: AppBar(title: const Text('任务详情'), actions: [
        IconButton(
            tooltip: '刷新任务',
            onPressed: _busy ? null : () => _run(() async {}),
            icon: const Icon(Icons.refresh)),
      ]),
      body: SafeArea(
          child: AppContent(
              width: AppLayout.reading,
              child: ListView(
                padding: EdgeInsets.all(AppLayout.pageInset(context)),
                children: [
                  Text(widget.course?.title ?? '教师任务', style: AppText.footnote),
                  const SizedBox(height: AppSpace.xs),
                  Text(assignment.title, style: AppText.title),
                  const SizedBox(height: AppSpace.sm),
                  Text('任课教师 · ${widget.course?.teacherName ?? '暂未提供'}',
                      style: AppText.footnote),
                  Text('截止时间 · ${workspaceDate(assignment.dueAt)}',
                      style: AppText.footnote),
                  const SectionHeader('任务进度'),
                  SoftCard(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                        Text(_task.phase.label, style: AppText.headline),
                        const SizedBox(height: AppSpace.md),
                        TaskSteps(phase: _task.phase),
                      ])),
                  if (_error case final String message) ...[
                    const SizedBox(height: AppSpace.md),
                    AppNotice(message, error: true),
                  ],
                  const SizedBox(height: AppSpace.lg),
                  PrimaryButton(
                      label: _busy ? '处理中…' : _task.phase.action,
                      onPressed: _busy ? null : () => _run(_primary)),
                  if (_task.hasPlan && _task.phase == TaskPhase.draft)
                    TextButton(
                        onPressed: _busy ? null : () => _run(_start),
                        child: const Text('用已保存教案开始授课')),
                  const SectionHeader('教学主题与要求'),
                  SoftCard(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                        Text(assignment.question, style: AppText.body),
                        if (assignment.requirements.isNotEmpty) ...[
                          const SizedBox(height: AppSpace.md),
                          Text(assignment.requirements, style: AppText.callout),
                        ],
                      ])),
                  const SectionHeader('教师确认的知识目标'),
                  SoftCard(
                      child: Text(_task.goals.isEmpty
                          ? '当前任务暂无教师确认的知识目标。'
                          : _task.goals.join('\n'))),
                  const SectionHeader('审核与评分'),
                  InsetGroup(children: [
                    GroupRow(
                        leading: const IconTile(Icons.fact_check_outlined),
                        title: '备课审核',
                        subtitle: _task.reviewMode ?? '待服务器提供'),
                    GroupRow(
                        leading: const IconTile(Icons.rule_outlined),
                        title: '评分规则',
                        subtitle: _task.scoringRule ?? '待教师发布'),
                  ]),
                ],
              ))),
    );
  }
}

class TaskMaterialsPage extends StatefulWidget {
  const TaskMaterialsPage({super.key, required this.task});
  final StudentTask task;

  @override
  State<TaskMaterialsPage> createState() => _TaskMaterialsPageState();
}

class _TaskMaterialsPageState extends State<TaskMaterialsPage> {
  final _text = TextEditingController();
  ApiLessonPlan? _saved;
  bool _loaded = false;
  bool _saving = false;
  bool _requested = false;
  String? _error;
  bool get _dirty => _text.text != (_saved?.content ?? '');
  int get _assignmentId => widget.task.assignment.id;
  Repository get _repo => Repository(AuthScope.of(context).api);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_requested) {
      _requested = true;
      _load();
    }
  }

  Future<void> _load() async {
    try {
      final saved = await _repo.lessonPlan(_assignmentId);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _text.text = saved?.content ?? '';
        _loaded = true;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _save({bool remove = false}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved =
          await _repo.saveLessonPlan(_assignmentId, remove ? '' : _text.text);
      if (!mounted) return;
      setState(() {
        _saved = saved;
        _text.text = saved.content;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
              title: const Text('清空文字教案？'),
              content: const Text('清空后将保存到教学服务器。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('取消')),
                TextButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('清空')),
              ],
            ));
    if (ok == true && mounted) await _save(remove: true);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final canTeach = _loaded &&
        !_saving &&
        !_dirty &&
        (_saved?.content.trim().length ?? 0) >= 10;
    return Scaffold(
      appBar: AppBar(title: const Text('备课材料')),
      body: SafeArea(
          child: AppContent(
              width: AppLayout.reading,
              child: ListView(
                padding: EdgeInsets.all(AppLayout.pageInset(context)),
                children: [
                  Text(task.assignment.title, style: AppText.title),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                      task.assignment.requirements.isEmpty
                          ? task.assignment.question
                          : task.assignment.requirements,
                      style: AppText.footnote),
                  const SectionHeader('审核进度'),
                  AppNotice(task.reviewMode == null
                      ? '正式提交和备课审核待服务器接入。'
                      : '${task.reviewMode} · ${task.phase.label}'),
                  if (task.reviewNotes.isNotEmpty) ...[
                    const SectionHeader('修改建议'),
                    SoftCard(child: Text(task.reviewNotes.join('\n'))),
                  ],
                  const SectionHeader('材料列表'),
                  InsetGroup(children: [
                    GroupRow(
                        leading: const IconTile(Icons.description_outlined),
                        title: '文字教案',
                        subtitle: _saved?.content.isNotEmpty == true
                            ? '已保存'
                            : '暂无已保存材料',
                        onTap: !_loaded || _saved?.content.isEmpty != false
                            ? null
                            : () => showDialog<void>(
                                context: context,
                                builder: (_) => AlertDialog(
                                    title: const Text('文字教案预览'),
                                    scrollable: true,
                                    content: SelectableText(_saved!.content))),
                        trailing: _saved?.content.isNotEmpty == true
                            ? IconButton(
                                tooltip: '清空文字教案',
                                onPressed: _saving ? null : _delete,
                                icon: const Icon(Icons.delete_outline))
                            : null),
                    const GroupRow(
                        leading: IconTile(Icons.attach_file),
                        title: '文件材料',
                        subtitle: '拍照、相册、PDF、Word 和其他文档待开放上传。'),
                  ]),
                  const SectionHeader('编辑文字教案'),
                  if (_error case final String message)
                    AppNotice(message,
                        error: true,
                        action: _loaded
                            ? null
                            : TextButton(
                                onPressed: _load, child: const Text('重试')))
                  else if (!_loaded)
                    const LinearProgressIndicator(),
                  const SizedBox(height: AppSpace.md),
                  TextField(
                      controller: _text,
                      minLines: 6,
                      maxLines: 15,
                      maxLength: 8000,
                      enabled: _loaded && !_saving,
                      onChanged: (_) => setState(() {}),
                      decoration:
                          const InputDecoration(hintText: '写下教学目标、讲解顺序和例子。')),
                  PrimaryButton(
                      label: _saving ? '正在保存…' : '保存备课材料',
                      onPressed: _loaded &&
                              _dirty &&
                              !_saving &&
                              _text.text.trim().isNotEmpty
                          ? _save
                          : null),
                  if (canTeach &&
                      task.activeSession == null &&
                      task.endedSession == null)
                    TextButton(
                      onPressed: () {
                        Navigator.pop(context, true);
                      },
                      child: Text(task.phase == TaskPhase.changesRequested
                          ? '继续授课'
                          : '开始授课'),
                    ),
                  if (_saved?.content.isNotEmpty == true &&
                      (_saved?.content.trim().length ?? 0) < 10)
                    const Text('教案至少 10 个字即可开始授课。', style: AppText.footnote),
                ],
              ))),
    );
  }
}
