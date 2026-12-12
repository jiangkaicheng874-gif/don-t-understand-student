import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:budong_tongxue/data/teaching_api.dart';
import 'package:budong_tongxue/interaction/voice.dart';
import 'package:budong_tongxue/interaction/voice_settings_page.dart';
import 'package:budong_tongxue/models/models.dart';
import 'package:budong_tongxue/pages/login_page.dart';
import 'package:budong_tongxue/data/repository.dart';
import 'package:budong_tongxue/data/student_workspace.dart';
import 'package:budong_tongxue/pages/student_task_page.dart';
import 'package:budong_tongxue/pages/report_page.dart';
import 'package:budong_tongxue/pages/teacher_progress_page.dart';
import 'package:budong_tongxue/pages/prep_page.dart';
import 'package:budong_tongxue/pages/teach_page.dart';
import 'package:budong_tongxue/pages/teacher_home_page.dart';
import 'package:budong_tongxue/pages/root_shell.dart';
import 'package:budong_tongxue/state/ai_profile_state.dart';
import 'package:budong_tongxue/state/app_state.dart';
import 'package:budong_tongxue/state/auth_state.dart';
import 'package:budong_tongxue/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LiveHttp extends HttpOverrides {}

class _VoiceCatalog extends VoiceApi {
  _VoiceCatalog(super.client);

  @override
  Future<List<Map<String, dynamic>>> voices() async => [
        for (final (name, gender) in [
          ('Xiaoxiao', 'Female'),
          ('Xiaoyi', 'Female'),
          ('Yunxi', 'Male'),
          ('Yunyang', 'Male'),
        ])
          {
            'id': 'zh-CN-${name}Neural',
            'name': name,
            'gender': gender,
            'locale': 'zh-CN',
          },
      ];
}

void main() {
  final output = Platform.environment['DESIGN_CAPTURE_DIR'];
  final fontPath = Platform.environment['DESIGN_CAPTURE_FONT'];
  final base = Platform.environment['DESIGN_CAPTURE_API'];

  setUpAll(() async {
    if (output == null || fontPath == null) return;
    final bytes = File(fontPath).readAsBytesSync();
    await (FontLoader('CaptureSystem')
          ..addFont(Future.value(ByteData.sublistView(bytes))))
        .load();
    final assets = Directory('build/unit_test_assets');
    final manifest = jsonDecode(
      File('${assets.path}/FontManifest.json').readAsStringSync(),
    ) as List;
    for (final entry in manifest) {
      final loader = FontLoader(entry['family'] as String);
      for (final font in entry['fonts'] as List) {
        final bytes = File('${assets.path}/${font['asset']}').readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
      await loader.load();
    }
  });

  for (final (device, size) in [
    ('phone', const Size(390, 844)),
    ('tablet', const Size(1280, 820)),
  ]) {
    for (final page in [
      'login',
      'home',
      'lessons',
      'assignment',
      'materials',
      'personal-home',
      'personal-learning',
      'formal-report',
      'prep',
      'teach',
      'board',
      'board-expanded',
      'board-fullscreen',
      'voice',
      'report',
      'profile',
      'xiaozhi',
      'teacher',
      'progress',
    ]) {
      testWidgets('运行截图 $device $page', (tester) async {
        SharedPreferences.setMockInitialValues({'ai.nickname': '小知'});
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        final online = const {
              'home',
              'personal-home',
              'personal-learning',
              'materials',
              'formal-report',
              'lessons',
              'teach',
              'board',
              'report',
              'profile',
              'assignment'
            }.contains(page) ||
            page.startsWith('board');
        final teaching = TeachingApi(
          base!,
          client:
              HttpOverrides.runWithHttpOverrides(HttpClient.new, _LiveHttp()),
        );
        final api = teaching.transport;
        final state = AppState(api: online ? teaching : null, ownsApi: false)
          ..startSession();
        if (online) state.remoteTopic = state.point.title;
        if (page == 'report') state.sessionActive = false;
        state.messages
          ..clear()
          ..addAll([
            ChatMessage(Role.user, '协方差为零，为什么不能推出独立？'),
            ChatMessage(
                Role.student,
                '我先记录一个反例。设 `Y = X²`，如果 \\(X\\) 关于零对称：\n\n'
                r'$$\operatorname{Cov}(X,Y)=E[X^3]-E[X]E[X^2]=0$$'
                '\n\n**关键点**：即使协方差为零，'
                '\\(Y\\) 的取值仍由 \\(X\\) 决定。\n\n'
                '```python\nxs = [-1, 0, 1]\nys = [x**2 for x in xs]\n```'),
          ]);
        if (page == 'report') state.messages.clear();
        final profile = AiProfileState()..load();
        addTearDown(state.dispose);
        addTearDown(profile.dispose);
        final auth = AuthState(api: api, onServerSettings: () {});
        addTearDown(teaching.close);
        addTearDown(auth.dispose);
        final isTeacher = page == 'teacher' || page == 'progress';
        if (isTeacher || online) {
          await tester.runAsync(() async {
            expect(
                await auth.login(
                  isTeacher ? 'demo_teacher' : 'demo_student',
                  'Demo123456',
                ),
                isTrue);
          });
        }
        final workspace = online
            ? await tester.runAsync(() => StudentWorkspace.load(Repository(api)))
            : null;
        final task = workspace?.tasks
            .where((item) => item.endedSession != null).firstOrNull;
        if (page.startsWith('personal')) {
          SharedPreferences.setMockInitialValues({
            'ai.nickname': '小知',
            'student.learningSpace.${api.baseUrl}:${auth.user!.id}': 'personal',
          });
        }
        if (page == 'formal-report' && task != null) {
          await tester.runAsync(() => state.openSavedSession({
            'id': task.endedSession!,
            'title': task.assignment.title,
            'status': 'completed',
          }));
        }
        final assignment = page == 'progress'
            ? await tester.runAsync(() async => (await Repository(api).assignments()).first)
            : null;
        const shell = RootShell();
        final view = switch (page) {
          'login' => const LoginPage(),
          'prep' => const PrepPage(),
          'assignment' => StudentTaskPage(
              initial: task!, course: workspace!.course(task.assignment.courseId)),
          'materials' => TaskMaterialsPage(task: task!),
          'formal-report' => ReportPage(task: task!),
          'progress' => TeacherProgressPage(
              assignmentId: assignment!.id, title: assignment.title),
          'teach' ||
          'board' ||
          'board-expanded' ||
          'board-fullscreen' =>
            const TeachPage(),
          'voice' => VoiceSettingsPage(
              api: _VoiceCatalog(api),
              preferences: VoicePreferences(api.baseUrl, 1)),
          'teacher' => const TeacherHomePage(),
          _ => shell,
        };
        final theme = AppTheme.light();
        final key = GlobalKey();
        final content = MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme.copyWith(
            textTheme: theme.textTheme.apply(fontFamily: 'CaptureSystem'),
          ),
          home: view,
        );
        await tester.pumpWidget(RepaintBoundary(
          key: key,
          child: AiProfileScope(
            state: profile,
            child: AppScope(
              state: state,
              child: page == 'login' || isTeacher || online
                  ? AuthScope(state: auth, child: content)
                  : content,
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(() => precacheImage(
            const AssetImage('assets/images/xiaozhi.png'),
            tester.element(find.byType(Scaffold).first)));
        await tester.pump();
        if (isTeacher || online) {
          for (var i = 0; i < 10; i++) {
            await tester.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 80)));
            await tester.pump(const Duration(milliseconds: 100));
          }
        }
        final tab = {
          'lessons': '课程',
          'personal-learning': '学习',
          'report': '学情',
          'profile': '我的',
          'xiaozhi': '我的'
        }[page];
        if (tab != null) {
          await tester.tap(find.text(tab).last);
          await tester.pump(const Duration(milliseconds: 400));
        }
        if (page.startsWith('board')) {
          await tester.tap(find.byTooltip('打开手写板'));
          await tester.pump(const Duration(milliseconds: 400));
          final canvas = find.byKey(const Key('handwriting-canvas'));
          for (final (x, y, dx, dy) in [
            (-40.0, -60.0, 32.0, 38.0),
            (-8.0, -60.0, -32.0, 38.0),
            (6.0, -50.0, 27.0, 0.0),
            (6.0, -41.0, 27.0, 0.0),
            (44.0, -59.0, 30.0, 44.0),
            (74.0, -59.0, -30.0, 44.0),
          ]) {
            await tester.dragFrom(
                tester.getCenter(canvas) + Offset(x, y), Offset(dx, dy));
          }
          if (page == 'board-expanded') {
            if (device == 'tablet') {
              await tester.drag(
                find.byKey(const Key('handwriting-split-divider')),
                const Offset(250, 0),
              );
            } else {
              await tester.drag(find.text('手写教学板'), const Offset(0, -160));
            }
            await tester.pumpAndSettle();
          }
          if (page == 'board-fullscreen') {
            await tester.tap(find.byTooltip('全屏书写'));
            await tester.pumpAndSettle();
          }
          if (page != 'board') {
            final edge = tester.getBottomRight(canvas) - const Offset(92, 54);
            await tester.dragFrom(edge, const Offset(53, 0));
            await tester.dragFrom(
                edge + const Offset(10, -15), const Offset(32, 29));
          }
          await tester.pump();
          final surface = tester.getSize(canvas);
          debugPrint('书写区 $device $page ${surface.width} × ${surface.height}');
        }
        expect(tester.takeException(), isNull);
        final boundary =
            key.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1.5);
          final bytes =
              (await image.toByteData(format: ui.ImageByteFormat.png))!
                  .buffer
                  .asUint8List();
          final file = File('$output/$device-$page.png');
          file.parent.createSync(recursive: true);
          file.writeAsBytesSync(bytes);
          image.dispose();
        });
        expect(File('$output/$device-$page.png').existsSync(), isTrue);
      }, skip: output == null || base == null || fontPath == null);
    }
  }
}
