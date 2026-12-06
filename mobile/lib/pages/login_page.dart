import 'package:flutter/material.dart';

import '../state/auth_state.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import '../widgets/xiaozhi.dart';

/// 登录页：账号密码 → POST /auth/login，成功后由 AuthGate 按角色分流
class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _obscure = true;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    await AuthScope.of(context).login(_username.text, _password.text);
  }

  void _useDemo(String username) {
    setState(() {
      _username.text = username;
      _password.text = 'Demo123456';
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final message = auth.errorMessage ?? auth.noticeMessage;

    return Scaffold(
      backgroundColor: AppColors.card,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpace.section),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - AppSpace.section * 2)
                    .clamp(0.0, double.infinity),
              ),
              child: Center(
                child: SizedBox(
                  width: 360,
                  child: AutofillGroup(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: XiaozhiImage(height: 98)),
                        const SizedBox(height: AppSpace.md),
                        const Text('不懂同学',
                            textAlign: TextAlign.center,
                            style: AppText.largeTitle),
                        const SizedBox(height: AppSpace.sm),
                        const Text('讲给小知听，理清自己的思路。',
                            textAlign: TextAlign.center,
                            style: AppText.footnote),
                        const SizedBox(height: AppSpace.major),
                        TextField(
                          controller: _username,
                          autofillHints: const [AutofillHints.username],
                          autocorrect: false,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: '账号',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                        ),
                        const SizedBox(height: AppSpace.md),
                        TextField(
                          controller: _password,
                          autofillHints: const [AutofillHints.password],
                          obscureText: _obscure,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: '密码',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: AppToolButton(
                              label: _obscure ? '显示密码' : '隐藏密码',
                              onPressed: () =>
                                  setState(() => _obscure = !_obscure),
                              icon: _obscure
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        if (message != null) ...[
                          const SizedBox(height: AppSpace.md),
                          AppNotice(message, error: auth.errorMessage != null),
                        ],
                        const SizedBox(height: AppSpace.lg),
                        PrimaryButton(
                          label: auth.busy ? '登录中…' : '登录',
                          onPressed: auth.busy ? null : _submit,
                        ),
                        const SizedBox(height: AppSpace.section),
                        const Divider(),
                        const SizedBox(height: AppSpace.sm),
                        Wrap(
                            alignment: WrapAlignment.center,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              const Text('演示账号', style: AppText.footnote),
                              TextButton(
                                  onPressed: () => _useDemo('demo_student'),
                                  child: const Text('学生')),
                              TextButton(
                                  onPressed: () => _useDemo('demo_teacher'),
                                  child: const Text('教师')),
                            ]),
                        if (auth.onServerSettings != null)
                          Center(
                            child: TextButton.icon(
                              onPressed: auth.onServerSettings,
                              icon: const Icon(Icons.dns_outlined, size: 18),
                              label: const Text('连接设置'),
                            ),
                          ),
                        Text(auth.api.baseUrl,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption),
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
