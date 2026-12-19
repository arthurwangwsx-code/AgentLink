import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'catalog.dart';
import 'file_preferences.dart';

class FileTile extends StatelessWidget {
  const FileTile({
    super.key,
    required this.entry,
    this.thumbnail,
    required this.grid,
    required this.starred,
    required this.selected,
    this.preview,
    required this.tap,
    required this.more,
    required this.star,
    required this.showPath,
  });
  final VoidCallback? preview;
  final Entry entry;
  final Widget? thumbnail;
  final bool grid, starred, selected, showPath;
  final VoidCallback tap, more, star;
  @override
  Widget build(BuildContext context) {
    final e = entry, k = Kind.of(e);
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final icon = Badge(
      isLabelVisible: starred,
      backgroundColor: Colors.transparent,
      label: PlatformIcon(
        Icons.star,
        color: Theme.of(context).colorScheme.caution,
        size: 18,
      ),
      child:
          thumbnail ??
          PlatformIcon(
            selected ? Icons.check_circle : k.icon,
            color: selected || k == Kind.folder
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).colorScheme.iconOnSurface(k.color),
            size: grid
                ? 50
                : Theme.of(context).platform == TargetPlatform.iOS
                ? 28
                : 34,
          ),
    );
    final name = Text(
      !filePrefs.flag('ext') && !e.isDirectory && e.name.lastIndexOf('.') > 0
          ? e.name.substring(0, e.name.lastIndexOf('.'))
          : e.name,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: grid ? TextAlign.center : null,
    );
    final detail = [
      if (!e.isDirectory && filePrefs.flag("size")) size(e.sizeBytes),
      if (e.modifiedAtMs > 0 && filePrefs.flag("date"))
        DateFormat('yyyy-MM-dd HH:mm')
            .format(DateTime.fromMillisecondsSinceEpoch(e.modifiedAtMs)),
      if (showPath) e.path,
    ].join(' · ');
    final menu = IconButton(
      onPressed: more,
      tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
      icon: PlatformIcon(Icons.more_horiz, size: ios ? UiMetrics.action : null),
    );
    if (grid) {
      return InkWell(
        onTap: tap,
        onLongPress: more,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            icon,
            Flexible(child: name),
            if (preview == null)
              menu
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: IconButton(
                      tooltip: tr(context, '预览', 'Preview'),
                      icon: const Icon(Icons.visibility_outlined),
                      onPressed: preview,
                    ),
                  ),
                  Flexible(child: menu),
                ],
              ),
          ],
        ),
      );
    }
    return Dismissible(
      key: ValueKey(e.path),
      confirmDismiss: (d) async {
        if (d == DismissDirection.startToEnd) {
          star();
        } else {
          more();
        }
        return false;
      },
      background: SwipeActionSurface(
        leading: true,
        icon: starred ? Icons.star_outline : Icons.star,
      ),
      secondaryBackground: const SwipeActionSurface(icon: Icons.more_horiz),
      child: ListTile(
        dense: filePrefs.get('view') == 2,
        selected: selected,
        horizontalTitleGap: ios ? 12 : null,
        minLeadingWidth: ios ? 32 : null,
        onTap: tap,
        onLongPress: more,
        leading: icon,
        title: name,
        subtitle: detail.isEmpty || filePrefs.get('view') == 2 && !showPath
            ? null
            : Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: preview == null
            ? menu
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: tr(context, '预览', 'Preview'),
                    icon: const Icon(Icons.visibility_outlined),
                    onPressed: preview,
                  ),
                  menu,
                ],
              ),
      ),
    );
  }
}
