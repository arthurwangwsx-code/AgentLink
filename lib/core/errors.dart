class LinkIssue implements Exception {
  final String stage;
  final String? observed;
  const LinkIssue(this.stage, [this.observed]);

  @override
  String toString() => observed == null
      ? 'LinkIssue($stage)'
      : 'LinkIssue($stage, $observed)';
}
