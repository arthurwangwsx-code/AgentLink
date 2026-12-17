import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../domain/host_profile.dart';
import 'settings_home_page.dart';
import 'settings_registry.dart';

class SettingsRouter {
  static PageRoute<T> adaptiveRoute<T>(Widget page) => Platform.isIOS
      ? CupertinoPageRoute<T>(builder: (_) => page)
      : MaterialPageRoute<T>(builder: (_) => page);

  static Future<T?> pushPage<T>(BuildContext context, Widget page) {
    return Navigator.of(context).push<T>(adaptiveRoute<T>(page));
  }

  static Future<void> open(
    BuildContext context,
    SettingsDependencies deps, {
    SettingsRouteId route = SettingsRouteId.home,
    HostProfile? initialHost,
    SettingsRegistry? registry,
  }) {
    final resolvedRegistry = registry ?? SettingsRegistry.standard();
    if (route == SettingsRouteId.home) {
      return pushPage<void>(
        context,
        SettingsHomePage(deps: deps, registry: resolvedRegistry),
      );
    }
    final entry = resolvedRegistry.findByRoute(route);
    if (entry == null) {
      return pushPage<void>(
        context,
        SettingsHomePage(deps: deps, registry: resolvedRegistry),
      );
    }
    return pushPage<void>(
      context,
      entry.pageBuilder(context, deps, initialHost: initialHost),
    );
  }

  static void returnToChat(BuildContext context) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}
