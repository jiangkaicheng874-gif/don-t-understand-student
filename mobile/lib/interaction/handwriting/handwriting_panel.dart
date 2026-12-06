import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import 'ink_document.dart';

class HandwritingPanel extends StatelessWidget {
  const HandwritingPanel({
    super.key,
    required this.document,
    required this.onClose,
    this.onFullscreen,
    this.onResize,
    this.actions,
  });

  final InkDocument document;
  final VoidCallback onClose;
  final VoidCallback? onFullscreen;
  final ValueChanged<double>? onResize;
  final WidgetBuilder? actions;

  Future<void> _confirmClear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空当前板书？'),
        content: const Text('清空后可用「撤销」找回笔迹。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (context.mounted && confirmed == true) document.clear();
  }

  @override
  Widget build(BuildContext context) {
    final title = Row(
      children: [
        Icon(onResize == null ? Icons.edit_note : Icons.drag_handle,
            size: 20, color: AppColors.secondary),
        const SizedBox(width: 8),
        const Flexible(
          child: Text('手写教学板',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.headline),
        ),
      ],
    );
    return ColoredBox(
      key: const Key('handwriting-panel'),
      color: AppColors.card,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 4),
            child: Row(
              children: [
                Expanded(
                  child: onResize == null
                      ? title
                      : GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onVerticalDragUpdate: (details) =>
                              onResize!(details.delta.dy),
                          child: Semantics(
                            label: '上下拖动调整手写区域',
                            child: SizedBox(height: 44, child: title),
                          ),
                        ),
                ),
                if (onFullscreen != null)
                  IconButton(
                    tooltip: '全屏书写',
                    onPressed: onFullscreen,
                    icon: const Icon(Icons.fullscreen),
                  ),
                IconButton(
                  tooltip: onFullscreen == null ? '退出全屏' : '收起手写板',
                  onPressed: onClose,
                  icon: Icon(onFullscreen == null
                      ? Icons.fullscreen_exit
                      : Icons.close),
                ),
              ],
            ),
          ),
          const Divider(),
          ListenableBuilder(
            listenable: document.toolsChanged,
            builder: (context, _) => Column(children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                child: Row(children: [
                  AppToolButton(
                      label: '画笔',
                      icon: Icons.edit_outlined,
                      selected: document.tool == InkTool.pen,
                      onPressed: () => document.selectTool(InkTool.pen),
                      compact: true),
                  AppToolButton(
                      label: '橡皮擦（整笔擦除）',
                      icon: Icons.auto_fix_normal,
                      selected: document.tool == InkTool.eraser,
                      onPressed: () => document.selectTool(InkTool.eraser),
                      compact: true),
                  AppToolButton(
                      label: '撤销',
                      icon: Icons.undo,
                      onPressed: document.canUndo ? document.undo : null,
                      compact: true),
                  AppToolButton(
                      label: '恢复',
                      icon: Icons.redo,
                      onPressed: document.canRedo ? document.redo : null,
                      compact: true),
                  const SizedBox(
                      height: 24, child: VerticalDivider(width: AppSpace.lg)),
                  _colors(),
                  _widths(),
                  PopupMenuButton<String>(
                    tooltip: '板书设置',
                    icon: const Icon(Icons.more_horiz),
                    onSelected: (action) {
                      if (action == 'clear') {
                        _confirmClear(context);
                      } else {
                        document.setPenOnly(action == 'pen');
                      }
                    },
                    itemBuilder: (context) => [
                      CheckedPopupMenuItem(
                          value: 'any',
                          checked: !document.penOnly,
                          child: const Text('触控笔与手指均可书写')),
                      CheckedPopupMenuItem(
                          value: 'pen',
                          checked: document.penOnly,
                          child: const Text('仅触控笔书写')),
                      const PopupMenuDivider(),
                      PopupMenuItem(
                          value: 'clear',
                          enabled: document.strokes.isNotEmpty,
                          child: const Text('清空画布')),
                    ],
                  ),
                ]),
              ),
              if (actions != null)
                SizedBox(
                  width: double.infinity,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(
                        AppSpace.sm, 0, AppSpace.sm, AppSpace.xs),
                    child: actions!(context),
                  ),
                ),
            ]),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              child: FittedBox(
                fit: BoxFit.contain,
                child: SizedBox.fromSize(
                  size: inkSize,
                  child: Semantics(
                    label: '手写画布',
                    child: Listener(
                      key: const Key('handwriting-canvas'),
                      behavior: HitTestBehavior.opaque,
                      onPointerDown: document.start,
                      onPointerMove: document.move,
                      onPointerUp: document.end,
                      onPointerCancel: document.cancel,
                      onPointerHover: document.hover,
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _InkPainter(document),
                          willChange: true,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _colors() => PopupMenuButton<Color>(
        tooltip: '笔迹颜色',
        initialValue: document.color,
        onSelected: document.selectColor,
        icon: Icon(Icons.circle, size: 19, color: document.color),
        itemBuilder: (context) => [
          for (final item in const [
            (AppColors.ink, '黑色'),
            (AppColors.inkBlue, '蓝色'),
            (AppColors.inkRed, '红色'),
            (AppColors.inkGreen, '绿色'),
          ])
            PopupMenuItem(
              value: item.$1,
              child: Row(
                children: [
                  Icon(Icons.circle, color: item.$1, size: 16),
                  const SizedBox(width: 10),
                  Text(item.$2),
                ],
              ),
            ),
        ],
      );

  Widget _widths() => PopupMenuButton<double>(
        tooltip: '笔迹粗细',
        initialValue: document.width,
        onSelected: document.selectWidth,
        icon: Icon(Icons.horizontal_rule,
            size: 18 + document.width, color: document.color),
        itemBuilder: (context) => const [
          PopupMenuItem(value: 3, child: Text('细')),
          PopupMenuItem(value: 5, child: Text('中')),
          PopupMenuItem(value: 9, child: Text('粗')),
        ],
      );
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.document) : super(repaint: document);

  final InkDocument document;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const surface = Color(0xfffbfdff);
    final border = Paint()
      ..color = AppColors.separator
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawRect(rect, Paint()..color = surface);
    final guides = Paint()
      ..color = AppColors.neutralTint
      ..strokeWidth = 1.4;
    for (var y = 48.0; y < size.height; y += 48) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guides);
    }
    document.paint(canvas);
    canvas.drawRect(rect.deflate(2), border);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InkPainter oldDelegate) =>
      document != oldDelegate.document;
}
