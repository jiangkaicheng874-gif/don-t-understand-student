import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/api_models.dart';
import '../data/repository.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 教师发布作业：POST /assignments
class TeacherPublishPage extends StatefulWidget {
  const TeacherPublishPage({super.key});

  @override
  State<TeacherPublishPage> createState() => _TeacherPublishPageState();
}

class _TeacherPublishPageState extends State<TeacherPublishPage> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _question = TextEditingController();
  final TextEditingController _requirements = TextEditingController();

  bool _ready = false;
  bool _loading = true;
  bool _submitting = false;
  String? _error;

  List<ApiCourse> _courses = const [];
  List<ApiClass> _classes = const [];
  int? _courseId;
  int? _classId;

  DateTime? _dueAt;
  bool _useCovarianceRule = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_ready) {
      _ready = true;
      _bootstrap();
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _question.dispose();
    _requirements.dispose();
    super.dispose();
  }

  Repository get _repo => Repository(AuthScope.of(context).api);

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final courses = await _repo.courses();
      if (!mounted) return;
      setState(() {
        _courses = courses;
        _loading = false;
      });
      if (courses.isNotEmpty) await _selectCourse(courses.first.id);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _selectCourse(int id) async {
    setState(() {
      _courseId = id;
      _classes = const [];
      _classId = null;
    });
    try {
      final classes = await _repo.classes(id);
      if (!mounted) return;
      setState(() {
        _classes = classes;
        _classId = classes.isEmpty ? null : classes.first.id;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    }
  }

  String? _dueIso() {
    final due = _dueAt;
    if (due == null) return null;
    // 后端要求带时区；本机时区直接转 UTC
    final utc = due.toUtc();
    return '${utc.toIso8601String().split('.').first}Z';
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: _dueAt ?? now.add(const Duration(days: 3)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 120)),
      helpText: '选择截止日期',
    );
    if (date == null) return;
    setState(() => _dueAt = DateTime(date.year, date.month, date.day, 22));
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    final classId = _classId;
    if (classId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('先选一个班级')));
      return;
    }
    if (_title.text.trim().isEmpty || _question.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('标题和题目都要填')));
      return;
    }
    setState(() => _submitting = true);
    try {
      await _repo.createAssignment(
        classId: classId,
        title: _title.text.trim(),
        question: _question.text.trim(),
        requirements: _requirements.text.trim(),
        dueAt: _dueIso(),
        knowledgePointId: _useCovarianceRule ? 'cov-indep' : null,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('作业已发布')));
      Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('发布失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('发布作业')),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CupertinoActivityIndicator(radius: 12));
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_error!, style: AppText.callout, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: _bootstrap, child: const Text('重试')),
          ]),
        ),
      );
    }
    if (_courses.isEmpty) {
      return const Center(child: Text('你名下还没有课程，先在后端建课程和班级。', style: AppText.callout));
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        const SectionHeader('发给哪个班'),
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            _Row(
              label: '课程',
              child: DropdownButton<int>(
                value: _courseId,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                items: [
                  for (final c in _courses) DropdownMenuItem(value: c.id, child: Text(c.title, style: AppText.callout)),
                ],
                onChanged: (v) {
                  if (v != null) _selectCourse(v);
                },
              ),
            ),
            const Divider(height: 1, thickness: 0.5, color: AppColors.separator),
            _Row(
              label: '班级',
              child: DropdownButton<int>(
                value: _classId,
                isExpanded: true,
                underline: const SizedBox.shrink(),
                hint: const Text('暂无班级', style: AppText.callout),
                items: [
                  for (final k in _classes) DropdownMenuItem(value: k.id, child: Text(k.name, style: AppText.callout)),
                ],
                onChanged: (v) => setState(() => _classId = v),
              ),
            ),
          ]),
        ),

        const SectionHeader('作业内容'),
        SoftCard(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            TextField(
              controller: _title,
              style: AppText.body,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: '标题',
                counterText: '',
                hintText: '例如：协方差为零与独立性',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _question,
              style: AppText.body,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: '题目',
                alignLabelWithHint: true,
                hintText: '给学生的问题，例如：为什么协方差为零，不一定代表两个随机变量独立？',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _requirements,
              style: AppText.body,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: '要求（可留空）',
                alignLabelWithHint: true,
                hintText: '例如：保存教案，讲清定义并举例。',
              ),
            ),
          ]),
        ),

        const SectionHeader('设置'),
        SoftCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            _Row(
              label: '截止时间',
              child: TextButton(
                onPressed: _pickDue,
                child: Text(
                  _dueAt == null ? '不设置' : '${_dueAt!.month}月${_dueAt!.day}日 22:00',
                  style: AppText.callout.copyWith(color: AppColors.blue),
                ),
              ),
            ),
            const Divider(height: 1, thickness: 0.5, color: AppColors.separator),
            _Row(
              label: '协方差讲题规则',
              child: Switch(
                value: _useCovarianceRule,
                onChanged: (v) => setState(() => _useCovarianceRule = v),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        const Text(
          '打开「协方差讲题规则」后，AI 同学的追问和大老师提示会围绕这道题。',
          style: AppText.caption,
        ),

        const SizedBox(height: 28),
        PrimaryButton(
          label: _submitting ? '发布中…' : '发布作业',
          icon: CupertinoIcons.paperplane,
          onPressed: _submitting ? null : _submit,
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        Text(label, style: AppText.callout),
        const SizedBox(width: 16),
        Expanded(child: Align(alignment: Alignment.centerRight, child: child)),
      ]),
    );
  }
}
