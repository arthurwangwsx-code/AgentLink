import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/host_profile.dart';
import '../storage/secure_credentials_store.dart';
import '../transport/http_ws/gateway_transport.dart';

class Assistant {
  final String id, name, prompt;
  final (String, String)? binding;
  final bool pinned;
  final String mode;
  const Assistant(
    this.id,
    this.name,
    this.prompt, {
    this.binding,
    this.pinned = false,
    this.mode = 'standard',
  });
  Assistant pin() => Assistant(
    id,
    name,
    prompt,
    binding: binding,
    pinned: !pinned,
    mode: mode,
  );
  Assistant localized(bool zh) => id == 'general'
      ? Assistant(id, zh ? '通用助手' : 'General assistant', prompt)
      : this;
}

class LocalCatalog {
  final SecureCredentialsStore credentials;
  LocalCatalog(this.credentials);
  static const channelsKey = 'directModelChannelsV1';
  static const assistantsKey = 'localAssistantsV1';
  static const defaults = [
    Assistant(
      'general',
      'General assistant',
      'Be a helpful personal assistant.',
    ),
    Assistant(
      'code',
      'Code',
      'Help with software engineering. Inspect before editing.',
    ),
    Assistant(
      'ops',
      'SSH',
      'Help operate servers. Prefer read-only diagnostics.',
    ),
  ];
  static const defaultKey = 'localPreferredV1';
  static const disabledKey = 'disabledChannelsV1';
  Future<List<String>> preferred() async =>
      (await SharedPreferences.getInstance()).getStringList(defaultKey) ?? [];
  Future<void> prefer(String channel, String model, String assistant) async {
    await (await SharedPreferences.getInstance()).setStringList(defaultKey, [
      channel,
      model,
      assistant,
    ]);
  }

  Future<Set<String>> disabled() async =>
      ((await SharedPreferences.getInstance()).getStringList(disabledKey) ??
              <String>[])
          .toSet();
  Future<void> toggle(String id) async {
    final ids = await disabled();
    if (!ids.remove(id)) ids.add(id);
    await (await SharedPreferences.getInstance()).setStringList(
      disabledKey,
      ids.toList(),
    );
  }

  Future<List<ModelChannelProfile>> channels() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      for (final raw in prefs.getStringList(channelsKey) ?? <String>[])
        ModelChannelProfile.fromJson(jsonDecode(raw)),
    ];
  }

  Future<String> key(String id) async =>
      (await credentials.read('channel:$id'))?.password ?? '';
  Future<void> save(
    ModelChannelProfile channel,
    String secret, {
    bool keepSecret = false,
  }) async {
    channel.endpoint('models', secret);
    final list = await channels();
    final i = list.indexWhere((c) => c.id == channel.id);
    if (i >= 0 && list[i].normalizedBaseUrl != channel.normalizedBaseUrl) {
      throw const FormatException();
    }
    if (!keepSecret &&
        !await credentials.save(
          'channel:${channel.id}',
          AuthCredential.password(secret),
        )) {
      throw StateError('Secure storage');
    }
    channel = ModelChannelProfile.fromJson({
      ...channel.toJson(),
      'revision': DateTime.now().microsecondsSinceEpoch,
    });
    if (i < 0) {
      list.add(channel);
    } else {
      list[i] = channel;
    }
    await _persist(list);
  }

  Future<void> delete(String id) async {
    final list = await channels();
    list.removeWhere((c) => c.id == id);
    await _persist(list);
    await credentials.delete('channel:$id');
  }

  Future<void> _persist(List<ModelChannelProfile> list) async {
    if (!await (await SharedPreferences.getInstance()).setStringList(
      channelsKey,
      list.map((c) => jsonEncode(c.toJson())).toList(),
    )) {
      throw StateError('Storage unavailable');
    }
  }

  Future<List<Assistant>> assistants() async {
    final prefs = await SharedPreferences.getInstance();
    return [
      ...defaults,
      for (final raw in prefs.getStringList(assistantsKey) ?? <String>[])
        _decode(jsonDecode(raw)),
    ];
  }

  Future<List<Assistant>> visible() async {
    final pref = await preferred();
    final all = await assistants();
    final items = all.where(
      (a) =>
          a.id == 'general' ||
          !defaults.contains(a) ||
          pref.length == 3 && pref.last == a.id,
    );
    return [...items.where((a) => a.pinned), ...items.where((a) => !a.pinned)];
  }

  Future<List<(ModelChannelProfile, String)>> choices() async {
    final off = await disabled();
    return [
      for (final c in await channels())
        if (!off.contains(c.id) && c.protocol != GatewayProtocol.openClawWs)
          for (final m in c.modelIds.toSet()) (c, m),
    ];
  }

  Future<(ModelChannelProfile, String)?> resolve(Assistant a) async {
    final p = await preferred();
    final b = a.binding ?? (p.length == 3 ? (p.first, p[1]) : null);
    return (await choices()).where((v) => (v.$1.id, v.$2) == b).firstOrNull;
  }

  Assistant _decode(List v) => Assistant(
    v[0],
    v[1],
    v[2],
    binding: v.length > 4 && v[3] != null
        ? (v[3] as String, v[4] as String)
        : null,
    pinned: v.length > 5 && v[5] == true,
    mode: v.length > 6 ? v[6] : 'standard',
  );
  Future<void> updateAssistant(Assistant item, {bool remove = false}) async {
    final list = await assistants();
    list.removeWhere((a) => a.id == item.id || defaults.contains(a));
    if (!remove) list.add(item);
    final p = await preferred();
    if (remove && p.length == 3 && p.last == item.id) {
      await prefer(p.first, p[1], 'general');
    }
    await (await SharedPreferences.getInstance()).setStringList(assistantsKey, [
      for (final a in list)
        jsonEncode([
          a.id,
          a.name,
          a.prompt,
          a.binding?.$1,
          a.binding?.$2,
          a.pinned,
          a.mode,
        ]),
    ]);
  }
}
