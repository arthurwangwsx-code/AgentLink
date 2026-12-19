import 'package:flutter/material.dart';

/// No persistent grant. Only the identified request is allowed.
Future<bool> confirmSharing(
  BuildContext? context,
  String target,
  bool remote,
) async {
  if (context == null || !context.mounted) return false;
  final zh = Localizations.localeOf(context).languageCode == 'zh';
  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(zh ? '允许本轮分享？' : 'Share for this turn?'),
          scrollable: true,
          content: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(target, style: Theme.of(dialog).textTheme.titleSmall),
              const SizedBox(height: 12),
              Text(
                zh ? '为了生成回复，本轮可能发送消息、相关历史、附件和工具输出，其中可能包含个人或项目数据。' : 'To generate a reply, this turn may send messages, relevant history, attachments and tool results, including personal or project data.',
              ),
              const SizedBox(height: 10),
              Text(
                remote
                    ? (zh
                          ? '主机上的助手可能转发给其配置的第三方 AI 服务。请先核对主机上的服务商和留存政策，不确定时请取消。'
                          : 'The host agent may forward this data to its configured third-party AI. Check the provider and retention policy on the host. Cancel if unsure.')
                    : (zh
                          ? '所选 AI 服务按其隐私政策处理和保留数据。'
                          : 'The selected AI service handles and retains data under its own policy.'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(zh ? '取消' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(zh ? '仅允许本轮' : 'Allow this turn'),
            ),
          ],
        ),
      ) ??
      false;
}
