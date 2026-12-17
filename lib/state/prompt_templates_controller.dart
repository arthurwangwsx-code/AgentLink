import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PromptTemplate {
  final String id;
  final String slashName;
  final String title;
  final String body;
  final bool isBuiltIn;
  final bool isRemote;

  const PromptTemplate({
    required this.id,
    required this.slashName,
    required this.title,
    required this.body,
    this.isBuiltIn = false,
    this.isRemote = false,
  });

  String expand({String workspace = '', String selection = ''}) {
    return body
        .replaceAll('{workspace}', workspace)
        .replaceAll('{selection}', selection);
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'slash': slashName,
    'title': title,
    'body': body,
  };

  factory PromptTemplate.fromJson(Map<String, dynamic> json) => PromptTemplate(
    id: json['id'] as String? ?? '',
    slashName: json['slash'] as String? ?? '',
    title: json['title'] as String? ?? '',
    body: json['body'] as String? ?? '',
  );
}

/// Manages reusable local slash prompt presets and remote workspace command
/// templates (e.g. `.claude/commands/*.md`, `.agents/workflows/*.md`).
class PromptTemplatesController extends ChangeNotifier {
  static const _storageKey = 'promptTemplatesV1';

  static const List<PromptTemplate> builtInTemplates = [
    PromptTemplate(
      id: 'tpl_review',
      slashName: 'review',
      title: 'Code review',
      body:
          'Review the current git changes in {workspace} for correctness, edge cases, security risks, and test coverage.',
      isBuiltIn: true,
    ),
    PromptTemplate(
      id: 'tpl_commit',
      slashName: 'commit',
      title: 'Draft commit message',
      body:
          'Inspect `git status` and `git diff` in {workspace}, then propose a concise conventional commit message.',
      isBuiltIn: true,
    ),
    PromptTemplate(
      id: 'tpl_test',
      slashName: 'test',
      title: 'Run & fix tests',
      body:
          'Run the test suite in {workspace}, summarize failures, and propose minimal targeted fixes.',
      isBuiltIn: true,
    ),
    PromptTemplate(
      id: 'tpl_explain',
      slashName: 'explain',
      title: 'Explain architecture',
      body:
          'Explain the core architecture, entry points, and data flow of {workspace} concisely.',
      isBuiltIn: true,
    ),
  ];

  final List<PromptTemplate> customTemplates = [];
  final List<PromptTemplate> remoteTemplates = [];

  List<PromptTemplate> get allTemplates => [
    ...builtInTemplates,
    ...customTemplates,
    ...remoteTemplates,
  ];

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_storageKey) ?? const [];
      customTemplates
        ..clear()
        ..addAll(
          list
              .map((s) {
                try {
                  return PromptTemplate.fromJson(
                    jsonDecode(s) as Map<String, dynamic>,
                  );
                } catch (_) {
                  return null;
                }
              })
              .whereType<PromptTemplate>()
              .where((t) => t.slashName.isNotEmpty),
        );
      notifyListeners();
    } catch (_) {}
  }

  Future<void> saveTemplate(PromptTemplate template) async {
    final idx = customTemplates.indexWhere((t) => t.id == template.id);
    if (idx >= 0) {
      customTemplates[idx] = template;
    } else {
      customTemplates.add(template);
    }
    notifyListeners();
    await _persist();
  }

  Future<void> deleteTemplate(String id) async {
    customTemplates.removeWhere((t) => t.id == id);
    notifyListeners();
    await _persist();
  }

  void setRemoteTemplates(List<PromptTemplate> templates) {
    remoteTemplates
      ..clear()
      ..addAll(templates);
    notifyListeners();
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        _storageKey,
        customTemplates.map((t) => jsonEncode(t.toJson())).toList(),
      );
    } catch (_) {}
  }
}
