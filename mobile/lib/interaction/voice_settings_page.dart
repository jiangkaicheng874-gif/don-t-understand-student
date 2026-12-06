import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/api_client.dart';
import '../theme/app_theme.dart';
import '../widgets/common.dart';
import 'voice.dart';

class VoiceSettingsPage extends StatefulWidget {
  const VoiceSettingsPage(
      {super.key, required this.api, required this.preferences});
  final VoiceApi api;
  final VoicePreferences preferences;
  @override
  State<VoiceSettingsPage> createState() => _VoiceSettingsPageState();
}

class _VoiceSettingsPageState extends State<VoiceSettingsPage> {
  final _playback = VoicePlayback();
  VoiceSettings _voice = const VoiceSettings();
  List<Map<String, dynamic>>? _catalog;
  String _locale = 'zh-CN';
  String _gender = '全部';
  String? _catalogError;
  bool _saving = false;
  bool _ready = false;
  bool _reduced = false;

  @override
  void initState() {
    super.initState();
    _playback.addListener(_changed);
    _load();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    try {
      final saved = await widget.preferences.load();
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _voice = saved;
        _reduced = prefs.getBool('teaching.reduceMotion') ?? false;
        _ready = true;
      });
    } catch (_) {
      if (mounted) setState(() => _ready = true);
    }
    await _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    setState(() => _catalogError = null);
    try {
      final items = await widget.api.voices();
      if (mounted) setState(() => _catalog = items);
    } catch (e) {
      if (mounted)
        setState(() => _catalogError = e is ApiException
            ? '${e.message}（${e.statusCode}/${e.code}）'
            : '无法读取音色列表。');
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.preferences.save(_voice);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('teaching.reduceMotion', _reduced);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('设置未保存，请重试。')));
      }
    }
  }

  @override
  void dispose() {
    _playback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog ?? [];
    final locales = {'zh-CN', ...catalog.map((e) => e['locale'] as String)}
        .toList()
      ..sort();
    final options = catalog
        .where((v) =>
            v['locale'] == _locale &&
            (_gender == '全部' || v['gender'] == _gender))
        .toList();
    final current =
        catalog.where((item) => item['id'] == _voice.voice).firstOrNull;
    final selected =
        options.any((item) => item['id'] == _voice.voice) ? _voice.voice : null;
    final loading = _playback.state == PlaybackState.loading;
    return Scaffold(
      appBar: AppBar(title: const Text('声音设置'), actions: [
        TextButton(
          onPressed: !_ready || _saving ? null : _save,
          child: Text(_saving ? '保存中…' : '保存'),
        ),
        const SizedBox(width: AppSpace.sm),
      ]),
      body: SafeArea(
        child: AppContent(
          width: AppLayout.form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
                AppSpace.page, AppSpace.md, AppSpace.page, AppSpace.major),
            children: [
              const Text('小知的声音', style: AppText.title),
              const SizedBox(height: AppSpace.sm),
              Text('当前音色 · ${current?['name'] ?? _voice.voice}',
                  style: AppText.footnote),
              const SizedBox(height: AppSpace.lg),
              if (_catalogError case final String error)
                AppNotice(error,
                    error: true,
                    action: TextButton(
                        onPressed: _loadCatalog, child: const Text('重试')))
              else if (_catalog == null)
                const LinearProgressIndicator(),
              Row(children: [
                Expanded(
                  child: _selector(
                    label: '语言',
                    value: _locale,
                    choices: {
                      for (final item in locales)
                        item: item == 'zh-CN' ? '普通话' : item
                    },
                    onChanged: (value) => setState(() => _locale = value),
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: _selector(
                    label: '声音',
                    value: _gender,
                    choices: const {'全部': '全部', 'Female': '女声', 'Male': '男声'},
                    onChanged: (value) => setState(() => _gender = value),
                  ),
                ),
              ]),
              if (options.isNotEmpty) ...[
                const SizedBox(height: AppSpace.md),
                _selector(
                  label: '音色',
                  value: selected,
                  choices: {
                    for (final item in options)
                      item['id'] as String: item['name'] as String
                  },
                  onChanged: (value) =>
                      setState(() => _voice = _voice.copyWith(voice: value)),
                ),
              ],
              const SizedBox(height: AppSpace.md),
              SoftCard(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _adjustment(
                          '语速',
                          '${_voice.rate}%',
                          _voice.rate,
                          35,
                          14,
                          (value) => setState(
                              () => _voice = _voice.copyWith(rate: value))),
                      const Divider(),
                      const SizedBox(height: AppSpace.md),
                      _adjustment(
                          '音调',
                          '${_voice.pitch} Hz',
                          _voice.pitch,
                          40,
                          16,
                          (value) => setState(
                              () => _voice = _voice.copyWith(pitch: value))),
                      Wrap(spacing: AppSpace.sm, children: [
                        OutlinedButton.icon(
                          icon: const Icon(Icons.play_arrow_outlined),
                          label: Text(loading ? '正在合成…' : '试听微软音色'),
                          onPressed: loading
                              ? null
                              : () {
                                  final voice = _voice;
                                  _playback.play('preview',
                                      () => widget.api.preview(voice),
                                      voice: voice.voice,
                                      cacheKey: (
                                        voice.voice,
                                        voice.rate,
                                        voice.pitch
                                      ));
                                },
                        ),
                        if (_playback.selected != null)
                          TextButton(
                              onPressed: _playback.stop,
                              child: const Text('停止试听')),
                      ]),
                    ]),
              ),
              const SectionHeader('播放偏好'),
              InsetGroup(children: [
                SwitchListTile(
                  title: const Text('自动朗读新回复'),
                  value: _voice.autoRead,
                  onChanged: (value) =>
                      setState(() => _voice = _voice.copyWith(autoRead: value)),
                ),
                SwitchListTile(
                  title: const Text('减少小知动画'),
                  value: _reduced,
                  onChanged: (value) => setState(() => _reduced = value),
                ),
              ]),
              if (_playback.error case final String error) ...[
                const SizedBox(height: AppSpace.md),
                AppNotice(error, error: true),
              ],
              ExpansionTile(
                title: const Text('本机播放诊断', style: AppText.callout),
                tilePadding: EdgeInsets.zero,
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.speaker_outlined),
                    label: const Text('播放本机测试音'),
                    onPressed: _playback.testOutput,
                  ),
                  if (_playback.diagnostic.isNotEmpty)
                    SelectableText(_playback.diagnostic,
                        style: AppText.footnote),
                ],
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() {
                    _voice = const VoiceSettings();
                    _reduced = false;
                  }),
                  child: const Text('恢复默认设置'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _selector({
    required String label,
    required String? value,
    required Map<String, String> choices,
    required ValueChanged<String> onChanged,
  }) =>
      InputDecorator(
        decoration: InputDecoration(labelText: label),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: value,
            isExpanded: true,
            isDense: true,
            hint: const Text('请选择'),
            items: [
              for (final MapEntry(key: key, value: name) in choices.entries)
                DropdownMenuItem(
                    value: key,
                    child: Text(name,
                        maxLines: 1, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) {
              if (value != null) onChanged(value);
            },
          ),
        ),
      );

  Widget _adjustment(String label, String display, int value, int range,
          int divisions, ValueChanged<int> change) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(label, style: AppText.callout)),
          Text(display, style: AppText.footnote),
        ]),
        Semantics(
          label: label,
          child: Slider(
              value: value.toDouble(),
              min: -range.toDouble(),
              max: range.toDouble(),
              divisions: divisions,
              label: display,
              onChanged: (value) => change(value.round())),
        ),
      ]);
}
