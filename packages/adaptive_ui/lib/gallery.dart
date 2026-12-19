import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';

class Gallery extends StatefulWidget {
  const Gallery({super.key});
  @override
  State<Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<Gallery> {
  bool ios = true, dark = false;
  double scale = 1;
  int seed = UiTokens.accents.first;
  @override
  Widget build(BuildContext context) => MaterialApp(
    builder: (c, page) => MediaQuery(
      data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
      child: page!,
    ),
    theme: const UiTokens().theme(
      dark ? Brightness.dark : Brightness.light,
      seed: seed,
      platform: ios ? TargetPlatform.iOS : TargetPlatform.android,
    ),
    home: Scaffold(
      appBar: AppBar(title: const Text('Adaptive UI')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SettingsSectionGroup(
            title: 'Platform',
            children: [
              SwitchListTile.adaptive(
                title: const Text('iOS'),
                value: ios,
                onChanged: (v) => setState(() => ios = v),
              ),
              SwitchListTile.adaptive(
                title: const Text('Dark'),
                value: dark,
                onChanged: (v) => setState(() => dark = v),
              ),
            ],
          ),
          Slider.adaptive(
            value: scale,
            min: 1,
            max: 1.6,
            divisions: 6,
            label: 'Text ${scale.toStringAsFixed(1)}',
            onChanged: (v) => setState(() => scale = v),
          ),
          AccentPicker(
            value: seed,
            onChanged: (v) => setState(() => seed = v),
            labels: const [
              'Blue',
              'Purple',
              'Green',
              'Orange',
              'Rose',
              'Teal',
              'Graphite',
              'Mono',
            ],
          ),
          const TextField(decoration: InputDecoration(hintText: 'Text field')),
          const SizedBox(height: 12),
          const TextField(
            minLines: 2,
            maxLines: 4,
            decoration: InputDecoration(hintText: 'Message'),
          ),
          const SearchBar(hintText: 'Search'),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(onPressed: () {}, child: const Text('Primary')),
              const FilledButton(onPressed: null, child: Text('Disabled')),
              OutlinedButton(onPressed: () {}, child: const Text('Secondary')),
              const Badge(label: Text('2'), child: Icon(Icons.inbox)),
              const Chip(label: Text('Selected')),
              const CircleAvatar(child: Text('A')),
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(value: .6),
              ),
            ],
          ),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('iOS')),
              ButtonSegment(value: false, label: Text('Android')),
            ],
            selected: {ios},
            onSelectionChanged: (v) => setState(() => ios = v.first),
          ),
          SettingsSectionGroup(
            title: 'Rows',
            children: [
              const SettingsInfoRow(label: 'Status', value: 'Connected'),
              SettingsRadioRow(
                title: 'Dark',
                selected: dark,
                onTap: () => setState(() => dark = !dark),
              ),
              const ListTile(
                leading: Icon(Icons.error_outline),
                title: Text('Error'),
                subtitle: Text('Try again'),
              ),
              const ListTile(
                leading: Icon(Icons.inbox_outlined),
                title: Text('No items'),
              ),
            ],
          ),
          Builder(
            builder: (c) => Wrap(
              children: [
                AdaptiveAction(
                  label: 'Sheet',
                  onPressed: () => adaptiveSheet<void>(
                    context: c,
                    builder: (_) =>
                        const SafeArea(child: ListTile(title: Text('Options'))),
                  ),
                ),
                AdaptiveAction(
                  label: 'Dialog',
                  onPressed: () => showAdaptiveDialog<void>(
                    context: c,
                    builder: (d) => AlertDialog.adaptive(
                      title: const Text('Confirm'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(d),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  ),
                ),
                AdaptiveAction(
                  label: 'Toast',
                  onPressed: () =>
                      ScaffoldMessenger.of(c)
                          .showSnackBar(const SnackBar(content: Text('Saved'))),
                ),
                PopupMenuButton<String>(
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                  ],
                ),
              ],
            ),
          ),
          AdaptiveSurface(
            child: AdaptiveAction(
              label: 'Reset',
              onPressed: () => setState(() => seed = UiTokens.accents.first),
            ),
          ),
        ],
      ),
    ),
  );
}
