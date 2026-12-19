import 'workflow_sheet.dart';
import '../context_window.dart';
import '../session_access.dart';
import '../../../runtime/permission_broker.dart';
import '../../settings/pages/tool_hub.dart';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../domain/extension_entry.dart';
import '../../../transport/catalog_reads.dart';

import 'package:adaptive_ui/adaptive_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../../attachments/image_sniffer.dart';
import '../../../state/workspace_controller.dart';
import '../../workspace/workspace_sheet.dart';
import '../../workspace/context_picker.dart';
import '../../workspace/workspace_browser_page.dart';
import '../../files/catalog.dart' show tr;
import '../../../domain/agent_capabilities.dart';
import '../../../domain/attachment_models.dart';
import '../../preview/attachment_preview.dart';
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
  final WorkspaceController? workspaces;
  final VoidCallback onStop;
  final VoidCallback? onQueue;
  final FocusNode? focusNode;
  final VoidCallback onInterruptAndSend;
  final VoidCallback onOpenModelSheet;
  final VoidCallback onNewChat;
  final VoidCallback? onAgent;
  final VoidCallback? onOpenHandoff;
  final VoidCallback? onOpenUsage;
  final VoidCallback? onOpenQuota;
  final VoidCallback? onDictate;
  final BusySendMode busySendMode;
  final bool hardwareEnterSends;

  const ComposerBar({
    super.key,
    required this.controller,
    required this.connection,
    required this.chat,
    required this.onSend,
    this.workspaces,
    required this.onStop,
    this.onQueue,
    this.focusNode,
    required this.onInterruptAndSend,
    required this.onOpenModelSheet,
    required this.onNewChat,
    this.onOpenHandoff,
    this.onAgent,
    this.onOpenUsage,
    this.onOpenQuota,
    this.onDictate,
    this.busySendMode = BusySendMode.queue,
    this.hardwareEnterSends = false,
  });

  @override
  State<ComposerBar> createState() => _ComposerBarState();
}

class _ComposerBarState extends State<ComposerBar> {
  final _localFocus = FocusNode();
  FocusNode get _focus => widget.focusNode ?? _localFocus;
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
    final hasCtrlOrMeta = hardware.isControlPressed || hardware.isMetaPressed;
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
    if (!canSendNow || !hasContent || widget.chat.observingOnly) {
      return KeyEventResult.ignored;
    }
    if (widget.chat.running) {
      if (widget.busySendMode == BusySendMode.steer) {
        widget.onInterruptAndSend();
      } else {
        _queue();
      }
    } else {
      widget.onSend();
    }
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_updateFocus);
    widget.controller.addListener(_onTextChanged);
  }

  void _updateFocus() {
    if (mounted) setState(() => _focused = _focus.hasFocus);
  }

  @override
  void didUpdateWidget(covariant ComposerBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusNode != widget.focusNode) {
      (oldWidget.focusNode ?? _localFocus).removeListener(_updateFocus);
      _focus.addListener(_updateFocus);
      _focused = _focus.hasFocus;
    }
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
  }

  void _onTextChanged() {
    final text = widget.controller.text;
    widget.chat.scheduleDraftSave(text);

    final value = widget.controller.value;
    final cursor = value.selection.isValid
        ? value.selection.extentOffset
        : text.length;
    final prefix = text.substring(0, cursor);
    final ready = value.composing.isCollapsed && value.selection.isCollapsed;
    final nextSlash =
        ready && RegExp(r'^/[^\s]*$').hasMatch(prefix) && cursor == text.length
        ? prefix.substring(1).toLowerCase()
        : null;
    final match = ready
        ? RegExp(r'(?:^|\s)@([^\s@]*)$').firstMatch(prefix)
        : null;
    final nextMention =
        match != null && (widget.chat.local || widget.connection.isSshVerified)
        ? match.group(1)!.toLowerCase()
        : null;
    if (nextMention != null && !widget.chat.local) {
      if (_fileOwner != widget.chat.activeId) {
        _workspaceFiles = const [];
        _fileOwner = widget.chat.activeId;
      }
      if (_workspaceFiles.isEmpty && !_loadingFiles) _fetchWorkspaceFiles();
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
    final owner = widget.chat.activeId;
    _loadingFiles = true;
    try {
      final files = await widget.connection.listWorkspaceFiles();
      if (mounted && widget.chat.activeId == owner && owner == _fileOwner) {
        setState(() => _workspaceFiles = files);
      }
    } finally {
      _loadingFiles = false;
    }
  }

  Future<void> _pickPhotos() async {
    final owner = widget.chat.activeId;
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
        if (!mounted || widget.chat.activeId != owner) return;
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
    final owner = widget.chat.activeId;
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
      if (!mounted || widget.chat.activeId != owner) return;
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
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.attachmentLimitReached)));
      }
    } catch (_) {}
  }

  Future<void> _pickFiles() async {
    final owner = widget.chat.activeId;
    final l10n = AppLocalizations.of(context);
    try {
      final files = await FilePicker.pickFiles();
      if (files.isEmpty) return;
      for (final f in files) {
        final bytes = await f.xFile.readAsBytes();
        if (bytes.isEmpty) continue;
        final sniffed = sniffImageMimeType(bytes);
        if (!mounted || widget.chat.activeId != owner) return;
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

  bool get remote =>
      widget.workspaces != null &&
      !widget.chat.local &&
      widget.chat.activeConversation?.hostKey != null &&
      !widget.connection.isDemoMode;
  String workspaceTitle(BuildContext c) {
    final conv = widget.chat.activeConversation!;
    return widget.workspaces!
            .find(conv.hostKey, conv.executionWorkspaceId)
            ?.effectiveTitle ??
        (conv.executionWorkspaceId == null
            ? tr(c, 'Agent 默认目录', 'Agent default')
            : conv.cwd ?? '/');
  }

  Future<void> _pickContext(PickMode mode) async {
    final conv = widget.chat.activeConversation!;
    final entries = await pickRemote(
      context,
      widget.workspaces!,
      conv.isLocal ? widget.chat.toolScope!.host.hostKey : conv.hostKey!,
      conv.isLocal ? widget.chat.toolScope!.cwd : conv.cwd ?? '/',
      mode,
    );
    if (mounted) addReferences(context, widget.chat, conv.id, entries);
  }

  void _workspace() => chooseWorkspace(
    context,
    widget.workspaces!,
    widget.chat,
    widget.controller,
  );
  void _hub(int tab) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) =>
          ToolHub(widget.chat, composer: widget.controller, tab: tab),
    ),
  );
  Future<void> _openPlusPanel() async {
    final l10n = AppLocalizations.of(context);
    await adaptiveSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetCtx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.plusPanelTitle,
                style: Theme.of(sheetCtx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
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
              Wrap(
                children: [
                  for (final (i, title) in [
                    tr(context, '能力', 'Tools'),
                    tr(context, '技能', 'Skills'),
                    tr(context, '流程', 'Flows'),
                    tr(context, '任务', 'Tasks'),
                    tr(context, '资料', 'Library'),
                  ].indexed)
                    TextButton(
                      onPressed: () {
                        Navigator.pop(sheetCtx);
                        _hub(i);
                      },
                      child: Text(title),
                    ),
                ],
              ),
              if (widget.chat.local &&
                  widget.workspaces != null &&
                  widget.chat.toolScope != null)
                ListTile(
                  leading: const Icon(Icons.folder_open),
                  title: Text(tr(context, '引用工作区文件', 'Attach workspace files')),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _pickContext(PickMode.mixed);
                  },
                ),
              if (remote) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final (icon, label, mode) in [
                      (
                        Icons.insert_drive_file_outlined,
                        tr(context, '远程文件', 'Remote files'),
                        PickMode.mixed,
                      ),
                      (
                        Icons.folder_open,
                        tr(context, '远程目录', 'Folders'),
                        PickMode.directories,
                      ),
                      (
                        Icons.workspaces_outline,
                        tr(context, '工作区', 'Workspace'),
                        null,
                      ),
                    ])
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: _PlusTile(
                            icon: icon,
                            label: label,
                            onTap: () {
                              Navigator.pop(sheetCtx);
                              if (mode == null) {
                                _workspace();
                              } else {
                                _pickContext(mode);
                              }
                            },
                          ),
                        ),
                      ),
                  ],
                ),
                ListTile(
                  leading: const Icon(Icons.folder_special_outlined),
                  title: Text(workspaceTitle(context)),
                  subtitle: Text(
                    widget.chat.activeConversation!.cwd ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    _workspace();
                  },
                ),
              ],
              const SizedBox(height: 14),
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: [
                    if (widget.onOpenHandoff != null) ...[
                      const Divider(height: 1),
                      ListTile(
                        key: const Key('plusHandoff'),
                        leading: const Icon(Icons.swap_calls_rounded),
                        title: Text(l10n.handoffTitle),
                        trailing: const PlatformIcon(
                          Icons.chevron_right_rounded,
                        ),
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
                        leading: const PlatformIcon(Icons.data_usage_rounded),
                        title: Text(l10n.usageSheetTitle),
                        trailing: const PlatformIcon(
                          Icons.chevron_right_rounded,
                        ),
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
    await adaptiveSheet<void>(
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
                style: Theme.of(ctx).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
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

  void _queue() {
    if (widget.onQueue case final queue?) {
      queue();
    } else if (widget.chat.enqueueMessage(widget.controller.text)) {
      widget.controller.clear();
    }
  }

  String _actionLabel(SessionAction a) => switch (a) {
    SessionAction.restrictWrites => tr(
      context,
      '本次连接限制为只读（保留计划模式）',
      'Restrict connection to read-only',
    ),
    SessionAction.defaultAccess => tr(
      context,
      '撤销本次只读限制，沿用主机权限',
      'Remove local restriction and use host policy',
    ),
    SessionAction.fast => tr(
      context,
      '开启快速模式，可能增加额度消耗',
      'Use fast mode with increased usage',
    ),
    SessionAction.standard => tr(context, '恢复默认速度', 'Restore default speed'),
    SessionAction.goal => tr(
      context,
      '设置或替换持续目标，可能持续消耗额度',
      'Set or replace a continuing goal. May consume additional quota.',
    ),
    SessionAction.clearGoal => tr(context, '清除持续目标', 'Clear continuing goal'),
    SessionAction.compact => tr(
      context,
      '请求 Agent 压缩当前上下文',
      'Ask the agent to compact context',
    ),
  };
  Future<void> _confirmAction(
    SessionActions session,
    SessionAction action,
  ) async {
    final id = widget.chat.activeId;
    final draft = widget.controller.text;
    String objective = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_actionLabel(action)),
        content: action == SessionAction.goal
            ? TextField(
                autofocus: true,
                maxLines: 4,
                maxLength: 2000,
                onChanged: (v) => objective = v,
              )
            : null,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr(ctx, '取消', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr(ctx, '确认', 'Confirm')),
          ),
        ],
      ),
    );
    bool valid() =>
        mounted &&
        id == widget.chat.activeId &&
        identical(session, widget.connection.activeSession);
    if (ok != true ||
        !valid() ||
        widget.chat.running ||
        widget.chat.readOnlyRemote) {
      return;
    }
    try {
      await session.execute(action, objective: objective);
      if (!mounted || !valid()) return;
      if (widget.controller.text == draft) widget.controller.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr(context, '已应用请求', 'Request accepted'))),
      );
    } catch (_) {
      if (mounted && valid()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                context,
                '当前会话未确认操作，请检查状态',
                'Action unconfirmed. Check session status.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _workflow({bool review = false}) async {
    final chat = widget.chat;
    final owner = chat.activeId;
    final before = widget.controller.text;
    final session = widget.connection.activeSession;
    bool valid() =>
        mounted &&
        identical(widget.chat, chat) &&
        owner == chat.activeId &&
        identical(session, widget.connection.activeSession);
    bool ready() =>
        valid() &&
        !chat.running &&
        !chat.local &&
        !chat.readOnlyRemote &&
        session != null &&
        chat.pendingAttachments.isEmpty &&
        chat.quotedText == null &&
        chat.queuedTurns.isEmpty;
    List<String> steps;
    if (review) {
      if (!ready()) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr(ctx, '审阅当前工作区', 'Review workspace')),
          content: Text(
            tr(
              ctx,
              'Codex 将审阅已暂存、未暂存及未跟踪的文件。',
              'Codex will review staged, unstaged and untracked files.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(tr(ctx, '取消', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr(ctx, '开始审阅', 'Review')),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      steps = ['/review'];
    } else {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || !valid() || widget.controller.text != before) return;
      final result = await chooseRecipe(context, prefs, ready());
      if (result == null || !valid() || widget.controller.text != before) {
        return;
      }
      steps = result.prompts;
      if (!result.run) {
        widget.controller.text = steps.join('\n\n');
        return;
      }
    }
    if (!ready() || widget.controller.text != before || session == null) return;
    var interrupted = false;
    final controller = widget.controller;
    void changed() {
      if (controller.text.isNotEmpty) interrupted = true;
    }

    void check() {
      if (!valid() || chat.queuedTurns.isNotEmpty || chat.readOnlyRemote) {
        interrupted = true;
      }
    }

    controller.addListener(changed);
    chat.addListener(check);
    try {
      for (final step in steps) {
        if (!mounted ||
            interrupted ||
            !ready() ||
            ModalRoute.of(context)?.isCurrent == false) {
          break;
        }
        final ok = await chat.submitBoundStep(
          step,
          session,
          review: review,
          onAccepted: () {
            if (valid() && controller.text == before) controller.clear();
          },
        );
        if (!ok) {
          if (mounted && valid()) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(context, '步骤未确认完成，已停止', 'Step unconfirmed. Stopped.'),
                ),
              ),
            );
          }
          break;
        }
      }
    } finally {
      controller.removeListener(changed);
      chat.removeListener(check);
    }
  }

  void _executeSlashCommand(String name) {
    if (name == 'review' && widget.connection.activeSession is NativeReviewer) {
      _workflow(review: true);
      return;
    }
    if (name == 'workflow') {
      _workflow();
      return;
    }
    final provider = widget.chat.local ? null : widget.connection.activeSession;
    if (provider is SessionActions) {
      for (final a in (provider as SessionActions).actions) {
        if (a.name == name) {
          _confirmAction(provider as SessionActions, a);
          return;
        }
      }
    }
    if (provider is ExtensionProvider) {
      for (final k in (provider as ExtensionProvider).catalogs) {
        if (k.name == name) {
          _directory(provider as ExtensionProvider, k);
          return;
        }
      }
    }
    widget.controller.clear();
    setState(() => _slashQuery = null);
    switch (name) {
      case 'skills':
        _hub(1);
      case 'new':
        widget.onNewChat();
      case 'plan':
        if (!widget.chat.readOnlyRemote && !widget.chat.running) {
          _togglePlan(true);
        }
      case 'status':
        final conv = widget.chat.activeConversation;
        showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr(ctx, '会话状态', 'Session status')),
            content: SelectableText(
              [
                conv?.agentTitle,
                conv?.cwd,
                conv?.remoteSessionId,
                _modelSummaryLabel(
                  AppLocalizations.of(ctx),
                  widget.connection.currentCapabilities,
                ),
                widget.connection.currentCapabilities.currentModeId,
                if (conv?.persistentSessions == true)
                  widget.chat.persistentStateFor(widget.chat.activeId).name,
              ].whereType<String>().join('\n'),
            ),
          ),
        );
      case 'model':
      case 'effort':
      case 'mode':
        widget.onOpenModelSheet();
      case 'clear':
        widget.chat.clearAttachments();
        widget.chat.setQuote(null);
      case 'usage':
      case 'quota':
        widget.onOpenQuota?.call();
      case 'handoff':
        widget.onOpenHandoff?.call();
      case 'reviewDraft':
        widget.controller.text = tr(
          context,
          '请只读审查当前工作区未提交的变更。按严重程度列出问题、文件和行号、复现条件与测试缺口。不要修改文件。',
          'Review uncommitted changes without editing. Report findings by severity, file and line, reproduction steps and test gaps.',
        );
      case 'summary':
        widget.controller.text = tr(
          context,
          '请简要总结当前对话，以便后续继续。',
          'Please summarize this conversation for later use.',
        );
      default:
        widget.controller.text = '/$name ';
        widget.controller.selection = TextSelection.collapsed(
          offset: widget.controller.text.length,
        );
    }
  }

  String? _fileOwner;
  void _insertWorkspaceFile(String path) {
    final v = widget.controller.value;
    final end = v.selection.isValid ? v.selection.extentOffset : v.text.length;
    final start = v.text.substring(0, end).lastIndexOf('@');
    if (start < 0) return;
    final replacement = '@$path ';
    widget.controller.value = TextEditingValue(
      text: v.text.replaceRange(start, end, replacement),
      selection: TextSelection.collapsed(offset: start + replacement.length),
    );
    _focus.requestFocus();
  }

  String _title(CatalogKind k) => switch (k) {
    CatalogKind.skills => tr(context, '技能', 'Skills'),
    CatalogKind.apps => tr(context, '应用与连接器', 'Apps & connectors'),
    CatalogKind.plugins => tr(context, '插件', 'Plugins'),
    _ => 'MCP',
  };

  Future<void> _directory(ExtensionProvider provider, CatalogKind kind) async {
    final id = widget.chat.activeId;
    final before = widget.controller.value;
    final mention = _mentionQuery != null;
    final prefs = await SharedPreferences.getInstance();
    if (!mounted ||
        id != widget.chat.activeId ||
        !identical(widget.connection.activeSession, provider)) {
      return;
    }
    const starsKey = 'agentlink.directory.stars';
    const recentKey = 'agentlink.directory.recent';
    final stars = (prefs.getStringList(starsKey) ?? []).toSet();
    final recent = prefs.getStringList(recentKey) ?? <String>[];
    String keyFor(ExtensionEntry e) => e.token.split('#').last;
    final aliases = <String, String>{};
    Future<List<ExtensionEntry>> load({bool force = false}) async {
      final entries = await provider.catalog(kind, force: force);
      final names = entries
          .map((e) => e.name)
          .where((n) => RegExp(r'[一-鿿]').hasMatch(n))
          .toSet()
          .toList();
      if (names.isNotEmpty && defaultTargetPlatform == TargetPlatform.iOS) {
        try {
          final values = await const MethodChannel('agent_chat/search')
              .invokeListMethod<String>('aliases', names);
          if (values != null && values.length == names.length) {
            aliases.addAll(Map.fromIterables(names, values));
          }
        } on PlatformException {
          /* use literal search */
        } on MissingPluginException {
          /* older host */
        }
      }
      return entries;
    }

    int rank(ExtensionEntry e) {
      if (!e.selectable) return 100;
      final key = keyFor(e);
      if (stars.contains(key)) return -1;
      final i = recent.indexOf(key);
      return i < 0 ? 50 : i;
    }

    var future = load();
    var filter = _mentionQuery ?? '';
    final entry = await showModalBottomSheet<ExtensionEntry>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
          child: FractionallySizedBox(
            heightFactor: .72,
            child: Column(
              children: [
                ListTile(
                  title: Text(_title(kind)),
                  subtitle: kind == CatalogKind.apps
                      ? Text(
                          tr(
                            ctx,
                            '发送时会重新验证授权，刷新可查看完整目录。',
                            'Access is verified on send. Refresh for the full directory.',
                          ),
                        )
                      : null,
                  trailing: IconButton(
                    icon: const Icon(Icons.refresh),
                    onPressed: () => update(() => future = load(force: true)),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: TextFormField(
                    initialValue: filter,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: tr(ctx, '搜索', 'Search'),
                    ),
                    onChanged: (v) => update(() => filter = v.toLowerCase()),
                  ),
                ),
                Expanded(
                  child: FutureBuilder<List<ExtensionEntry>>(
                    future: future,
                    builder: (ctx, snap) {
                      if (snap.hasError) {
                        return Center(
                          child: Text(
                            tr(
                              ctx,
                              '目录暂不可用，请刷新',
                              'Directory unavailable. Refresh to retry.',
                            ),
                          ),
                        );
                      }
                      if (!snap.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final rows = snap.data!
                          .where(
                            (e) =>
                                ('${e.name} ${e.description} ${aliases[e.name] ?? ''}')
                                    .toLowerCase()
                                    .contains(filter),
                          )
                          .toList();
                      rows.sort((a, b) {
                        final order = rank(a).compareTo(rank(b));
                        return order != 0 ? order : a.name.compareTo(b.name);
                      });
                      if (rows.isEmpty) {
                        return Center(
                          child: Text(tr(ctx, '没有匹配的项目', 'No matches')),
                        );
                      }
                      return ListView.builder(
                        itemCount: rows.length,
                        itemBuilder: (ctx, i) {
                          final e = rows[i];
                          return ListTile(
                            leading: !e.selectable
                                ? null
                                : IconButton(
                                    tooltip: tr(
                                      ctx,
                                      '收藏或取消收藏',
                                      'Toggle favorite',
                                    ),
                                    icon: Icon(
                                      stars.contains(keyFor(e))
                                          ? Icons.star
                                          : Icons.star_border,
                                    ),
                                    onPressed: () {
                                      update(() {
                                        if (!stars.remove(keyFor(e))) {
                                          stars.add(keyFor(e));
                                        }
                                      });
                                      prefs.setStringList(
                                        starsKey,
                                        stars.toList(),
                                      );
                                    },
                                  ),
                            title: Text(e.name),
                            subtitle: Text(
                              e.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: e.selectable
                                ? const Icon(Icons.add_circle_outline)
                                : Text(tr(ctx, '仅查看', 'View only')),
                            onTap: e.selectable
                                ? () => Navigator.pop(ctx, e)
                                : null,
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted ||
        entry == null ||
        widget.chat.activeId != id ||
        !identical(widget.connection.activeSession, provider) ||
        widget.controller.text != before.text) {
      return;
    }
    recent.remove(keyFor(entry));
    recent.insert(0, keyFor(entry));
    prefs.setStringList(recentKey, recent.take(20).toList());
    if (mention) {
      widget.controller.value = before;
      _insertWorkspaceFile(entry.token.substring(1));
    } else {
      widget.controller.text = '${entry.token} ';
      widget.controller.selection = TextSelection.collapsed(
        offset: widget.controller.text.length,
      );
    }
  }

  String _modelSummaryLabel(AppLocalizations l10n, AgentCapabilities caps) {
    final model = caps.currentModelLabel
        ?.replaceFirst(RegExp(r'^GPT-', caseSensitive: false), '')
        .replaceAll('-', ' ');
    final raw = caps.currentEffortLabel;
    final effort = Localizations.localeOf(context).languageCode == 'zh'
        ? const {
                'low': '低',
                'medium': '中',
                'high': '高',
                'xhigh': '极高',
                'max': '最高',
              }[raw?.toLowerCase()] ??
              raw
        : raw;
    if (model != null && effort != null) return '$model · $effort';
    if (model != null) return model;
    if (effort != null) return '${l10n.modelChipDefault} · $effort';
    return l10n.modelChipDefault;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    _focus.removeListener(_updateFocus);
    _localFocus.dispose();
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

  Future<void> _togglePlan(bool enabled) async {
    final origin = widget.chat.activeId;
    final applied = await widget.chat.planMode(enabled);
    if (mounted && widget.chat.activeId == origin && !applied) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              context,
              '无法切换计划模式，请检查当前连接和主机权限',
              'Could not switch plan mode. Check connection and host access.',
            ),
          ),
        ),
      );
    }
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
    final state = widget.chat.controlsSnapshot;
    final agentName = widget.chat.activeConversation == null
        ? widget.connection.selectedAgent?.title
        : state.agent.label;
    final caps = state.capabilities;
    final hasDraftOrFiles =
        widget.controller.text.trim().isNotEmpty ||
        widget.chat.pendingAttachments.isNotEmpty;
    final ios = Theme.of(context).platform == TargetPlatform.iOS;
    final view = View.of(context);
    final usable =
        MediaQuery.sizeOf(context).height -
        view.viewInsets.bottom / view.devicePixelRatio;
    final lines = ios
        ? ((usable - 240) / MediaQuery.textScalerOf(context).scale(24))
              .floor()
              .clamp(1, 6)
        : 6;
    final showFooter =
        _focused || hasDraftOrFiles || widget.controller.text.isNotEmpty;

    final active = widget.chat.local ? null : widget.connection.activeSession;
    final provider = active is ExtensionProvider
        ? active as ExtensionProvider
        : null;
    final access = active is WriteRestriction
        ? active as WriteRestriction
        : null;
    final accessAction = access?.readOnly == true
        ? SessionAction.defaultAccess
        : SessionAction.restrictWrites;
    final builtInSlash = [
      SlashCommandSpec(
        name: 'workflow',
        description: tr(
          context,
          '预览、插入或顺序运行工作流',
          'Preview, insert or run a workflow',
        ),
      ),
      SlashCommandSpec(
        name: 'reviewDraft',
        description: tr(context, '插入代码审阅提示词', 'Draft a code review request'),
      ),
      if (active is NativeReviewer &&
          (active as NativeReviewer).canReview &&
          !running &&
          !widget.chat.readOnlyRemote)
        SlashCommandSpec(
          name: 'review',
          description: tr(
            context,
            'Codex 原生审阅未提交更改',
            'Review uncommitted changes',
          ),
        ),
      if (active is SessionActions && !running && !widget.chat.readOnlyRemote)
        for (final a in (active as SessionActions).actions)
          SlashCommandSpec(name: a.name, description: _actionLabel(a)),
      SlashCommandSpec(
        name: 'status',
        description: tr(context, '当前会话状态', 'Session status'),
      ),
      if (caps.supportsPlanMode &&
          !widget.chat.readOnlyRemote &&
          !widget.chat.running)
        SlashCommandSpec(
          name: 'plan',
          description: tr(context, '下一轮使用计划模式', 'Plan the next turn'),
        ),
      if (widget.chat.local)
        SlashCommandSpec(
          name: 'skills',
          description: tr(context, '选择技能', 'Choose a skill'),
        ),
      if (provider != null)
        for (final k in provider.catalogs)
          SlashCommandSpec(name: k.name, description: _title(k)),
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
        name: 'summary',
        description: tr(context, '插入总结提示词', 'Insert summary prompt'),
        isBuiltIn: true,
      ),
      if (widget.onOpenQuota != null)
        SlashCommandSpec(
          name: 'usage',
          description: l10n.quotaDashboardTitle,
          isBuiltIn: true,
        ),
      if (widget.onOpenQuota != null)
        SlashCommandSpec(
          name: 'quota',
          description: l10n.quotaDashboardTitle,
          isBuiltIn: true,
        ),
      ...caps.commands.where(
        (command) =>
            widget.onOpenQuota == null ||
            (command.name != 'usage' && command.name != 'quota'),
      ),
    ];
    final matchingSlash = _slashQuery == null
        ? const <SlashCommandSpec>[]
        : builtInSlash
              .where(
                (c) =>
                    c.name.toLowerCase().contains(_slashQuery!) ||
                    c.description.toLowerCase().contains(_slashQuery!),
              )
              .take(48)
              .toList();

    final matchingFiles = widget.chat.local || _mentionQuery == null
        ? const <String>[]
        : _workspaceFiles
              .where((f) => f.toLowerCase().contains(_mentionQuery!))
              .take(6)
              .toList();

    final bar = Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.controller.value.composing.isCollapsed)
            Wrap(
              children: [
                for (final match in RegExp(
                  r'@\{(?:skill|skills|apps):([^}]+)#[^}]+\}',
                ).allMatches(widget.controller.text))
                  InputChip(
                    label: Text(match[1]!, overflow: TextOverflow.ellipsis),
                    onDeleted: () {
                      final text = widget.controller.text;
                      if (text != match.input ||
                          !widget.controller.value.composing.isCollapsed) {
                        return;
                      }
                      widget.controller.value = TextEditingValue(
                        text: text.replaceRange(match.start, match.end, ''),
                        selection: TextSelection.collapsed(offset: match.start),
                      );
                    },
                  ),
              ],
            ),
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
          if (_mentionQuery != null &&
              (matchingFiles.isNotEmpty ||
                  provider != null ||
                  widget.chat.local))
            _SuggestionOverlay(
              header: l10n.workspaceFilesHeader,
              children: [
                if (widget.chat.local)
                  ListTile(
                    leading: const Icon(Icons.auto_awesome),
                    title: Text(tr(context, '选择技能', 'Choose skill')),
                    onTap: () {
                      final q = _mentionQuery;
                      if (q != null) {
                        final t = widget.controller.text;
                        if (t.endsWith('@$q')) {
                          widget.controller.text = t.substring(
                            0,
                            t.length - q.length - 1,
                          );
                        }
                      }
                      _hub(1);
                    },
                  ),
                if (provider != null && provider.catalogs.isNotEmpty)
                  Wrap(
                    children: [
                      for (final k in provider.catalogs)
                        TextButton(
                          onPressed: () => _directory(provider, k),
                          child: Text(_title(k)),
                        ),
                    ],
                  ),
                if (_fileOwner == widget.chat.activeId)
                  for (final f in matchingFiles)
                    ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.insert_drive_file_outlined,
                        size: 18,
                      ),
                      title: Text(
                        f,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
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
                    icon: const PlatformIcon(Icons.close_rounded, size: 16),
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
                  Icon(Icons.reply_rounded, size: 16, color: colors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.composerAnswerPendingHint,
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: colors.onPrimaryContainer),
                    ),
                  ),
                ],
              ),
            ),
          if (remote &&
              widget.chat.entries.isEmpty &&
              MediaQuery.viewInsetsOf(context).bottom == 0)
            TextButton.icon(
              onPressed: _workspace,
              icon: const PlatformIcon(Icons.folder_outlined, size: 16),
              label: Text(
                '${workspaceTitle(context)} ▾',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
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
          ClipRRect(
            borderRadius: BorderRadius.circular(showFooter ? 22 : 26),
            child: AdaptiveSurface(
              flutterGlass: true,
              lightweight: true,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  color: Colors.transparent,
                  borderRadius: BorderRadius.circular(showFooter ? 22 : 26),
                  border: Border.all(
                    color: _focused
                        ? colors.primary.withValues(alpha: 0.55)
                        : colors.outlineVariant.withValues(alpha: 0.65),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () {
                    _focus.requestFocus();
                    SystemChannels.textInput.invokeMethod<void>(
                      'TextInput.show',
                    );
                  },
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
                                icon: const PlatformIcon(
                                  Icons.close_rounded,
                                  size: 16,
                                ),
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
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, index) {
                              final att = widget.chat.pendingAttachments[index];
                              if (att.remote != null &&
                                  widget.workspaces != null) {
                                final ref = att.remote!;
                                return InputChip(
                                  avatar: Icon(
                                    ref.directory
                                        ? Icons.folder
                                        : Icons.description,
                                    size: 18,
                                  ),
                                  label: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 180,
                                    ),
                                    child: Text(
                                      '${ref.body == null ? "" : tr(context, "正文 · ", "Text · ")}${att.name}',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  tooltip: ref.path,
                                  onPressed: () => inspectReference(
                                    context,
                                    widget.chat,
                                    widget.workspaces!,
                                    att,
                                  ),
                                  onDeleted: () =>
                                      widget.chat.removeAttachment(att.id),
                                );
                              }
                              return _AttachmentChip(
                                attachment: att,
                                onRemove: () =>
                                    widget.chat.removeAttachment(att.id),
                              );
                            },
                          ),
                        ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (!showFooter)
                            ContextRing(
                              fraction: widget
                                  .chat
                                  .activeConversation
                                  ?.latestUsage
                                  ?.contextFraction,
                              child: _PlusButton(
                                enabled: online,
                                onTap: _openPlusPanel,
                                onLongPress: _openFullscreenDraft,
                              ),
                            ),
                          Expanded(
                            key: const ValueKey("stableEditor"),
                            child: Padding(
                              padding: EdgeInsets.only(
                                left: showFooter ? 8 : 4,
                              ),
                              child: Focus(
                                onKeyEvent: _handleKeyEvent,
                                child: TextField(
                                  key: const Key('chatInput'),
                                  controller: widget.controller,
                                  focusNode: _focus,
                                  onTapAlwaysCalled: true,
                                  onTap: () {
                                    _focus.requestFocus();
                                    WidgetsBinding.instance
                                        .addPostFrameCallback((_) {
                                          if (mounted && _focus.hasFocus) {
                                            SystemChannels.textInput
                                                .invokeMethod<void>(
                                                  'TextInput.show',
                                                );
                                          }
                                        });
                                  },
                                  minLines: 1,
                                  maxLines: lines,
                                  scrollPadding: ios
                                      ? EdgeInsets.zero
                                      : const EdgeInsets.all(20),
                                  textInputAction: TextInputAction.newline,
                                  contentInsertionConfiguration:
                                      ContentInsertionConfiguration(
                                        allowedMimeTypes: const [
                                          'image/png',
                                          'image/jpeg',
                                          'image/webp',
                                          'image/gif',
                                        ],
                                        onContentInserted:
                                            _handleImeContentInserted,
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
                          if (!showFooter)
                            _buildActionButton(
                              l10n,
                              online,
                              running,
                              hasDraftOrFiles,
                            ),
                        ],
                      ),
                      if (showFooter)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              _PlusButton(
                                enabled: online,
                                onTap: _openPlusPanel,
                                onLongPress: _openFullscreenDraft,
                              ),
                              Expanded(
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: TextFieldTapRegion(
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          key: const Key('contextWindow'),
                                          tooltip: tr(
                                            context,
                                            '上下文窗口',
                                            'Context window',
                                          ),
                                          onPressed: () => showContextWindow(
                                            context,
                                            widget.chat,
                                            widget.controller,
                                            widget.onOpenUsage,
                                          ),
                                          icon: ContextRing(
                                            fraction: state.context.fraction,
                                            child: const SizedBox.square(
                                              dimension: 22,
                                              child: Icon(
                                                Icons.data_usage,
                                                size: 15,
                                              ),
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          key: const Key('composerAgent'),
                                          onPressed: widget.onAgent,
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 90,
                                            ),
                                            child: Text(
                                              state.agent.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                        TextButton(
                                          key: const Key('modelEffortPill'),
                                          onPressed: widget.onOpenModelSheet,
                                          child: ConstrainedBox(
                                            constraints: const BoxConstraints(
                                              maxWidth: 142,
                                            ),
                                            child: Text(
                                              _modelSummaryLabel(l10n, caps),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ),
                                        if (state.canPlan)
                                          FilterChip(
                                            key: const Key('composerPlan'),
                                            selected: state.plan,
                                            label: Text(
                                              tr(context, '计划', 'Plan'),
                                            ),
                                            onSelected:
                                                running ||
                                                    widget.chat.readOnlyRemote
                                                ? null
                                                : _togglePlan,
                                          ),
                                        TextButton(
                                          key: const Key('toolHub'),
                                          onPressed: () =>
                                              Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) => ToolHub(
                                                    widget.chat,
                                                    composer: widget.controller,
                                                  ),
                                                ),
                                              ),
                                          child: Text(
                                            state.workspaces.isEmpty
                                                ? tr(context, '工具', 'Tools')
                                                : 'SSH · ${state.workspaces.length}',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                key: const Key('sessionAccess'),
                                tooltip: accessLabel(context, state.level),
                                icon: Icon(
                                  state.level == AccessLevel.full
                                      ? Icons.gpp_maybe_outlined
                                      : state.level == AccessLevel.read
                                      ? Icons.lock_outline
                                      : Icons.shield_outlined,
                                  color: state.level == AccessLevel.full
                                      ? Colors.deepOrange
                                      : null,
                                ),
                                onPressed: () => sessionAccess(
                                  context,
                                  widget.chat,
                                  nativeAccess:
                                      access != null &&
                                          active is SessionActions &&
                                          !running &&
                                          (active as SessionActions).actions
                                              .contains(accessAction)
                                      ? () => _confirmAction(
                                          active as SessionActions,
                                          accessAction,
                                        )
                                      : null,
                                ),
                              ),
                              _buildActionButton(
                                l10n,
                                online,
                                running,
                                hasDraftOrFiles,
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (!ios) return bar;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            colors.surface.withValues(alpha: 0),
            colors.surface.withValues(alpha: .32),
            colors.surface,
          ],
          stops: const [0, .68, 1],
        ),
      ),
      child: bar,
    );
  }

  Widget _buildActionButton(
    AppLocalizations l10n,
    bool online,
    bool running,
    bool hasDraftOrFiles,
  ) {
    if (widget.chat.observingOnly) {
      return IconButton.filledTonal(
        key: const Key('checkRemoteTask'),
        tooltip: MaterialLocalizations.of(context)
            .refreshIndicatorSemanticLabel,
        icon: const PlatformIcon(Icons.refresh),
        onPressed: () => widget.chat.pullRemoteHistory(widget.chat.activeId),
      );
    }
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
              _queue();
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
        icon: const AdaptiveGlyph(UiGlyph.microphone, size: UiMetrics.action),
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
      icon: PlatformIcon(
        running ? Icons.stop_rounded : Icons.arrow_upward_rounded,
        size: UiMetrics.action,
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
        visualDensity: VisualDensity.standard,
        onPressed: enabled ? onTap : null,
        icon: const AdaptiveGlyph(UiGlyph.add, size: UiMetrics.action),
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
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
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
        GestureDetector(
          onTap: attachment.bytes == null
              ? null
              : () => previewAttachment(context, attachment),
          child: Container(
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
              child: PlatformIcon(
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
