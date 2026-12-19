import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PlatformIcon extends StatelessWidget {
  const PlatformIcon(
    this.icon, {
    super.key,
    this.size,
    this.color,
    this.semanticLabel,
  });
  final IconData? icon;
  final String? semanticLabel;
  final double? size;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final glyph = UiGlyph.byIcon[icon];
    if (glyph == null || Theme.of(context).platform != TargetPlatform.iOS) {
      return Icon(icon, size: size, color: color, semanticLabel: semanticLabel);
    }
    final image = AdaptiveGlyph(
      glyph,
      size: size ?? IconTheme.of(context).size ?? 22,
      color: color,
    );
    return semanticLabel == null
        ? image
        : Semantics(label: semanticLabel, image: true, child: image);
  }
}

abstract final class UiMetrics {
  static const action = 24.0;
  static const row = 21.0;
  static const hit = 44.0;
  static const bar = 52.0;
}

enum UiGlyph {
  backIos('chevron.left', Icons.arrow_back_ios_new),
  terminalSync('arrow.triangle.2.circlepath', Icons.sync),
  terminalBroken('bolt.slash', Icons.link_off),
  terminalPin('pin.fill', Icons.push_pin),
  keyboardPlain('keyboard', Icons.keyboard),
  systemAnalyticsOutlined('chart.bar', Icons.analytics_outlined),
  systemFolderOpenOutlined('folder', Icons.folder_open_outlined),
  systemExtensionOutlined('puzzlepiece.extension', Icons.extension_outlined),
  systemAutoAwesomeRounded('sparkles', Icons.auto_awesome_rounded),
  systemFingerprintRounded('number', Icons.fingerprint_rounded),
  systemSwapCallsRounded('arrow.triangle.swap', Icons.swap_calls_rounded),
  systemCopyRounded('doc.on.doc', Icons.copy_rounded),
  systemTimelapseRounded('timer', Icons.timelapse_rounded),
  systemAssignmentOutlined('list.clipboard', Icons.assignment_outlined),
  systemVpnKeyOutlined('key', Icons.vpn_key_outlined),
  systemDifferenceOutlined('doc.on.doc', Icons.difference_outlined),
  systemMoreHorizRounded('ellipsis', Icons.more_horiz_rounded),
  systemRouteOutlined(
    'point.3.connected.trianglepath.dotted',
    Icons.route_outlined,
  ),
  systemCompressRounded(
    'arrow.down.right.and.arrow.up.left',
    Icons.compress_rounded,
  ),
  systemNoteAddOutlined('doc.badge.plus', Icons.note_add_outlined),
  systemQueueRounded('square.stack', Icons.queue_rounded),
  systemRadioButtonUncheckedRounded(
    'circle',
    Icons.radio_button_unchecked_rounded,
  ),
  systemCheckCircleRounded('checkmark.circle', Icons.check_circle_rounded),
  systemErrorOutlineRounded(
    'exclamationmark.circle',
    Icons.error_outline_rounded,
  ),
  systemHistoryToggleOffRounded('clock', Icons.history_toggle_off_rounded),
  systemScheduleSendOutlined(
    'clock.arrow.circlepath',
    Icons.schedule_send_outlined,
  ),
  systemGppMaybeOutlined('exclamationmark.shield', Icons.gpp_maybe_outlined),

  pinRounded('pin.fill', Icons.push_pin_rounded),
  toolFolderRounded('folder.fill', Icons.folder_rounded),
  toolFolder('folder.fill', Icons.folder),
  toolImage('photo', Icons.image),
  toolArticle('doc.richtext', Icons.article),
  toolCode('chevron.left.forwardslash.chevron.right', Icons.code),
  toolPictureAsPdf('doc.text', Icons.picture_as_pdf),
  toolDescription('doc.plaintext', Icons.description),
  toolPlayCircle('play.circle', Icons.play_circle),
  toolFolderZip('doc.zipper', Icons.folder_zip),
  toolNotes('text.alignleft', Icons.notes),
  toolInsertDriveFileOutlined('doc', Icons.insert_drive_file_outlined),
  toolStar('star.fill', Icons.star),
  toolStarOutline('star', Icons.star_outline),
  toolCheckCircle('checkmark.circle.fill', Icons.check_circle),
  toolCancel('xmark.circle.fill', Icons.cancel),
  toolCopy('doc.on.doc', Icons.copy),
  toolDownload('arrow.down.circle', Icons.download),
  toolIosShare('square.and.arrow.up', Icons.ios_share),
  toolCreateNewFolderOutlined(
    'folder.badge.plus',
    Icons.create_new_folder_outlined,
  ),
  toolAddCommentOutlined('text.bubble', Icons.add_comment_outlined),
  toolTerminalRounded('terminal', Icons.terminal_rounded),
  toolCancelOutlined('xmark.circle', Icons.cancel_outlined),
  toolOpenWith('arrow.up.and.down.and.arrow.left.and.right', Icons.open_with),
  toolKeyboardHide('keyboard.chevron.compact.down', Icons.keyboard_hide),
  toolKeyboardOutlined('keyboard', Icons.keyboard_outlined),
  toolExpandMore('chevron.down', Icons.expand_more),
  toolGridView('square.grid.2x2', Icons.grid_view),
  toolAdd('plus', Icons.add),
  toolTune('slider.horizontal.3', Icons.tune),
  toolEditNote('square.and.pencil', Icons.edit_note),
  toolClearAll('trash', Icons.clear_all),
  toolRemoveCircleOutline('minus.circle', Icons.remove_circle_outline),

  copy('doc.on.doc', Icons.copy_all_rounded),
  quote('quote.bubble', Icons.format_quote_rounded),
  fork('arrow.triangle.branch', Icons.call_split_rounded),
  down('arrow.down', Icons.arrow_downward_rounded),
  refreshRounded('arrow.clockwise', Icons.refresh_rounded),
  chevronLeftRounded('chevron.left', Icons.chevron_left_rounded),
  terminal('terminal', Icons.terminal),
  wifi('wifi', Icons.wifi),
  history('clock.arrow.circlepath', Icons.history),
  check('checkmark', Icons.check),
  search('magnifyingglass', Icons.search),
  userAdd('person.badge.plus', Icons.person_add_alt),
  tools('wrench.and.screwdriver', Icons.build_outlined),
  desktop('desktopcomputer', Icons.phonelink),
  download('icloud.and.arrow.down', Icons.cloud_download_outlined),
  shield('shield', Icons.shield_outlined),
  connected('checkmark.icloud', Icons.cloud_done_outlined),
  offline('icloud.slash', Icons.cloud_off_outlined),
  peopleOutline('person.2', Icons.people_outline),
  cloudOutlined('icloud', Icons.cloud_outlined),
  dnsOutlined('server.rack', Icons.dns_outlined),
  autoAwesomeOutlined('sparkles', Icons.auto_awesome_outlined),
  settingsRemoteOutlined(
    'antenna.radiowaves.left.and.right',
    Icons.settings_remote_outlined,
  ),
  verifiedUserOutlined('checkmark.shield', Icons.verified_user_outlined),
  gppGoodOutlined('shield', Icons.gpp_good_outlined),
  speedRounded('speedometer', Icons.speed_rounded),
  dataUsageRounded('chart.pie', Icons.data_usage_rounded),
  paletteOutlined('paintpalette', Icons.palette_outlined),
  translateRounded('globe', Icons.translate_rounded),
  tuneRounded('slider.horizontal.3', Icons.tune_rounded),
  adminPanelSettingsOutlined(
    'lock.shield',
    Icons.admin_panel_settings_outlined,
  ),
  keyboardCommandKeyRounded('command', Icons.keyboard_command_key_rounded),
  storageRounded('internaldrive', Icons.storage_rounded),
  enhancedEncryptionOutlined('lock.square', Icons.enhanced_encryption_outlined),
  helpOutlineRounded('questionmark.circle', Icons.help_outline_rounded),
  infoOutlineRounded('info.circle', Icons.info_outline_rounded),
  searchRounded('magnifyingglass', Icons.search_rounded),
  folderOutlined('folder', Icons.folder_outlined),
  devicesOtherRounded('desktopcomputer', Icons.devices_other_rounded),
  swapHorizRounded('arrow.left.arrow.right', Icons.swap_horiz_rounded),
  settingsOutlined('gearshape', Icons.settings_outlined),
  close('xmark.circle.fill', Icons.close),
  closeRounded('xmark', Icons.close_rounded),
  editSquare('square.and.pencil', Icons.edit_square),
  addRounded('plus', Icons.add_rounded),
  archiveOutlined('archivebox', Icons.archive_outlined),
  deleteOutlineRounded('trash', Icons.delete_outline_rounded),
  keyboardArrowDownRounded('chevron.down', Icons.keyboard_arrow_down_rounded),
  chevronRightRounded('chevron.right', Icons.chevron_right_rounded),
  checkRounded('checkmark', Icons.check_rounded),
  unfoldMore('chevron.up.chevron.down', Icons.unfold_more),
  chevronLeft('chevron.left', Icons.chevron_left),
  editOutlined('pencil', Icons.edit_outlined),
  iosShareRounded('square.and.arrow.up', Icons.ios_share_rounded),
  checklistRounded('checklist', Icons.checklist_rounded),
  workspacesOutline('square.grid.2x2', Icons.workspaces_outline),
  driveFileMoveOutlined('folder.badge.plus', Icons.drive_file_move_outlined),
  widgetsOutlined('square.grid.2x2', Icons.widgets_outlined),
  arrowUpwardRounded('arrow.up', Icons.arrow_upward_rounded),
  stopRounded('stop.fill', Icons.stop_rounded),
  refresh('arrow.clockwise', Icons.refresh),

  sidebar('sidebar.left', Icons.menu_rounded),
  more('ellipsis', Icons.more_horiz),
  microphone('mic', Icons.mic_none_rounded),
  add('plus.circle', Icons.add_circle_outline_rounded);

  static final byIcon = Map<IconData, UiGlyph>.unmodifiable({
    for (final glyph in values) glyph.fallback: glyph,
  });
  final String symbol;
  final IconData fallback;
  const UiGlyph(this.symbol, this.fallback);
}

class AdaptiveGlyph extends StatelessWidget {
  const AdaptiveGlyph(this.glyph, {super.key, required this.size, this.color});
  final UiGlyph glyph;
  final double size;
  final Color? color;
  static const _channel = MethodChannel('adaptive_ui/symbols');
  static final _cache = <(UiGlyph, int), Future<Uint8List?>>{};
  static Future<Uint8List?> _read(UiGlyph glyph, int pixels) async {
    try {
      return await _channel.invokeMethod<Uint8List>('render', [
        glyph.symbol,
        pixels,
      ]);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(glyph.fallback, size: size, color: color);
    if (Theme.of(context).platform != TargetPlatform.iOS) return fallback;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 256)
        .toInt();
    final key = (glyph, pixels);
    final hit = _cache.remove(key);
    if (_cache.length >= 48) {
      _cache.remove(_cache.keys.first);
    }
    final future = hit ?? _read(glyph, pixels);
    _cache[key] = future;
    if (hit == null) {
      future.then((data) {
        if (identical(_cache[key], future)) {
          _cache[key] = SynchronousFuture(data);
        }
      });
    }
    return FutureBuilder<Uint8List?>(
      key: ValueKey(key),
      future: future,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) return fallback;
        return Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Image.memory(
            data,
            width: size,
            height: size,
            fit: BoxFit.contain,
            color:
                color ??
                IconTheme.of(context).color ??
                Theme.of(context).colorScheme.onSurface,
            colorBlendMode: BlendMode.srcIn,
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      },
    );
  }
}
