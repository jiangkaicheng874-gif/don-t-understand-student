import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class Pressable extends StatelessWidget {
  const Pressable({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => onTap == null
      ? child
      : Stack(children: [
          child,
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.control),
                onTap: onTap,
              ),
            ),
          ),
        ]);
}

class SoftCard extends StatelessWidget {
  const SoftCard(
      {super.key,
      required this.child,
      this.padding = const EdgeInsets.all(AppSpace.lg),
      this.onTap,
      this.color = AppColors.card});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Card(
        color: color,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            onTap: onTap, child: Padding(padding: padding, child: child)),
      );
}

class AppContent extends StatelessWidget {
  const AppContent(
      {super.key,
      required this.child,
      this.width = AppLayout.content,
      this.padding = EdgeInsets.zero});

  final Widget child;
  final double width;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width),
          child: Padding(padding: padding, child: child),
        ),
      );
}

class AppNotice extends StatelessWidget {
  const AppNotice(this.message, {super.key, this.action, this.error = false});

  final String message;
  final Widget? action;
  final bool error;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md, vertical: AppSpace.sm),
        decoration: BoxDecoration(
          color: error ? AppColors.errorTint : AppColors.neutralTint,
          borderRadius: BorderRadius.circular(AppRadius.control),
        ),
        child: Row(children: [
          Icon(error ? Icons.error_outline : Icons.info_outline,
              size: 18, color: error ? AppColors.red : AppColors.secondary),
          const SizedBox(width: AppSpace.sm),
          Expanded(
              child: Text(message,
                  style: AppText.footnote.copyWith(
                    color: error ? AppColors.red : AppColors.label,
                  ))),
          if (action != null) action!,
        ]),
      );
}

class AppToolButton extends StatelessWidget {
  const AppToolButton(
      {super.key,
      required this.icon,
      required this.label,
      required this.onPressed,
      this.selected = false,
      this.compact = false});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final bool compact;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: label,
        isSelected: selected,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          iconSize: compact ? 19 : 22,
          minimumSize: Size.square(compact ? 40 : AppSpace.touch),
          backgroundColor: selected ? AppColors.brandTint : null,
          foregroundColor: selected ? AppColors.blue : AppColors.secondary,
        ),
        icon: Icon(icon),
      );
}

class LargeTitleScaffold extends StatelessWidget {
  const LargeTitleScaffold({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.wideLeft,
    this.wideRight,
    this.maxContentWidth,
    this.wideSingleColumn = false,
  });

  final String title;
  final List<Widget> children;
  final Widget? trailing;
  final double? maxContentWidth;
  final bool wideSingleColumn;
  final List<Widget>? wideLeft;
  final List<Widget>? wideRight;

  @override
  Widget build(BuildContext context) {
    final inset = AppLayout.pageInset(context);
    final wide = AppLayout.isWide(context);
    Widget column(List<Widget> items) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: items,
        );
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(builder: (context, bounds) {
          final split = !wideSingleColumn &&
              wideLeft != null &&
              wideRight != null &&
              bounds.maxWidth >= AppLayout.splitContent &&
              wide;
          return SingleChildScrollView(
            child: AppContent(
              width: maxContentWidth ??
                  (split ? AppLayout.content : AppLayout.reading),
              padding: EdgeInsets.fromLTRB(
                  inset,
                  wide ? AppSpace.major : AppSpace.section,
                  inset,
                  AppSpace.major + MediaQuery.paddingOf(context).bottom),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      Expanded(child: Text(title, style: AppText.largeTitle)),
                      if (trailing != null) trailing!,
                    ]),
                    const SizedBox(height: AppSpace.section),
                    if (split)
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: column(wideLeft!)),
                            const SizedBox(width: AppSpace.section),
                            Expanded(flex: 4, child: column(wideRight!)),
                          ])
                    else
                      ...children,
                  ]),
            ),
          );
        }),
      ),
    );
  }
}

/// 分组标题
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          const EdgeInsets.only(top: AppSpace.section, bottom: AppSpace.sm),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(title, style: AppText.headline)),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// 列表和空状态共享的中性图标底座。
class IconTile extends StatelessWidget {
  const IconTile(this.icon,
      {super.key, this.color = AppColors.blue, this.size = 32});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.neutralTint,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      alignment: Alignment.center,
      child: Icon(icon, color: color, size: size * 0.52),
    );
  }
}

/// iOS inset grouped 列表
class InsetGroup extends StatelessWidget {
  const InsetGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Column(children: [
        for (var i = 0; i < children.length; i++) ...[
          children[i],
          if (i < children.length - 1)
            const Padding(
                padding: EdgeInsets.only(left: 60),
                child: Divider(
                    height: 0.5, thickness: 0.5, color: AppColors.separator)),
        ],
      ]),
    );
  }
}

class GroupRow extends StatelessWidget {
  const GroupRow(
      {super.key,
      required this.leading,
      required this.title,
      this.subtitle,
      this.trailing,
      this.onTap,
      this.enabled = true});

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.5,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            leading,
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppText.headline.copyWith(fontSize: 16)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle!, style: AppText.footnote)
                    ],
                  ]),
            ),
            if (trailing != null) trailing!,
            if (onTap != null && enabled)
              const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Icon(CupertinoIcons.chevron_forward,
                      size: 16, color: AppColors.secondary)),
          ]),
        ),
      ),
    );
  }
}

/// 小标签
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.color = AppColors.blue});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpace.xs),
      ),
      child: Text(text,
          style: AppText.caption
              .copyWith(color: color, fontWeight: FontWeight.w600)),
    );
  }
}

/// 主按钮（iOS 风格大圆角实心按钮）
class PrimaryButton extends StatelessWidget {
  const PrimaryButton(
      {super.key,
      required this.label,
      required this.onPressed,
      this.color = AppColors.blue,
      this.icon});

  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: AppSpace.touch,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: color,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20),
              const SizedBox(width: 8)
            ],
            Flexible(child: Text(label)),
          ],
        ),
      ),
    );
  }
}

/// 进度条
class SoftProgress extends StatelessWidget {
  const SoftProgress(
      {super.key,
      required this.value,
      this.color = AppColors.blue,
      this.track = AppColors.separator});

  final double value;
  final Color color;
  final Color track;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(100),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeOutCubic,
        builder: (context, v, child) => LinearProgressIndicator(
          value: v,
          minHeight: 8,
          backgroundColor: track,
          valueColor: AlwaysStoppedAnimation(color),
        ),
      ),
    );
  }
}
