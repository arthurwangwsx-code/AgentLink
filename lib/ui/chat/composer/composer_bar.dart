import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../attachments/image_sniffer.dart';
import '../../../domain/agent_capabilities.dart';
import '../../../domain/attachment_models.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_controller.dart';
import '../../../state/connection_controller.dart';
import '../../../state/interface_prefs_controller.dart';
import '../widgets/context_ring.dart';

class ComposerBar extends StatefulWidget {
  final TextEditingController controller;
  final ConnectionController connection;
  final ChatController chat;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final VoidCallback onInterruptAndSend;
  final VoidCallback onOpenModelSheet;
  final VoidCallback onNewChat;
  final VoidCallback? onOpenHandoff;
  final VoidCallback? onOpenUsage;
  final VoidCallback? onDictate;
  final BusySendMode busySendMode;
  final bool hardwareEnterSends;

  const ComposerBar({
    super.key,
    required this.controller,
    required this.connection,
    required this.chat,
    required this.onSend,
    required this.onStop,
    required this.onInterruptAndSend,
    required this.onOpenModelSheet,
    required this.onNewChat,
    this.onOpenHandoff,
    this.onOpenUsage,
    this.onDictate,
    this.busySendMode = BusySendMode.queue,
    this.hardwareEnterSends = false,
  });

  @override
  State<ComposerBar> createState() => _ComposerBarState();
}

class _ComposerBarState extends State<ComposerBar> {
  final _focus = FocusNode();
  final _imagePicker = ImagePicker();
  bool _focused = false;
  String? _slashQuery;
  String? _mentionQuery;
  List<String> _workspaceFiles = const [];
  bool _loadingFiles = false;
  DateTime? _lastEscAt;

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    // Skip while IME is composing characters.
    final composing = widget.controller.value.composing;
    if (composing.isValid && !composing.isCollapsed) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (_slashQuery != null || _mentionQuery != null) {
        setState(() {
          _slashQuery = null;
          _mentionQuery = null;
        });
        return KeyEventResult.handled;
      }
      if (widget.chat.running) {
        final now = DateTime.now();
        if (_lastEscAt != null &&
            now.difference(_lastEscAt!).inMilliseconds <= 500) {
          _lastEscAt = null;
          widget.onStop();
        } else {
          _lastEscAt = now;
        }
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    final isEnter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (!isEnter) return KeyEventResult.ignored;

    final hardware = HardwareKeyboard.instance;
    final hasCtrlOrMeta =
        hardware.isControlPressed || hardware.isMetaPressed;
    final hasShift = hardware.isShiftPressed;
    final shouldSend =
        hasCtrlOrMeta || (widget.hardwareEnterSends && !hasShift);
    if (!shouldSend) return KeyEventResult.ignored;

    final hasContent =
        widget.controller.text.trim().isNotEmpty ||
        widget.chat.pendingAttachments.isNotEmpty;
    final canSendNow =
        widget.chat.isActiveConversationOnline ||
        (widget.connection.isSshVerified &&
            widget.connection.selectedAgent != null);
    if (!canSendNow || !hasContent) {
      return KeyEventResult.ignored;
    }
    if (widget.chat.running) {
      if (widget.busySendMode == BusySendMode.steer) {
        widget.onInterruptAndSend();
      } else {
        widget.chat.enqueueMessage(widget.controller.text);
        widget.controller.clear();
      }
    } else {
      widget.onSend();
    }
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (mounted) setState(() => _focused = _focus.hasFocus);
    });
    widget.controller.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    final text = widget.controller.text;
    widget.chat.scheduleDraftSave(text);

    // Detect leading `/` slash command palette.
    String? nextSlash;
    if (text.startsWith('/') && !text.contains('\n') && !text.contains(' ')) {
      nextSlash = text.substring(1).toLowerCase();
    }

    // Detect trailing `@query` workspace file mention.
    String? nextMention;
    final match = RegExp(r'(?:^|\s)@([^\s@]*)$').firstMatch(text);
    if (match != null && widget.connection.isSshVerified) {
      nextMention = match.group(1)!.toLowerCase();
      if (_workspaceFiles.isEmpty && !_loadingFiles) {
        _fetchWorkspaceFiles();
      }
    }

    if (nextSlash != _slashQuery || nextMention != _mentionQuery) {
      setState(() {
        _slashQuery = nextSlash;
        _mentionQuery = nextMention;
      });
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _fetchWorkspaceFiles() async {
    _loadingFiles = true;
    try {
      final files = await widget.connection.listWorkspaceFiles();
      if (mounted) setState(() => _workspaceFiles = files);
    } finally {
      _loadingFiles = false;
    }
  }

  Future<void> _pickPhotos() async {
    final l10n = AppLocalizations.of(context);
    try {
      final picked = await _imagePicker.pickMultiImage(
        maxWidth: 2560,
        maxHeight: 2560,
        imageQuality: 88,
        requestFullMetadata: false,
      );
      for (final file in picked) {
        final bytes = await file.readAsBytes();
        final mime = sniffImageMimeType(bytes) ?? 'image/jpeg';
        final ok = widget.chat.addAttachment(
          ComposerAttachment(
            id: '${DateTime.now().microsecondsSinceEpoch}-${file.name}',
            kind: AttachmentKind.image,
            name: file.name,
            mimeType: mime,
            sizeBytes: bytes.length,
            localPath: file.path,
            bytes: bytes,
          ),
        );
        if (!ok && mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.attachmentLimitReached)));
          break;
        }
      }
    } catch (_) {}
  }

  Future<void> _takePhoto() async {
    final l10n = AppLocalizations.of(context);
    try {
      final photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 2560,
        maxHeight: 2560,
        imageQuality: 88,
        requestFullMetadata: false,
      );
      if (photo == null) return;
      final bytes = await photo.readAsBytes();
      final mime = sniffImageMimeType(bytes) ?? 'image/jpeg';
      final ok = widget.chat.addAttachment(
        ComposerAttachment(
          id: '${DateTime.now().microsecondsSinceEpoch}-${photo.name}',
          kind: AttachmentKind.image,
          name: photo.name,
          mimeType: mime,
          sizeBytes: bytes.length,
          localPath: photo.path,
          bytes: bytes,
        ),
      );
      if (!ok && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(l10n.attachmentLimitReached)));
      }
    } catch (_) {}
  }

  Future<void> _pickFiles() async {
    final l10n = AppLocalizations.of(context);
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      for (final f in files) {
        final bytes = await f.xFile.readAsBytes();
        if (bytes.isEmpty) continue;
        final sniffed = sniffImageMimeType(bytes);
        final ok = widget.chat.addAttachment(
          ComposerAttachment(
            id: '${DateTime.now().microsecondsSinceEpoch}-${f.name}',
            kind: sniffed != null ? AttachmentKind.image : AttachmentKind.file,
            name: f.name,
            mimeType: sniffed ?? 'application/octet-stream',
            sizeBytes: bytes.length,
            localPath: f.path,
            bytes: bytes,
          ),
        );
        if (!ok && mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(l10n.attachmentLimitReached)));
          break;
        }
      }
    } catch (_) {}
  }

  Future<void> _openPlusPanel() async {
    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.plusPanelTitle,
                style: Theme.of(
                  sheetCtx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _PlusTile(
                      key: const Key('plusPhotos'),
                      icon: Icons.photo_library_outlined,
                      label: l10n.attachPhotos,
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        _pickPhotos();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PlusTile(
                      key: const Key('plusCamera'),
                      icon: Icons.photo_camera_outlined,
                      label: l10n.attachCamera,
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        _takePhoto();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PlusTile(
                      key: const Key('plusFile'),
                      icon: Icons.attach_file_rounded,
                      label: l10n.attachFile,
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        _pickFiles();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      key: const Key('plusModelEffort'),
                      leading: const Icon(Icons.tune_rounded),
                      title: Text(l10n.modelSheetTitle),
                      subtitle: Text(
                        _modelSummaryLabel(
                          l10n,
                          widget.connection.currentCapabilities,
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () {
                        Navigator.pop(sheetCtx);
                        widget.onOpenModelSheet();
                      },
                    ),
                    if (widget.onOpenHandoff != null) ...[
                      const Divider(height: 1),
                      ListTile(
                        key: const Key('plusHandoff'),
                        leading: const Icon(Icons.swap_calls_rounded),
                        title: Text(l10n.handoffTitle),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          widget.onOpenHandoff!();
                        },
                      ),
                    ],
                    if (widget.onOpenUsage != null) ...[
                      const Divider(height: 1),
                      ListTile(
                        key: const Key('plusUsage'),
                        leading: const Icon(Icons.data_usage_rounded),
                        title: Text(l10n.usageSheetTitle),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          widget.onOpenUsage!();
                        },
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openFullscreenDraft() async {
    final l10n = AppLocalizations.of(context);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: Text(l10n.fullscreenDraftTitle),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(l10n.doneAction),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              key: const Key('fullscreenDraftInput'),
              controller: widget.controller,
              autofocus: true,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: InputDecoration(
                hintText: l10n.messagePlaceholder,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showSendModeSheet() async {
    final l10n = AppLocalizations.of(context);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.sendModeTitle,
                style: Theme.of(
                  ctx,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              ListTile(
                key: const Key('sendModeQueue'),
                leading: const Icon(Icons.queue_rounded),
                title: Text(l10n.sendModeQueue),
                onTap: () {
                  Navigator.pop(ctx);
                  final txt = widget.controller.text;
                  widget.controller.clear();
                  widget.chat.enqueueMessage(txt);
                },
              ),
              ListTile(
                key: const Key('sendModeInterrupt'),
                leading: const Icon(Icons.bolt_rounded),
                title: Text(l10n.sendModeInterrupt),
                onTap: () {
                  Navigator.pop(ctx);
                  widget.onInterruptAndSend();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _executeSlashCommand(String name) {
    widget.controller.clear();
    setState(() => _slashQuery = null);
    switch (name) {
      case 'new':
        widget.onNewChat();
      case 'model':
      case 'effort':
      case 'mode':
        widget.onOpenModelSheet();
      case 'clear':
        widget.chat.clearAttachments();
        widget.chat.setQuote(null);
      case 'handoff':
        widget.onOpenHandoff?.call();
      case 'compact':
        widget.controller.text =
            'Please summarize our progress concisely so we can compact context and continue.';
        widget.onSend();
      default:
        widget.controller.text = '/$name ';
        widget.controller.selection = TextSelection.collapsed(
          offset: widget.controller.text.length,
        );
    }
  }

  void _insertWorkspaceFile(String path) {
    final text = widget.controller.text;
    final replaced = text.replaceFirst(RegExp(r'@[^\s@]*$'), '@$path ');
    widget.controller.text = replaced;
    widget.controller.selection = TextSelection.collapsed(
      offset: replaced.length,
    );
    setState(() => _mentionQuery = null);
  }

  String _modelSummaryLabel(AppLocalizations l10n, AgentCapabilities caps) {
    final model = caps.currentModelLabel;
    final effort = caps.currentEffortLabel;
    if (model != null && effort != null) return '$model · $effort';
    if (model != null) return model;
    if (effort != null) return '${l10n.modelChipDefault} · $effort';
    return l10n.modelChipDefault;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _focus.dispose();
    super.dispose();
  }

  void _handleImeContentInserted(KeyboardInsertedContent content) {
    final data = content.data;
    if (data == null || data.isEmpty) return;
    final mime = sniffImageMimeType(data) ?? content.mimeType;
    final ext = mime.contains('png')
        ? 'png'
        : mime.contains('webp')
        ? 'webp'
        : mime.contains('gif')
        ? 'gif'
        : 'jpg';
    final name = 'paste_${DateTime.now().millisecondsSinceEpoch}.$ext';
    widget.chat.addAttachment(
      ComposerAttachment(
        id: '${DateTime.now().microsecondsSinceEpoch}-$name',
        kind: AttachmentKind.image,
        name: name,
        mimeType: mime,
        sizeBytes: data.length,
        bytes: data,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final online =
        widget.chat.isActiveConversationOnline ||
        (widget.connection.isSshVerified &&
            widget.connection.selectedAgent != null);
    final running = widget.chat.running;
    final agentName = widget.connection.selectedAgent?.title;
    final caps = widget.connection.currentCapabilities;
    final hasDraftOrFiles =
        widget.controller.text.trim().isNotEmpty ||
        widget.chat.pendingAttachments.isNotEmpty;
    final showFooter =
        _focused ||
        hasDraftOrFiles ||
        widget.controller.text.contains('\n') ||
        caps.models.isNotEmpty ||
        caps.activeEfforts.isNotEmpty;

    final builtInSlash = [
      SlashCommandSpec(
        name: 'model',
        description: l10n.slashModelDesc,
        isBuiltIn: true,
      ),
      SlashCommandSpec(
        name: 'mode',
        description: l10n.slashModeDesc,
        isBuiltIn: true,
      ),
      SlashCommandSpec(
        name: 'new',
        description: l10n.slashNewDesc,
        isBuiltIn: true,
      ),
      SlashCommandSpec(
        name: 'clear',
        description: l10n.slashClearDesc,
        isBuiltIn: true,
      ),
      SlashCommandSpec(
        name: 'handoff',
        description: l10n.slashHandoffDesc,
        isBuiltIn: true,
      ),
      SlashCommandSpec(
        name: 'compact',
        description: l10n.slashCompactDesc,
        isBuiltIn: true,
      ),
      ...caps.commands,
    ];
    final matchingSlash = _slashQuery == null
        ? const <SlashCommandSpec>[]
        : builtInSlash
              .where((c) => c.name.toLowerCase().contains(_slashQuery!))
              .take(6)
              .toList();

    final matchingFiles = _mentionQuery == null
        ? const <String>[]
        : _workspaceFiles
              .where((f) => f.toLowerCase().contains(_mentionQuery!))
              .take(6)
              .toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (matchingSlash.isNotEmpty)
            _SuggestionOverlay(
              header: l10n.slashCommandsHeader,
              children: [
                for (final cmd in matchingSlash)
                  ListTile(
                    key: Key('slashItem_${cmd.name}'),
                    dense: true,
                    leading: const Icon(Icons.terminal_rounded, size: 18),
                    title: Text('/${cmd.name}'),
                    subtitle: cmd.description.isEmpty
                        ? null
                        : Text(cmd.description),
                    onTap: () => _executeSlashCommand(cmd.name),
                  ),
              ],
            ),
          if (matchingFiles.isNotEmpty)
            _SuggestionOverlay(
              header: l10n.workspaceFilesHeader,
              children: [
                for (final f in matchingFiles)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.insert_drive_file_outlined, size: 18),
                    title: Text(
                      f,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                    ),
                    onTap: () => _insertWorkspaceFile(f),
                  ),
              ],
            ),
          if (widget.chat.queuedTurns.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: colors.secondaryContainer.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  const Icon(Icons.queue_rounded, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${l10n.queuedCountLabel(widget.chat.queuedTurns.length)} · ${widget.chat.queuedTurns.first.text}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded, size: 16),
                    onPressed: () => widget.chat.removeQueuedTurn(
                      widget.chat.queuedTurns.last.id,
                    ),
                  ),
                ],
              ),
            ),
          if (widget.chat.pendingQuestion != null &&
              widget.chat.pendingPermission == null &&
              widget.chat.pendingAttachments.isEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: colors.primaryContainer.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.reply_rounded,
                    size: 16,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.composerAnswerPendingHint,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (widget.chat.uploadingAttachments)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    l10n.uploadingAttachments,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(showFooter ? 22 : 26),
              border: Border.all(
                color: _focused
                    ? colors.primary.withValues(alpha: 0.55)
                    : colors.outlineVariant.withValues(alpha: 0.65),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.chat.quotedText != null)
                  Container(
                    margin: const EdgeInsets.fromLTRB(6, 2, 6, 6),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest.withValues(
                        alpha: 0.5,
                      ),
                      borderRadius: BorderRadius.circular(10),
                      border: Border(
                        left: BorderSide(color: colors.primary, width: 3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.chat.quotedText!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close_rounded, size: 16),
                          onPressed: () => widget.chat.setQuote(null),
                        ),
                      ],
                    ),
                  ),
                if (widget.chat.pendingAttachments.isNotEmpty)
                  SizedBox(
                    height: 68,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(6, 2, 6, 8),
                      itemCount: widget.chat.pendingAttachments.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final att = widget.chat.pendingAttachments[index];
                        return _AttachmentChip(
                          attachment: att,
                          onRemove: () => widget.chat.removeAttachment(att.id),
                        );
                      },
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (!showFooter)
                      ContextRing(
                        fraction: widget.chat.activeConversation?.latestUsage
                            ?.contextFraction,
                        child: _PlusButton(
                          enabled: online,
                          onTap: _openPlusPanel,
                          onLongPress: _openFullscreenDraft,
                        ),
                      ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: showFooter ? 8 : 4),
                        child: Focus(
                          onKeyEvent: _handleKeyEvent,
                          child: TextField(
                            key: const Key('chatInput'),
                            controller: widget.controller,
                            focusNode: _focus,
                            enabled: online,
                            minLines: 1,
                            maxLines: 5,
                            textInputAction: TextInputAction.newline,
                            contentInsertionConfiguration:
                                ContentInsertionConfiguration(
                                  allowedMimeTypes: const [
                                    'image/png',
                                    'image/jpeg',
                                    'image/webp',
                                    'image/gif',
                                  ],
                                  onContentInserted: _handleImeContentInserted,
                                ),
                            decoration: InputDecoration(
                              hintText: online
                                  ? (agentName != null
                                        ? l10n.composerMessageAgentHint(
                                            agentName,
                                          )
                                        : l10n.messagePlaceholder)
                                  : l10n.connectBeforeMessaging,
                              filled: false,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 8,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (!showFooter) _buildActionButton(l10n, online, running, hasDraftOrFiles),
                  ],
                ),
                if (showFooter)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(
                      children: [
                        ContextRing(
                          fraction: widget.chat.activeConversation?.latestUsage
                              ?.contextFraction,
                          child: _PlusButton(
                            enabled: online,
                            onTap: _openPlusPanel,
                            onLongPress: _openFullscreenDraft,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: InkWell(
                            key: const Key('modelEffortPill'),
                            borderRadius: BorderRadius.circular(16),
                            onTap: widget.onOpenModelSheet,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceContainerHighest
                                    .withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.tune_rounded,
                                    size: 14,
                                    color: colors.primary,
                                  ),
                                  const SizedBox(width: 5),
                                  Flexible(
                                    child: Text(
                                      _modelSummaryLabel(l10n, caps),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 15,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const Spacer(),
                        _buildActionButton(l10n, online, running, hasDraftOrFiles),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton(
    AppLocalizations l10n,
    bool online,
    bool running,
    bool hasDraftOrFiles,
  ) {
    if (running && hasDraftOrFiles) {
      final isSteer = widget.busySendMode == BusySendMode.steer;
      return GestureDetector(
        onLongPress: _showSendModeSheet,
        child: IconButton.filledTonal(
          key: const Key('chatSend'),
          tooltip: isSteer ? l10n.sendModeInterrupt : l10n.sendModeQueue,
          onPressed: () {
            if (isSteer) {
              widget.onInterruptAndSend();
            } else {
              widget.chat.enqueueMessage(widget.controller.text);
              widget.controller.clear();
            }
          },
          icon: Icon(
            isSteer ? Icons.bolt_rounded : Icons.queue_rounded,
            size: 19,
          ),
        ),
      );
    }
    if (!running && !hasDraftOrFiles && widget.onDictate != null) {
      return IconButton.filledTonal(
        key: const Key('chatMicButton'),
        tooltip: l10n.permGroupVoice,
        onPressed: online ? widget.onDictate : null,
        icon: const Icon(Icons.mic_none_rounded, size: 20),
      );
    }
    return IconButton.filled(
      key: const Key('chatSend'),
      tooltip: running ? l10n.stopTooltip : l10n.sendTooltip,
      onPressed: running
          ? widget.onStop
          : (online && hasDraftOrFiles)
          ? widget.onSend
          : null,
      icon: Icon(
        running ? Icons.stop_rounded : Icons.arrow_upward_rounded,
        size: 20,
      ),
    );
  }
}

class _PlusButton extends StatelessWidget {
  final bool enabled;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _PlusButton({
    required this.enabled,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onLongPress: enabled ? onLongPress : null,
      child: IconButton(
        key: const Key('attachPlus'),
        visualDensity: VisualDensity.compact,
        onPressed: enabled ? onTap : null,
        icon: const Icon(Icons.add_circle_outline_rounded, size: 22),
      ),
    );
  }
}

class _PlusTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _PlusTile({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Icon(icon, size: 24, color: colors.primary),
            const SizedBox(height: 6),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _AttachmentChip extends StatelessWidget {
  final ComposerAttachment attachment;
  final VoidCallback onRemove;

  const _AttachmentChip({required this.attachment, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: attachment.isImage ? 58 : 150,
          height: 58,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: colors.outlineVariant.withValues(alpha: 0.5),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: attachment.isImage && attachment.bytes != null
              ? Image.memory(attachment.bytes!, fit: BoxFit.cover)
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      Icon(
                        Icons.insert_drive_file_outlined,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          attachment.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      ),
                    ],
                  ),
                ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: GestureDetector(
            key: Key('removeAtt_${attachment.id}'),
            onTap: onRemove,
            child: Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: colors.inverseSurface,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.close_rounded,
                size: 13,
                color: colors.onInverseSurface,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SuggestionOverlay extends StatelessWidget {
  final String header;
  final List<Widget> children;

  const _SuggestionOverlay({required this.header, required this.children});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      constraints: const BoxConstraints(maxHeight: 220),
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 4),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
              child: Text(
                header,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            ...children,
          ],
        ),
      ),
    );
  }
}
