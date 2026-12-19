import 'dart:convert';

import 'package:yaml/yaml.dart';

import 'hub_store.dart';
import 'model_provider.dart';
import 'recall.dart';

class SkillLibrary {
  final HubStore db;
  final String agent;
  final String? project;
  SkillLibrary(this.db, this.agent, this.project);
  static Json parse(String markdown) {
    if (utf8.encode(markdown).length > 64000) throw const FormatException();
    final match = RegExp(r'^---\n([\s\S]+?)\n---\n([\s\S]+)$')
        .firstMatch(markdown.trim().replaceAll('\r\n', '\n'));
    if (match == null) throw const FormatException();
    final meta = loadYaml(match[1]!);
    if (meta is! Map) throw const FormatException();
    final name = meta['name'], description = meta['description'];
    if (name is! String ||
        !RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$').hasMatch(name) ||
        name.length > 64 ||
        description is! String ||
        description.trim().isEmpty ||
        description.length > 1024) {
      throw const FormatException();
    }
    return {'name': name, 'description': description, 'body': match[2]!.trim()};
  }

  List<Json> get available => db
      .list('skill')
      .where(
        (e) =>
            e['agent'] == agent &&
            e['enabled'] == true &&
            (e['project'] == null || e['project'] == project),
      )
      .toList();
  List<Json> search(String q) => [
    for (final e in available)
      if ('${e["name"]} ${e["description"]}'.toLowerCase().contains(
        q.toLowerCase(),
      ))
        {
          'name': e['name'],
          'description': e['description'],
          'version': e['version'],
        },
  ];
  Json get(String name) => available.singleWhere(
    (e) => e['name'] == name,
    orElse: () => throw const ModelFailure('Skill unavailable · 请重新选择技能'),
  );
  List<Json> resolve(String text) {
    final chosen = <String, Json>{};
    for (final m in RegExp(r'@\{skill:([^}]+)\}').allMatches(text)) {
      final parts = m[1]!.split('#');
      final skill = get(parts.first);
      if (parts.length != 2 ||
          parts.last != '${skill["id"]}.${skill["version"]}') {
        throw const ModelFailure('Skill changed · 技能已变更，请重新选择');
      }
      chosen[parts.first] = skill;
    }
    final words = Recall.terms(text);
    for (final e in available) {
      if (chosen.length >= 2) break;
      if (e['auto'] == true &&
          (text.toLowerCase().contains(e['name']) ||
              Recall.terms(e['description']).intersection(words).length >= 2)) {
        chosen[e['name']] = e;
      }
    }
    return chosen.values.toList();
  }

  static String token(Json e) =>
      '@{skill:${e["name"]}#${e["id"]}.${e["version"]}}';
}
