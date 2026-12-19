import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../settings/pages/privacy_security_page.dart';
import '../settings/pages/terms_of_service_page.dart';

enum OnboardingChoice { local, connectHost, startDemo, openGuide, skipped }

/// First-launch welcome & interactive onboarding wizard.
/// Can also be replayed anytime from Settings -> New User Guide & Demo.
class OnboardingPage extends StatefulWidget {
  final ValueChanged<OnboardingChoice>? onFinish;

  const OnboardingPage({super.key, this.onFinish});

  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _pageController = PageController();
  int _pageIndex = 0;

  void _finish(OnboardingChoice choice) {
    if (widget.onFinish != null) {
      widget.onFinish!(choice);
    } else {
      Navigator.of(context).pop(choice);
    }
  }

  void _nextPage() {
    if (_pageIndex < 2) {
      _pageController.animateToPage(
        _pageIndex + 1,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 12, 0),
                  child: Row(
                    children: [
                      Icon(
                        Icons.auto_awesome_rounded,
                        size: 20,
                        color: colors.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'AgentLink',
                        style: Theme.of(context).textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      const Spacer(),
                      TextButton(
                        key: const Key('onboardingSkip'),
                        onPressed: () => _finish(OnboardingChoice.skipped),
                        child: Text(l10n.onboardingSkipAction),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    onPageChanged: (idx) => setState(() => _pageIndex = idx),
                    children: [
                      _SlideFrame(
                        icon: Icons.terminal_rounded,
                        accent: colors.primary,
                        title: l10n.onboardingStep1Title,
                        body: l10n.onboardingStep1Body,
                        highlights: const [
                          (Icons.lock_outline_rounded, 'SSH / Tailscale'),
                          (
                            Icons.memory_rounded,
                            'Codex · Claude · Hermes · AGY',
                          ),
                          (Icons.vpn_key_outlined, 'Keychain / Keystore'),
                        ],
                      ),
                      _SlideFrame(
                        icon: Icons.hub_outlined,
                        accent: const Color(0xFF4ADE80),
                        title: l10n.onboardingStep2Title,
                        body: l10n.onboardingStep2Body,
                        highlights: const [
                          (Icons.dns_outlined, 'Multi-Host Pool'),
                          (Icons.forum_outlined, 'Concurrent Chats'),
                          (Icons.swipe_rounded, 'Left & Right Edge Swipes'),
                        ],
                      ),
                      _ActionSlide(
                        dark: dark,
                        onLocal: () => _finish(OnboardingChoice.local),
                        onConnectHost: () =>
                            _finish(OnboardingChoice.connectHost),
                        onStartDemo: () => _finish(OnboardingChoice.startDemo),
                        onOpenGuide: () => _finish(OnboardingChoice.openGuide),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 3; i++)
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              width: _pageIndex == i ? 22 : 7,
                              height: 7,
                              decoration: BoxDecoration(
                                color: _pageIndex == i
                                    ? colors.primary
                                    : colors.outlineVariant,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                        ],
                      ),
                      if (_pageIndex < 2) ...[
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const Key('onboardingNext'),
                            onPressed: _nextPage,
                            child: Text(l10n.onboardingNextAction),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      Text(
                        l10n.onboardingLegalNotice,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 12,
                        alignment: WrapAlignment.center,
                        children: [
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const PrivacySecurityPage(),
                              ),
                            ),
                            child: Text(l10n.aboutPrivacyTitle),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const TermsOfServicePage(),
                              ),
                            ),
                            child: Text(l10n.aboutTermsTitle),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SlideFrame extends StatelessWidget {
  final IconData icon;
  final Color accent;
  final String title;
  final String body;
  final List<(IconData, String)> highlights;

  const _SlideFrame({
    required this.icon,
    required this.accent,
    required this.title,
    required this.body,
    required this.highlights,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
      child: Column(
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Icon(icon, size: 38, color: accent),
          ),
          const SizedBox(height: 24),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700, height: 1.25),
          ),
          const SizedBox(height: 12),
          Text(
            body,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant, height: 1.55),
          ),
          const SizedBox(height: 24),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final (chipIcon, label) in highlights)
                Chip(
                  avatar: Icon(chipIcon, size: 16, color: accent),
                  label: Text(label),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionSlide extends StatelessWidget {
  final bool dark;
  final VoidCallback onLocal;
  final VoidCallback onConnectHost;
  final VoidCallback onStartDemo;
  final VoidCallback onOpenGuide;

  const _ActionSlide({
    required this.dark,
    required this.onConnectHost,
    required this.onLocal,
    required this.onStartDemo,
    required this.onOpenGuide,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(Icons.rocket_launch_outlined, size: 46, color: colors.primary),
          const SizedBox(height: 18),
          Text(
            l10n.onboardingStep3Title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Text(
            l10n.onboardingStep3Body,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: colors.onSurfaceVariant, height: 1.5),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onLocal,
            icon: const Icon(Icons.auto_awesome_outlined),
            label: Text(l10n.modelChannelsTitle),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            key: const Key('onboardingConnectHost'),
            onPressed: onConnectHost,
            icon: const Icon(Icons.dns_outlined),
            label: Text(l10n.onboardingConnectHostAction),
          ),
          const SizedBox(height: 10),
          FilledButton.tonalIcon(
            key: const Key('onboardingStartDemo'),
            onPressed: onStartDemo,
            icon: const Icon(Icons.play_circle_outline_rounded),
            label: Text(l10n.onboardingTryDemoAction),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            key: const Key('onboardingOpenGuide'),
            onPressed: onOpenGuide,
            icon: const Icon(Icons.menu_book_outlined),
            label: Text(l10n.onboardingOpenGuideAction),
          ),
        ],
      ),
    );
  }
}
