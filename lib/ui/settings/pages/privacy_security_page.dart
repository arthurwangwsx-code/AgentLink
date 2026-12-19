import '../../../core/app_metadata.dart';
import '../../../domain/content_reference.dart';
import '../../preview/content_preview.dart';

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';

class PrivacySecurityPage extends StatelessWidget {
  const PrivacySecurityPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final zh = l10n.localeName.startsWith('zh');
    const policy = String.fromEnvironment('AGENTLINK_PRIVACY_URL');
    final uri = Uri.tryParse(policy);
    final items = [
      (
        Icons.share_outlined,
        zh ? '第三方 AI 数据分享' : 'Sharing with third-party AI',
        zh
            ? '发送前请检查服务地址和主机上的 AI 配置。每次聊天授权仅适用于当前轮次，取消可阻止本次发送。已经发送的数据由接收方管理，清除本机记录不会删除远端副本。'
            : 'Check the endpoint and the AI settings on your host. Each chat permission applies to one turn. Cancel to prevent that send. Clearing local history does not erase copies already sent to recipients.',
      ),
      (
        Icons.auto_awesome_outlined,
        zh ? '本地 AI 与工具' : 'Local AI and tools',
        zh
            ? '手机组织请求，模型在所选服务运行。对话上下文、附件与工具输出将发送给该服务。SSH 授权仅在当前应用会话有效。模型密钥保存在本机安全存储，删除渠道时一并移除。'
            : 'The phone runs the agent loop. The selected provider receives context, attachments and tool outputs. SSH grants expire on restart. Model keys use device secure storage and are removed with the channel.',
      ),
      (
        Icons.key_off_rounded,
        l10n.privacyCardCredTitle,
        l10n.privacyCardCredBody,
      ),
      (
        Icons.verified_user_outlined,
        l10n.privacyCardTrustTitle,
        l10n.privacyCardTrustBody,
      ),
      (
        Icons.phonelink_lock_rounded,
        l10n.privacyCardLocalTitle,
        l10n.privacyCardLocalBody,
      ),
      (
        Icons.shield_outlined,
        l10n.privacyCardRenderTitle,
        l10n.privacyCardRenderBody,
      ),
      (
        Icons.mail_outline_rounded,
        l10n.privacyContactTitle,
        AppMetadata.supportEmail,
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: Text(l10n.aboutPrivacyTitle)),
      bottomNavigationBar:
          uri != null &&
              uri.scheme == 'https' &&
              uri.host.isNotEmpty &&
              uri.userInfo.isEmpty
          ? SafeArea(
              child: TextButton(
                onPressed: () => openContentReference(
                  context,
                  reference: WebReference(policy, uri),
                  label: l10n.aboutPrivacyTitle,
                ),
                child: Text(zh ? '查看完整隐私政策' : 'Read the full privacy policy'),
              ),
            )
          : null,
      body: SafeArea(
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final (icon, title, body) = items[index];
            final colors = Theme.of(context).colorScheme;
            return Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: colors.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(icon, size: 20, color: colors.primary),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            body,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  height: 1.5,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
