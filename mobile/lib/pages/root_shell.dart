import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/repository.dart';
import '../data/student_workspace.dart';
import '../state/ai_profile_state.dart';
import '../state/app_state.dart';
import '../state/auth_state.dart';
import '../widgets/adaptive_shell.dart';
import '../widgets/nickname_sheet.dart';
import 'student_settings_page.dart';
import 'student_workspace_pages.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> {
  LearningSpace _space = LearningSpace.personal;
  String? _identity;
  Future<StudentWorkspace>? _data;
  bool _spaceReady = false;
  int _selection = 0;
  bool? _activeSession;
  int? _sessionId;
  AppState? _observed;
  late Future<SharedPreferences> _prefs;

  @override
  void initState() {
    super.initState();
    _prefs = SharedPreferences.getInstance();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeAskNickname());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = AuthScope.maybeOf(context);
    final user = auth?.user;
    final identity =
        user == null ? 'offline' : '${auth!.api.baseUrl}:${user.id}';
    final state = AppScope.of(context);
    if (!identical(_observed, state)) {
      _observed?.removeListener(_sessionChanged);
      _observed = state..addListener(_sessionChanged);
      _activeSession = state.sessionActive;
      _sessionId = state.remoteSessionId;
    }
    if (identity == _identity) return;
    _identity = identity;
    _spaceReady = false;
    _data = user == null
        ? Future.value(StudentWorkspace.empty)
        : StudentWorkspace.load(Repository(auth!.api));
    _restore(
        identity, user == null ? LearningSpace.personal : LearningSpace.campus);
  }

  String _prefKey(String identity) => 'student.learningSpace.$identity';

  Future<void> _restore(String identity, LearningSpace fallback) async {
    final selection = _selection;
    var space = fallback;
    try {
      final saved = (await _prefs).getString(_prefKey(identity));
      space = LearningSpace.values
              .where((item) => item.name == saved)
              .firstOrNull ??
          fallback;
    } catch (_) {
      // Local preferences are optional.
    }
    if (mounted && _identity == identity && _selection == selection) {
      setState(() {
        _space = space;
        _spaceReady = true;
      });
    }
  }

  void _choose(LearningSpace space) {
    final identity = _identity!;
    _selection++;
    setState(() {
      _space = space;
      _spaceReady = true;
    });
    _saveSpace(identity, space);
  }

  Future<void> _saveSpace(String identity, LearningSpace space) async {
    try {
      await (await _prefs).setString(_prefKey(identity), space.name);
    } catch (_) {
      if (mounted && _identity == identity) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('本次切换已应用，偏好保存失败。')));
      }
    }
  }

  void _sessionChanged() {
    final state = _observed!;
    if (_sessionId == state.remoteSessionId &&
        _activeSession == state.sessionActive) return;
    _sessionId = state.remoteSessionId;
    _activeSession = state.sessionActive;
    if (state.onlineTeaching) _refresh();
  }

  void _refresh() {
    if (!mounted) return;
    final auth = AuthScope.maybeOf(context);
    if (auth?.user == null) return;
    final data = StudentWorkspace.load(Repository(auth!.api));
    setState(() {
      _data = data;
    });
  }

  Future<void> _maybeAskNickname() async {
    if (!mounted || AuthScope.maybeOf(context) == null) return;
    var profile = AiProfileScope.of(context);
    if (!profile.loaded) {
      await Future<void>.delayed(const Duration(milliseconds: 350));
      if (!mounted) return;
      profile = AiProfileScope.of(context);
    }
    if (profile.needsNaming) await showNicknameSheet(context);
  }

  @override
  void dispose() {
    _observed?.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return AdaptiveShell(
      title: '不懂同学',
      subtitle: _space.label,
      selected: state.tab,
      onSelect: state.selectTab,
      destinations: [
        const (Icons.home_outlined, '首页'),
        (Icons.menu_book_outlined, _space.tab),
        const (Icons.bar_chart_outlined, '学情'),
        const (Icons.person_outline, '我的'),
      ],
      child: FutureBuilder<StudentWorkspace>(
        key: ValueKey(_identity),
        future: _data,
        builder: (context, snapshot) {
          if (!_spaceReady)
            return const Center(child: CircularProgressIndicator());
          if (state.tab == 3) {
            return StudentSettingsPage(
                space: _space,
                onChanged: _choose,
                courses: snapshot.data?.courses ?? const []);
          }
          return StudentWorkspacePage(
              key: ValueKey((_space, state.tab)),
              space: _space,
              tab: state.tab,
              snapshot: snapshot,
              refresh: _refresh);
        },
      ),
    );
  }
}
