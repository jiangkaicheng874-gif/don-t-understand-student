import 'package:flutter/material.dart';

import 'data/api_client.dart';
import 'state/auth_state.dart';
import 'teacher/teacher_repository.dart';
import 'teacher/teacher_workspace.dart';
import 'theme/app_theme.dart';

void main() {
  const configured = String.fromEnvironment('TEACHING_API_BASE_URL');
  final baseUrl =
      configured.isEmpty ? Uri.base.resolve('/api/v1').toString() : configured;
  runApp(TeacherWebApp(baseUrl: baseUrl));
}

class TeacherWebApp extends StatefulWidget {
  const TeacherWebApp({super.key, required this.baseUrl});
  final String baseUrl;

  @override
  State<TeacherWebApp> createState() => _TeacherWebAppState();
}

class _TeacherWebAppState extends State<TeacherWebApp> {
  final navigator = GlobalKey<NavigatorState>();
  late final api = ApiClient.browser(baseUrl: widget.baseUrl);
  late final repository = TeacherRepository(api);
  late final auth = AuthState(api: api);

  @override
  void initState() {
    super.initState();
    auth.addListener(closeProtectedRoutes);
    auth.restore();
  }

  void closeProtectedRoutes() {
    if (!auth.isTeacher) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !auth.isTeacher) {
          navigator.currentState?.popUntil((route) => route.isFirst);
        }
      });
    }
  }

  @override
  void dispose() {
    auth.removeListener(closeProtectedRoutes);
    auth.dispose();
    api.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AuthScope(
        state: auth,
        child: MaterialApp(
          title: '不懂同学 · 教师端',
          navigatorKey: navigator,
          theme: AppTheme.light(fontFallback: const ['Teacher Sans SC']),
          debugShowCheckedModeBanner: false,
          home: ListenableBuilder(
            listenable: auth,
            builder: (context, _) {
              if (auth.restoring) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              if (auth.isTeacher) {
                return TeacherWorkspace(repository: repository);
              }
              return const TeacherLogin();
            },
          ),
        ),
      );
}

class TeacherLogin extends StatefulWidget {
  const TeacherLogin({super.key});

  @override
  State<TeacherLogin> createState() => _TeacherLoginState();
}

class _TeacherLoginState extends State<TeacherLogin> {
  final form = GlobalKey<FormState>();
  final username = TextEditingController();
  final password = TextEditingController();

  @override
  void dispose() {
    username.dispose();
    password.dispose();
    super.dispose();
  }

  void submit(AuthState auth) {
    if (form.currentState!.validate()) {
      auth.login(username.text, password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: SizedBox(
            width: 400,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Form(
                  key: form,
                  child: AutofillGroup(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '不懂同学 · 教师端',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                        const SizedBox(height: 24),
                        if (auth.isLoggedIn) ...[
                          const Text('当前账号为学生，请切换至教师账号。'),
                          const SizedBox(height: 16),
                          OutlinedButton(
                            onPressed: auth.logout,
                            child: const Text('退出并切换账号'),
                          ),
                        ] else ...[
                          TextFormField(
                            controller: username,
                            enabled: !auth.busy,
                            autofillHints: const [AutofillHints.username],
                            decoration: const InputDecoration(labelText: '账号'),
                            validator: (value) =>
                                value!.trim().isEmpty ? '请输入账号' : null,
                            textInputAction: TextInputAction.next,
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: password,
                            enabled: !auth.busy,
                            obscureText: true,
                            autofillHints: const [AutofillHints.password],
                            decoration: const InputDecoration(labelText: '密码'),
                            validator: (value) =>
                                value!.isEmpty ? '请输入密码' : null,
                            onFieldSubmitted: (_) => submit(auth),
                          ),
                          if (auth.errorMessage ?? auth.noticeMessage
                              case final String message)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(
                                message,
                                style: const TextStyle(color: AppColors.red),
                              ),
                            ),
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: auth.busy ? null : () => submit(auth),
                            child: Text(auth.busy ? '登录中…' : '登录'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
