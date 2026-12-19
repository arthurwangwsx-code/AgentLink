import 'package:flutter/services.dart';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';

export 'settings.dart';
export 'symbols.dart';
export 'surfaces.dart';

enum SurfaceStyle { platform, translucent, solid }

@immutable
class UiTokens extends ThemeExtension<UiTokens> {
  final SurfaceStyle style;
  final bool motion;
  final bool nativeGlass;
  const UiTokens({
    this.style = SurfaceStyle.platform,
    this.motion = true,
    this.nativeGlass = false,
  });
  static const gaps = [4.0, 8.0, 12.0, 16.0, 20.0, 24.0, 32.0];
  static const radii = [8.0, 12.0, 16.0, 24.0];
  static const accents = [
    0xff2b59ff,
    0xff8055e8,
    0xff008f72,
    0xffe87520,
    0xffd94f86,
    0xff008ca8,
    0xff60646c,
    0xff777777,
  ];
  static UiTokens of(BuildContext c) =>
      Theme.of(c).extension<UiTokens>() ?? const UiTokens();
  Color get online => const Color(0xff35b970);
  @override
  UiTokens copyWith({SurfaceStyle? style, bool? motion, bool? nativeGlass}) =>
      UiTokens(
        style: style ?? this.style,
        motion: motion ?? this.motion,
        nativeGlass: nativeGlass ?? this.nativeGlass,
      );
  @override
  UiTokens lerp(UiTokens? other, double t) => t < .5 ? this : other ?? this;
  ThemeData theme(
    Brightness brightness, {
    int seed = 0xff2b59ff,
    bool contrast = false,
    TargetPlatform? platform,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: Color(seed),
      brightness: brightness,
      contrastLevel: contrast ? 1 : 0,
      dynamicSchemeVariant: seed == 0xff777777
          ? DynamicSchemeVariant.monochrome
          : DynamicSchemeVariant.tonalSpot,
    );
    final base = ThemeData(
      platform: platform,
      useMaterial3: true,
      colorScheme: scheme,
      extensions: [this],
    );
    final ios = base.platform == TargetPlatform.iOS;
    final radius = BorderRadius.circular(ios ? 16 : 20);
    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        centerTitle: ios,
        elevation: 0,
        scrolledUnderElevation: ios ? 0 : 2,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(ios ? 24 : 28),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        border: OutlineInputBorder(
          borderSide: BorderSide.none,
          borderRadius: BorderRadius.circular(ios ? 14 : 12),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant.withValues(alpha: .55),
        thickness: 1,
      ),
    );
  }
}

class AdaptiveSurface extends StatelessWidget {
  final Widget child;
  final bool lightweight;

  /// Keep moving overlays in the Flutter scene, below modal routes and drawers.
  final bool flutterGlass;
  const AdaptiveSurface({
    super.key,
    required this.child,
    this.lightweight = false,
    this.flutterGlass = false,
  });
  @override
  Widget build(BuildContext context) {
    final t = UiTokens.of(context);
    final theme = Theme.of(context);
    final ios = theme.platform == TargetPlatform.iOS;
    final glass =
        !MediaQuery.highContrastOf(context) &&
        t.style != SurfaceStyle.solid &&
        (ios || t.style == SurfaceStyle.translucent);
    if (!glass) {
      return ColoredBox(color: theme.colorScheme.surface, child: child);
    }
    if (ios && flutterGlass) {
      final dark = theme.brightness == Brightness.dark;
      final surface = theme.colorScheme.surface;
      return ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color.alphaBlend(
                    Colors.white.withValues(alpha: dark ? .12 : .38),
                    surface.withValues(alpha: .66),
                  ),
                  surface.withValues(alpha: .68),
                  surface.withValues(alpha: .82),
                ],
              ),
            ),
            child: child,
          ),
        ),
      );
    }
    if (lightweight && !(ios && t.nativeGlass)) {
      final dark = theme.brightness == Brightness.dark;
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.alphaBlend(
                Colors.white.withValues(alpha: dark ? 0.12 : .95),
                theme.colorScheme.surface,
              ),
              theme.colorScheme.surface,
              Color.alphaBlend(
                theme.colorScheme.primary.withValues(alpha: dark ? 0.09 : .07),
                theme.colorScheme.surface,
              ),
            ],
          ),
        ),
        child: child,
      );
    }
    if (ios && t.nativeGlass) {
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: UiKitView(
                key: ValueKey(theme.brightness),
                viewType: 'adaptive_ui/glass',
                creationParams: theme.brightness == Brightness.dark,
                creationParamsCodec: const StandardMessageCodec(),
              ),
            ),
          ),
          ColoredBox(
            color: theme.colorScheme.surface.withValues(alpha: .24),
            child: child,
          ),
        ],
      );
    }
    return ClipRect(
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: ColoredBox(
          color: theme.colorScheme.surface.withValues(alpha: .82),
          child: child,
        ),
      ),
    );
  }
}

class AdaptiveAction extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  const AdaptiveAction({super.key, required this.label, this.onPressed});
  @override
  Widget build(BuildContext c) => Theme.of(c).platform == TargetPlatform.iOS
      ? CupertinoButton(onPressed: onPressed, child: Text(label))
      : TextButton(onPressed: onPressed, child: Text(label));
}

class AccentPicker extends StatelessWidget {
  final int? value;
  final ValueChanged<int> onChanged;
  final List<String> labels;
  const AccentPicker({
    super.key,
    required this.value,
    required this.onChanged,
    required this.labels,
  });
  @override
  Widget build(BuildContext context) => GridView.count(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    padding: EdgeInsets.zero,
    crossAxisCount: 4,
    mainAxisExtent: 50,
    children: [
      for (final (i, v) in UiTokens.accents.indexed)
        Semantics(
          selected: value == v,
          child: IconButton(
            tooltip: labels[i],
            onPressed: () => onChanged(v),
            icon: CircleAvatar(
              radius: 17,
              backgroundColor: Color(v),
              child: value == v
                  ? Icon(
                      Icons.check,
                      size: 20,
                      color:
                          ThemeData.estimateBrightnessForColor(Color(v)) ==
                              Brightness.light
                          ? Colors.black
                          : Colors.white,
                    )
                  : null,
            ),
          ),
        ),
    ],
  );
}

Future<int?> pickHex(BuildContext context, int seed, String title) async {
  final form = GlobalKey<FormState>();
  var text = seed.toRadixString(16).substring(2).toUpperCase();
  final labels = MaterialLocalizations.of(context);
  return showDialog<int>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Form(
        key: form,
        child: TextFormField(
          initialValue: text,
          maxLength: 7,
          autofocus: true,
          decoration: const InputDecoration(hintText: '#RRGGBB'),
          onChanged: (v) => text = v.trim(),
          validator: (_) =>
              RegExp(r'^#?[a-fA-F0-9]{6}$').hasMatch(text) ? null : '#RRGGBB',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(labels.cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(
                ctx,
                int.parse('ff${text.replaceFirst('#', '')}', radix: 16),
              );
            }
          },
          child: Text(labels.okButtonLabel),
        ),
      ],
    ),
  );
}

Future<void> adaptiveQuickMenu(
  BuildContext context,
  Map<String, VoidCallback> actions,
  String cancel,
  VoidCallback fallback,
) async {
  if (Theme.of(context).platform != TargetPlatform.iOS) {
    fallback();
    return;
  }
  try {
    final choice = await const MethodChannel('adaptive_ui/menu')
        .invokeMethod<String>('show', [...actions.keys, cancel]);
    if (context.mounted && choice != null) actions[choice]?.call();
  } on PlatformException {
    if (context.mounted) fallback();
  } on MissingPluginException {
    if (context.mounted) fallback();
  }
}
