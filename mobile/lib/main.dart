import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'data/teaching_api.dart';
import 'pages/login_page.dart';
import 'pages/root_shell.dart';
import 'pages/server_connection_page.dart';
import 'pages/teacher_home_page.dart';
import 'state/ai_profile_state.dart';
import 'state/app_state.dart';
import 'state/auth_state.dart';
import 'theme/app_theme.dart';
import 'widgets/xiaozhi.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // 内容绘制到系统栏下方，系统栏本身用透明/白色，不让系统画黑底
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(appOverlayStyle);
  runApp(const BudongApp());
}

/// 启动流程：
/// 1. 没有服务地址时 → 连接页（A 同学的局域网发现）
/// 2. 有地址 → 登录页（B 同学的身份分流）
/// 3. 登录后按角色进学生四 Tab / 教师工作台
class BudongApp extends StatefulWidget {
  const BudongApp({super.key, this.api});

  /// 测试注入：跳过连接与登录，直接进主界面
  final TeachingApi? api;

  @override
  State<BudongApp> createState() => _BudongAppState();
}

class _BudongAppState extends State<BudongApp> {
  static const String _envBase = String.fromEnvironment('TEACHING_API_BASE_URL');

  final AuthState _auth = AuthState();
  final AiProfileState _aiProfile = AiProfileState();

  AppState? _state;
  String? _stateBase;
  String? _connectedBase;
  bool _booted = false;

  @override
  void initState() {
    super.initState();
    _auth.addListener(_syncToken);
  }

  @override
  void dispose() {
    _auth.removeListener(_syncToken);
    _state?.dispose();
    _auth.dispose();
    _aiProfile.dispose();
    super.dispose();
  }

  /// 服务地址来源：连接页 > 编译参数 > Web 本地兜底
  String? _resolveBase() {
    if (_connectedBase != null) return _connectedBase;
    if (_envBase.isNotEmpty) return _envBase;
    if (kIsWeb) return 'http://127.0.0.1:8000/api/v1';
    return null;
  }

  AppState _ensureState(String base) {
    if (_state == null || _stateBase != base) {
      final previous = _state;
      // Web 不支持 dart:io 的 HttpClient（A 的 TeachingApi 用它），
      // 浏览器预览时退回本地会话；登录与作业列表仍走 http 包的真实接口。
      _state = kIsWeb ? AppState() : AppState(api: TeachingApi(base));
      _stateBase = base;
      _auth.api.baseUrl = base;
      if (!_booted) {
        _booted = true;
        _auth.restore();
        _aiProfile.load();
      }
      if (previous != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
      }
    }
    return _state!;
  }

  /// 登录拿到的令牌同步给 A 的会话层
  void _syncToken() {
    final token = _auth.api.token;
    final state = _state;
    if (token == null || token.isEmpty) return;
    state?.api?.adoptToken(token);
  }

  @override
  Widget build(BuildContext context) {
    final injected = widget.api;
    if (injected != null) {
      return _shell(state: AppState(api: injected), home: const RootShell());
    }

    final base = _resolveBase();
    if (base == null) {
      return MaterialApp(
        title: '不懂同学',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        home: ServerConnectionPage(
          onConnect: (uri) => setState(() => _connectedBase = uri.toString()),
        ),
      );
    }

    return _shell(state: _ensureState(base), home: const _AuthGate());
  }

  Widget _shell({required AppState state, required Widget home}) {
    return AiProfileScope(
      state: _aiProfile,
      child: AuthScope(
        state: _auth,
        child: AppScope(
          state: state,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: appOverlayStyle,
            child: MaterialApp(
              title: '不懂同学',
              debugShowCheckedModeBanner: false,
              theme: AppTheme.light(),
              builder: (context, child) =>
                  ColoredBox(color: AppColors.background, child: child ?? const SizedBox.shrink()),
              home: home,
            ),
          ),
        ),
      ),
    );
  }
}

class _AuthGate extends StatelessWidget {
  const _AuthGate();

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final Widget page;
    if (auth.restoring) {
      page = const _Splash(key: ValueKey('splash'));
    } else if (!auth.isLoggedIn) {
      page = const LoginPage(key: ValueKey('login'));
    } else if (auth.isTeacher) {
      page = const TeacherHomePage(key: ValueKey('teacher'));
    } else {
      page = const RootShell(key: ValueKey('student'));
    }
    // 不用 AnimatedSwitcher：切换时旧子树与 InheritedNotifier 同时卸载会触发
    // framework 的 _dependents.isEmpty 断言（Web/Android 都复现过）
    return page;
  }
}

class _Splash extends StatelessWidget {
  const _Splash({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            XiaozhiImage(height: 116),
            SizedBox(height: 20),
            SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4)),
          ],
        ),
      ),
    );
  }
}
