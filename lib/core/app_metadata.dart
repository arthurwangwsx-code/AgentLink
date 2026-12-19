class ReleaseNoteItem {
  final String version;
  final String date;
  final String summaryKey;

  const ReleaseNoteItem({
    required this.version,
    required this.date,
    required this.summaryKey,
  });
}

class AppMetadata {
  static const String appName = 'AgentLink';
  static const String version = '0.3.9';
  static const String buildNumber = '53';
  static const String fullVersion = 'v$version ($buildNumber)';

  // Optional release-time compliance and support slots.
  // When null or empty, the About page hides them cleanly.
  static const String? homepageUrl = null;
  static const String supportEmail = 'arthur.wang.wsx@gmail.com';
  static const String? icpOrLegalNotice = null;

  static const List<ReleaseNoteItem> changelog = [
    ReleaseNoteItem(
      version: 'v0.3.4 (8)',
      date: '2026-12',
      summaryKey: 'changelogV034',
    ),
    ReleaseNoteItem(
      version: 'v0.3.0 (3)',
      date: '2026-12',
      summaryKey: 'changelogV030',
    ),
    ReleaseNoteItem(
      version: 'v0.2.0 (2)',
      date: '2026-12',
      summaryKey: 'changelogV020',
    ),
    ReleaseNoteItem(
      version: 'v0.1.0 (1)',
      date: '2026-12',
      summaryKey: 'changelogV010',
    ),
  ];

  static bool get hasReleaseSlots =>
      (homepageUrl != null && homepageUrl!.isNotEmpty) ||
      supportEmail.isNotEmpty ||
      (icpOrLegalNotice != null && icpOrLegalNotice!.isNotEmpty);
}
