import 'package:flutter/material.dart';

import '../data/course_catalog.dart';
import '../theme/app_theme.dart';
import 'common.dart';

/// 课程库：两列卡片网格（手机窄屏自动一列）
class CourseGrid extends StatelessWidget {
  const CourseGrid({
    super.key,
    required this.entries,
    required this.onPick,
    required this.onAdd,
    this.selected,
  });

  final List<CourseEntry> entries;
  final ValueChanged<int> onPick;
  final VoidCallback onAdd;
  final int? selected;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = AppSpace.md;
        final columns = constraints.maxWidth >= AppLayout.form ? 2 : 1;
        final itemWidth =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (var i = 0; i < entries.length; i++)
              SizedBox(
                width: itemWidth,
                child: CourseCard(
                  entry: entries[i],
                  selected: selected == i,
                  onTap: entries[i].available ? () => onPick(i) : null,
                ),
              ),
            SizedBox(
              width: itemWidth,
              child: Pressable(
                onTap: onAdd,
                child: Container(
                  height: 84,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.card,
                    borderRadius: BorderRadius.circular(AppRadius.panel),
                    border: Border.all(color: AppColors.separator),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.add, size: 16, color: AppColors.blue),
                      const SizedBox(width: 6),
                      Text('添加课程',
                          style: AppText.callout.copyWith(
                              color: AppColors.blue,
                              fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class CourseCard extends StatelessWidget {
  const CourseCard(
      {super.key, required this.entry, this.selected = false, this.onTap});

  final CourseEntry entry;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final active = entry.available;
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 84,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.brandTint : AppColors.card,
          borderRadius: BorderRadius.circular(AppRadius.panel),
          border: Border.all(
              color: selected ? AppColors.blue : AppColors.separator),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(
                  active ? Icons.menu_book_outlined : Icons.lock_outline,
                  size: 14,
                  color: active ? AppColors.blue : AppColors.secondary,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.callout.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: active ? AppColors.label : AppColors.secondary,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              active
                  ? '${entry.subject} · ${entry.note ?? ''}'
                  : '${entry.subject} · 未开发',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.caption,
            ),
          ],
        ),
      ),
    );
  }
}
