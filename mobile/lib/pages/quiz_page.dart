import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/api_client.dart';
import '../data/api_models.dart';
import '../data/repository.dart';
import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';

/// 独立测验：题目与判分全部来自后端
/// GET /assignments/{id}/quiz、POST .../quiz/start、POST .../quiz/submit
class QuizPage extends StatefulWidget {
  const QuizPage({super.key, required this.assignmentId, this.title});

  final int assignmentId;
  final String? title;

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  bool _ready = false;
  bool _loading = true;
  bool _submitting = false;
  String? _error;
  ApiQuizState? _quiz;
  ApiQuizAttempt? _result;
  final Map<int, int> _picked = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_ready) {
      _ready = true;
      _load();
    }
  }

  Repository get _repo => Repository(AuthScope.of(context).api);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = _repo;
      final existing = await repo.quiz(widget.assignmentId);
      final ApiQuizState loaded;
      if (existing == null || existing.isEmpty) {
        loaded = await repo.startQuiz(widget.assignmentId);
      } else {
        loaded = existing;
      }
      if (!mounted) return;
      setState(() {
        _quiz = loaded;
        final attempt = loaded.attempt;
        _result = (attempt != null && attempt.isCompleted) ? attempt : null;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _friendly(e);
        _loading = false;
      });
    }
  }

  String _friendly(ApiException e) => switch (e.code) {
        'learning_incomplete' => '先把这次作业讲完，才能开始独立测验。',
        'quiz_unavailable' => '老师还没有给这次作业配置题目。',
        'quiz_completed' => '这次测验已经提交过了。',
        'group_not_assigned' => '还在等老师分组，暂时不能开始。',
        'wrong_learning_mode' => '你的学习组别和这个入口不匹配，去作业详情页看看。',
        _ => e.message,
      };

  Future<void> _submit() async {
    final quiz = _quiz;
    if (quiz == null || _picked.length != quiz.questions.length) return;
    setState(() => _submitting = true);
    try {
      final attempt = await _repo.submitQuiz(widget.assignmentId, _picked);
      if (!mounted) return;
      setState(() {
        _result = attempt;
        _submitting = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendly(e))));
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('提交失败：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('独立测验')),
      body: SafeArea(child: _body()),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CupertinoActivityIndicator(radius: 12));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const IconTile(CupertinoIcons.exclamationmark_circle_fill, color: AppColors.orange, size: 56),
              const SizedBox(height: 16),
              Text(_error!, style: AppText.callout, textAlign: TextAlign.center),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(onPressed: () => Navigator.pop(context), child: const Text('返回')),
                  const SizedBox(width: 12),
                  FilledButton(onPressed: _load, child: const Text('重试')),
                ],
              ),
            ],
          ),
        ),
      );
    }

    final result = _result;
    if (result != null && result.isCompleted) {
      return _ResultView(attempt: result, title: widget.title);
    }

    final quiz = _quiz;
    if (quiz == null || quiz.questions.isEmpty) {
      return const Center(child: Text('这份测验没有题目。', style: AppText.callout));
    }

    final answered = _picked.length;
    final total = quiz.questions.length;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              SoftCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title ?? '独立测验', style: AppText.headline.copyWith(fontSize: 17)),
                    const SizedBox(height: 6),
                    const Text('只考你自己，不提供任何提示。提交后不能修改。', style: AppText.footnote),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(child: SoftProgress(value: total == 0 ? 0 : answered / total)),
                        const SizedBox(width: 12),
                        Text('$answered / $total', style: AppText.caption),
                      ],
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < quiz.questions.length; i++) ...[
                SectionHeader('第 ${i + 1} 题'),
                SoftCard(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(quiz.questions[i].prompt, style: AppText.body.copyWith(height: 1.55)),
                      const SizedBox(height: 12),
                      for (var j = 0; j < quiz.questions[i].options.length; j++)
                        _Option(
                          text: quiz.questions[i].options[j],
                          selected: _picked[quiz.questions[i].id] == j,
                          onTap: () => setState(() => _picked[quiz.questions[i].id] = j),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Container(
          color: AppColors.card,
          padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
          child: PrimaryButton(
            label: answered < total ? '还有 ${total - answered} 题没答' : (_submitting ? '提交中…' : '提交答案'),
            onPressed: (answered < total || _submitting) ? null : _submit,
          ),
        ),
      ],
    );
  }
}

class _ResultView extends StatelessWidget {
  const _ResultView({required this.attempt, this.title});

  final ApiQuizAttempt attempt;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final score = attempt.score;
    final color = score >= 80 ? AppColors.green : (score >= 60 ? AppColors.orange : AppColors.red);
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
      children: [
        SoftCard(
          padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
          child: Column(
            children: [
              Text('$score', style: AppText.largeTitle.copyWith(fontSize: 64, color: color)),
              const SizedBox(height: 4),
              Text('答对 ${attempt.correctCount} / ${attempt.questionCount} 题', style: AppText.callout),
              if (attempt.durationSeconds != null) ...[
                const SizedBox(height: 6),
                Text('用时 ${attempt.durationSeconds} 秒', style: AppText.footnote),
              ],
              const SizedBox(height: 16),
              Text(
                score >= 80 ? '讲得不错，掌握得挺牢。' : (score >= 60 ? '及格了，还有几个知识点要补。' : '建议回去再讲一遍，重点看理解漏洞。'),
                style: AppText.footnote,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SoftCard(
          padding: const EdgeInsets.all(18),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconTile(CupertinoIcons.info_circle_fill, color: AppColors.blue, size: 36),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title == null ? '测验成绩已保存到后端，换设备登录也能看到。' : '「$title」的成绩已保存到后端。',
                  style: AppText.footnote.copyWith(height: 1.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        PrimaryButton(label: '返回', onPressed: () => Navigator.pop(context)),
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.text, required this.selected, required this.onTap});

  final String text;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? AppColors.blue.withValues(alpha: 0.08) : Colors.transparent,
            border: Border.all(color: selected ? AppColors.blue : AppColors.separator, width: selected ? 1.8 : 1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(
                selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                size: 18,
                color: selected ? AppColors.blue : AppColors.secondary,
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(text, style: AppText.callout)),
            ],
          ),
        ),
      ),
    );
  }
}
