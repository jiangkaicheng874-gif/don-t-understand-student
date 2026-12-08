import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'teacher_repository.dart';

String percent(num? value) =>
    value == null ? '暂无成绩' : '${value.toStringAsFixed(1)}%';

String localDate(DateTime? value) {
  if (value == null) return '未设置';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${value.year}-${two(value.month)}-${two(value.day)} '
      '${two(value.hour)}:${two(value.minute)}';
}

Future<void> runAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }
}

Future<String?> askText(BuildContext context, String title, String label) =>
    showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(title, label),
    );

class _TextDialog extends StatefulWidget {
  const _TextDialog(this.title, this.label);
  final String title;
  final String label;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  final controller = TextEditingController();
  final form = GlobalKey<FormState>();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void submit() {
    if (form.currentState!.validate()) {
      Navigator.pop(context, controller.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: Form(
          key: form,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            decoration: InputDecoration(labelText: widget.label),
            validator: (value) => value!.trim().isEmpty ? '请输入内容' : null,
            onFieldSubmitted: (_) => submit(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(onPressed: submit, child: const Text('确认')),
        ],
      );
}

class LoadPanel<T> extends StatefulWidget {
  const LoadPanel({
    super.key,
    required this.load,
    required this.builder,
    this.identity,
    this.showRefresh = true,
  });
  final Future<T> Function() load;
  final Widget Function(T data, VoidCallback refresh) builder;
  final Object? identity;
  final bool showRefresh;

  @override
  State<LoadPanel<T>> createState() => _LoadPanelState<T>();
}

class _LoadPanelState<T> extends State<LoadPanel<T>> {
  late Future<T> future;

  @override
  void initState() {
    super.initState();
    future = widget.load();
  }

  @override
  void didUpdateWidget(covariant LoadPanel<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.identity != widget.identity) future = widget.load();
  }

  void refresh() => setState(() => future = widget.load());

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(snapshot.error.toString()),
                TextButton.icon(
                  onPressed: refresh,
                  icon: const Icon(Icons.refresh),
                  label: const Text('重试'),
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showRefresh)
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    onPressed: refresh,
                    tooltip: '刷新数据',
                    icon: const Icon(Icons.refresh),
                  ),
                ),
              widget.builder(snapshot.data as T, refresh),
            ],
          );
        },
      );
}

class Section extends StatelessWidget {
  const Section(this.title, this.child, {super.key});
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: AppColors.card,
          border: Border.all(color: AppColors.separator),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            child,
          ],
        ),
      );
}

class DesktopTable extends StatelessWidget {
  const DesktopTable(this.headers, this.rows, {super.key});
  final List<String> headers;
  final List<DataRow> rows;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const Text('暂无数据');
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columns: [for (final label in headers) DataColumn(label: Text(label))],
        rows: rows,
      ),
    );
  }
}

DataRow row(List<Widget> cells) =>
    DataRow(cells: cells.map(DataCell.new).toList());

class ContentBody extends StatelessWidget {
  const ContentBody({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        key: const PageStorageKey('teacher-content'),
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1240),
            child: SizedBox(width: double.infinity, child: child),
          ),
        ),
      );
}

class DetailPage extends StatelessWidget {
  const DetailPage(this.title, this.child, {super.key});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ContentBody(child: child),
      );
}

void showStudentReport(
  BuildContext context,
  StudentReport report, {
  String? assignment,
}) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('${report.name} · 学习报告'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (assignment != null) Text(assignment),
              Text(report.completed ? '学习已完成' : '学习待完成'),
              Text('学习时长  ${report.seconds} 秒'),
              Text('讲题轮数  ${report.turns}'),
              Text('后测正确率  ${percent(report.score)}'),
              const SizedBox(height: 12),
              SelectableText(report.evaluation ?? '暂无教学评价'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    ),
  );
}
