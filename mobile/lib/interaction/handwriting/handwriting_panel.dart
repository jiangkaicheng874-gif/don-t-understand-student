import 'dart:math' as math;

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
                          onVerticalDragStart: (_) => document.finishGesture(),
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
              child: _InkViewport(document: document),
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

/// A fitted view of occupied ink, laid over an independently sized writing area.
class _InkViewport extends StatefulWidget {
  const _InkViewport({required this.document});

  final InkDocument document;

  @override
  State<_InkViewport> createState() => _InkViewportState();
}

class _InkViewportState extends State<_InkViewport> {
  Size? _size;
  int? _layoutRevision;
  double _scale = 1;
  Offset _origin = Offset.zero;

  @override
  void didUpdateWidget(_InkViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.document != widget.document) _layoutRevision = null;
  }

  void _fit(Size size) {
    final document = widget.document;
    if (size == _size && _layoutRevision == document.layoutRevision) return;
    _size = size;
    _layoutRevision = document.layoutRevision;
    if (document.strokes.isEmpty) {
      _scale = 1;
      _origin = Offset.zero;
      return;
    }
    final bounds = document.inkBounds.expandToInclude(Rect.zero);
    const margin = 2.0;
    _scale = math.min(
        1,
        math.min(
          math.max(1, size.width - 2 * margin) / bounds.width,
          math.max(1, size.height - 2 * margin) / bounds.height,
        ));
    _origin = Offset(
      bounds.left < 0 ? margin - bounds.left * _scale : 0,
      bounds.top < 0 ? margin - bounds.top * _scale : 0,
    );
  }

  Offset _toInk(Offset point) {
    final size = _size!;
    final inside = Offset(
        point.dx.clamp(0.0, size.width), point.dy.clamp(0.0, size.height));
    return (inside - _origin) / _scale;
  }

  @override
  Widget build(BuildContext context) {
    final document = widget.document;
    return ListenableBuilder(
      listenable: document.toolsChanged,
      builder: (context, _) => LayoutBuilder(
        builder: (context, constraints) {
          _fit(constraints.biggest);
          return Semantics(
            label: '手写画布',
            child: Listener(
              key: const Key('handwriting-canvas'),
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) =>
                  document.start(e, position: _toInk(e.localPosition)),
              onPointerMove: (e) =>
                  document.move(e, position: _toInk(e.localPosition)),
              onPointerUp: (e) =>
                  document.end(e, position: _toInk(e.localPosition)),
              onPointerCancel: document.cancel,
              onPointerHover: document.hover,
              child: RepaintBoundary(
                child: SizedBox.expand(
                    child: CustomPaint(
                  painter: _InkPainter(document, _scale, _origin),
                )),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.document, this.scale, this.origin)
      : super(repaint: document);

  final InkDocument document;
  final double scale;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.save();
    canvas.clipRect(rect);
    canvas.drawColor(AppColors.paper, BlendMode.src);
    final guides = Paint()..color = AppColors.neutralTint;
    for (var y = 36.0; y < size.height; y += 36) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), guides);
    }
    canvas.save();
    canvas.translate(origin.dx, origin.dy);
    canvas.scale(scale);
    document.paint(canvas);
    canvas.restore();
    canvas.drawRect(
        rect.deflate(.5),
        Paint()
          ..color = AppColors.separator
          ..style = PaintingStyle.stroke);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InkPainter old) =>
      document != old.document || scale != old.scale || origin != old.origin;
}
