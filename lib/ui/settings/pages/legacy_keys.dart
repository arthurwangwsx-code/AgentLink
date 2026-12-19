import 'package:adaptive_ui/surfaces.dart';
import 'package:flutter/material.dart';

import '../../../runtime/local_catalog.dart';
import '../../../state/connection_controller.dart';
import '../../../transport/http_ws/gateway_transport.dart';
import 'local_controls.dart';

typedef LegacyKey = ({
  String source,
  String variable,
  String value,
  Future<void> Function() remove,
});
List<LegacyKey> legacyKeys(ConnectionController conn) {
  final found = <LegacyKey>[];
  void collect(
    String title,
    Map<String, String> env,
    Future<void> Function(Map<String, String>) save,
  ) {
    for (final k in [
      'OPENAI_API_KEY',
      'ANTHROPIC_API_KEY',
      'ANTHROPIC_AUTH_TOKEN',
    ]) {
      final value = env[k];
      if (value == null || value.trim().isEmpty) continue;
      found.add((
        source: title,
        variable: k,
        value: value,
        remove: () => save({...env}..remove(k)),
      ));
    }
  }

  for (final h in conn.savedHosts.values) {
    collect(h.displayLabel, h.envVars, (env) async {
      if (!identical(conn.savedHosts[h.hostKey], h)) {
        throw StateError('changed');
      }
      await conn.saveHostProfile(h.copyWith(envVars: env));
    });
  }
  for (final a in conn.customAgents) {
    collect(a.title, a.envVars, (env) async {
      if (!conn.customAgents.any((v) => identical(a, v))) {
        throw StateError('changed');
      }
      await conn.saveCustomAgent(a.copyWith(envVars: env));
    });
  }
  for (final e in conn.backendConfigs.entries) {
    final host = conn.savedHosts.keys
        .where((k) => e.key.startsWith('$k::'))
        .firstOrNull;
    if (host == null) continue;
    collect(conn.savedHosts[host]!.displayLabel, e.value.envVars, (env) async {
      if (!identical(conn.backendConfigs[e.key], e.value)) {
        throw StateError('changed');
      }
      await conn.saveBackendConfig(
        host,
        e.key.substring(host.length + 2),
        e.value.copyWith(envVars: env),
      );
    });
  }
  return found;
}

Future<void> migrateKey(
  BuildContext context,
  LocalCatalog catalog,
  LegacyKey item,
  List<ModelChannelProfile> channels,
) async {
  String t(String zh, String en) => localText(context, zh, en);
  final options = channels
      .where(
        (c) =>
            c.normalizedBaseUrl.startsWith('https://') &&
            c.protocol != GatewayProtocol.openClawWs &&
            c.bearer == (item.variable == 'ANTHROPIC_AUTH_TOKEN') &&
            (c.protocol == GatewayProtocol.anthropicMessages) ==
                item.variable.startsWith('ANTHROPIC'),
      )
      .toList();
  final dest = await adaptiveSheet<ModelChannelProfile>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(
            title: Text(item.variable),
            subtitle: Text(
              t(
                '选择一个已配置的 HTTPS 渠道。不同的已有密钥不会被覆盖。',
                'Choose an HTTPS channel. A different saved key will never be overwritten.',
              ),
            ),
          ),
          for (final ch in options)
            ListTile(
              title: Text(ch.name),
              subtitle: Text(ch.baseUrl),
              onTap: () => Navigator.pop(c, ch),
            ),
        ],
      ),
    ),
  );
  if (!context.mounted ||
      dest == null ||
      !await confirmLocal(
        context,
        t(
          '将 ${item.source} 的 ${item.variable} 存入 ${dest.name} 的安全存储？该渠道请求将发往 ${dest.baseUrl}。验证后移除旧环境变量，原启动命令可能需要重新配置。',
          'Move ${item.variable} from ${item.source} to secure storage for ${dest.baseUrl}? After verification the old variable will be removed. Existing launchers may need reconfiguration.',
        ),
      )) {
    return;
  }
  final current =
      (await catalog.credentials.read(
        'channel:${dest.id}',
        strict: true,
      ))?.password ??
      '';
  if (current.isNotEmpty && current != item.value) throw StateError('occupied');
  await catalog.save(dest, item.value);
  if (await catalog.key(dest.id) != item.value) {
    throw StateError('verification');
  }
  await item.remove();
}
