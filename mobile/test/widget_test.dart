import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:budong_tongxue/main.dart';
import 'package:budong_tongxue/pages/teach_page.dart';
import 'package:budong_tongxue/state/app_state.dart';
import 'package:budong_tongxue/theme/app_theme.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets('手机：底部标签栏可切换', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const BudongApp());
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(NavigationBar), findsOneWidget);

    await tester.tap(find.text('授课').last);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('课程库 · 演示'), findsWidgets);

    await tester.tap(find.text('报告').last);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('还没有新的学习报告'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('平板：左侧边栏 + 双栏', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(2560, 1600);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const BudongApp());
    await tester.pump(const Duration(milliseconds: 350));

    // 宽屏不再显示底部标签栏，改为左侧边栏
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('AI 主动学习系统'), findsOneWidget);

    await tester.tap(find.text('授课').first);
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('课程库 · 演示'), findsWidgets);

    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏键盘和旋转期间保留讲题草稿及发送入口', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState()..startSession();
    addTearDown(state.dispose);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: AppTheme.light(), home: const TeachPage()),
    ));
    final input = find.byKey(const Key('teaching-input'));
    final send = find.byKey(const Key('teaching-send'));
    await tester.enterText(input, '未发送的讲题草稿');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(tester.getBottomRight(send).dy, lessThan(400));
    expect(tester.takeException(), isNull);
    tester.view.physicalSize = const Size(820, 1180);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller!.text, '未发送的讲题草稿');
    expect(tester.takeException(), isNull);
  });
}
