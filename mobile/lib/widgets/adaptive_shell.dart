import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class AdaptiveShell extends StatelessWidget {
  const AdaptiveShell(
      {super.key,
      required this.title,
      this.subtitle,
      required this.selected,
      required this.onSelect,
      required this.destinations,
      this.footer,
      required this.child});

  final String title;
  final String? subtitle;
  final int selected;
  final ValueChanged<int> onSelect;
  final List<(IconData, String)> destinations;
  final Widget? footer;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final wide = AppLayout.isWide(context);
    return Scaffold(
      body: Row(children: [
        if (wide)
          Container(
            width: 210,
            decoration: const BoxDecoration(
                color: AppColors.card,
                border: Border(right: BorderSide(color: AppColors.separator))),
            child: Material(
              color: AppColors.card,
              child: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                      AppSpace.lg, AppSpace.major, AppSpace.lg, AppSpace.lg),
                  children: [
                    Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: AppSpace.md),
                      child: Text(title, style: AppText.title),
                    ),
                    if (subtitle case final String text)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                            AppSpace.md, AppSpace.xs, AppSpace.md, 0),
                        child: Text(text, style: AppText.footnote),
                      ),
                    const SizedBox(height: AppSpace.section),
                    for (final (i, item) in destinations.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpace.xs),
                        child: ListTile(
                          selected: i == selected,
                          selectedTileColor: AppColors.brandTint,
                          selectedColor: AppColors.blue,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(AppRadius.control),
                          ),
                          leading: Icon(item.$1, size: 21),
                          title: Text(item.$2,
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                          onTap: () => onSelect(i),
                        ),
                      ),
                    if (footer != null) ...[
                      const SizedBox(height: AppSpace.section),
                      const Divider(),
                      const SizedBox(height: AppSpace.sm),
                      footer!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        Expanded(child: child),
      ]),
      bottomNavigationBar: wide
          ? null
          : DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.separator)),
              ),
              child: NavigationBar(
                selectedIndex: selected,
                onDestinationSelected: onSelect,
                destinations: [
                  for (final (icon, label) in destinations)
                    NavigationDestination(icon: Icon(icon), label: label),
                ],
              ),
            ),
    );
  }
}
