import 'package:flutter/material.dart';
import 'package:adaptive_ui/surfaces.dart';

import 'catalog.dart';

class FileFilter {
  final kinds = <Kind>{};
  int days = 0, bytes = 0;
  bool starred = false;
  bool get active => kinds.isNotEmpty || days != 0 || bytes != 0 || starred;
  bool matches(Entry e, bool favorite, DateTime now) {
    if (starred && !favorite ||
        kinds.isNotEmpty && !kinds.contains(Kind.of(e))) {
      return false;
    }
    if (days != 0) {
      final start = DateTime(now.year, now.month, now.day - days + 1);
      if (e.modifiedAtMs < start.millisecondsSinceEpoch) return false;
    }
    if (bytes == 0) return true;
    if (e.isDirectory || e.sizeBytes < 0) return false;
    return switch (bytes) {
      1 => e.sizeBytes < 1048576,
      2 => e.sizeBytes >= 1048576 && e.sizeBytes <= 10485760,
      _ => e.sizeBytes > 10485760,
    };
  }
}

Future<FileFilter?> filters(
  BuildContext c,
  FileFilter current,
  int Function(FileFilter) count,
) {
  var draft = FileFilter()
    ..days = current.days
    ..bytes = current.bytes
    ..starred = current.starred;
  draft.kinds.addAll(current.kinds);
  String t(String a, String b) => tr(c, a, b);
  return adaptiveSheet<FileFilter>(
    context: c,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: BoxConstraints(
      maxWidth: 600,
      maxHeight: MediaQuery.sizeOf(c).height * .85,
    ),
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) {
        Widget choices(
          String label,
          List<String> items,
          int value,
          ValueChanged<int> onPick,
        ) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(label),
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final (i, name) in items.indexed)
                  ChoiceChip(
                    label: Text(name),
                    selected: i == value,
                    onSelected: (_) => update(() => onPick(i)),
                  ),
              ],
            ),
          ],
        );
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => update(() => draft = FileFilter()),
                    child: Text(t('重置', 'Reset')),
                  ),
                  Text(t('筛选', 'Filters')),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, draft),
                    child: Text('${t("完成", "Done")} (${count(draft)})'),
                  ),
                ],
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final k in Kind.values)
                          FilterChip(
                            avatar: Icon(k.icon, size: 16),
                            label: Text(t(k.zh, k.en)),
                            selected: draft.kinds.contains(k),
                            onSelected: (v) => update(
                              () => v
                                  ? draft.kinds.add(k)
                                  : draft.kinds.remove(k),
                            ),
                          ),
                      ],
                    ),
                    choices(
                      t('修改日期', 'Modified'),
                      [
                        t('不限', 'Any'),
                        t('今天', 'Today'),
                        t('7 天', '7 days'),
                        t('30 天', '30 days'),
                      ],
                      [0, 1, 7, 30].indexOf(draft.days),
                      (i) => draft.days = [0, 1, 7, 30][i],
                    ),
                    choices(
                      t('大小', 'Size'),
                      [t('不限', 'Any'), '<1 MB', '1–10 MB', '>10 MB'],
                      draft.bytes,
                      (i) => draft.bytes = i,
                    ),
                    SwitchListTile.adaptive(
                      title: Text(t('仅收藏', 'Favorites only')),
                      value: draft.starred,
                      onChanged: (v) => update(() => draft.starred = v),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
