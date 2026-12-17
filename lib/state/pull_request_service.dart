import 'dart:convert';

import 'package:http/http.dart' as http;

class PullRequestSummary {
  final int number;
  final String title;
  final String state; // 'open' | 'draft' | 'merged' | 'closed'
  final String htmlUrl;
  final String headSha;
  final int passedChecks;
  final int totalChecks;
  final List<String> failingChecks;

  const PullRequestSummary({
    required this.number,
    required this.title,
    required this.state,
    required this.htmlUrl,
    required this.headSha,
    this.passedChecks = 0,
    this.totalChecks = 0,
    this.failingChecks = const [],
  });
}

/// Fetches GitHub Pull Request and CI check-run status for a workspace branch.
class PullRequestService {
  final http.Client _http;

  PullRequestService({http.Client? client}) : _http = client ?? http.Client();

  Future<PullRequestSummary?> lookup({
    required String owner,
    required String repo,
    required String branch,
    String? token,
  }) async {
    final headers = <String, String>{
      'Accept': 'application/vnd.github+json',
      if (token != null && token.trim().isNotEmpty)
        'Authorization': 'Bearer ${token.trim()}',
    };
    final prUri = Uri.parse(
      'https://api.github.com/repos/$owner/$repo/pulls?head=$owner:$branch&state=all&per_page=1',
    );
    final prResp = await _http
        .get(prUri, headers: headers)
        .timeout(const Duration(seconds: 12));
    if (prResp.statusCode != 200) return null;
    final prList = jsonDecode(prResp.body);
    if (prList is! List || prList.isEmpty) return null;
    final pr = prList.first as Map<String, dynamic>;
    final numVal = (pr['number'] as num?)?.toInt() ?? 0;
    final title = pr['title']?.toString() ?? '';
    final url = pr['html_url']?.toString() ?? '';
    final mergedAt = pr['merged_at'];
    final isDraft = pr['draft'] == true;
    final rawState = pr['state']?.toString() ?? 'open';
    final state = mergedAt != null
        ? 'merged'
        : isDraft
        ? 'draft'
        : rawState;
    final headSha =
        (pr['head'] is Map ? (pr['head'] as Map)['sha']?.toString() : null) ??
        '';

    var passed = 0;
    var total = 0;
    final failing = <String>[];
    if (headSha.isNotEmpty) {
      final checksUri = Uri.parse(
        'https://api.github.com/repos/$owner/$repo/commits/$headSha/check-runs?per_page=50',
      );
      try {
        final chkResp = await _http
            .get(checksUri, headers: headers)
            .timeout(const Duration(seconds: 10));
        if (chkResp.statusCode == 200) {
          final parsed = parseCheckRunsJson(chkResp.body);
          passed = parsed.passed;
          total = parsed.total;
          failing.addAll(parsed.failing);
        }
      } catch (_) {}
    }

    return PullRequestSummary(
      number: numVal,
      title: title,
      state: state,
      htmlUrl: url,
      headSha: headSha,
      passedChecks: passed,
      totalChecks: total,
      failingChecks: failing,
    );
  }

  static ({int passed, int total, List<String> failing}) parseCheckRunsJson(
    String raw,
  ) {
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final runs = (decoded['check_runs'] as List? ?? const [])
          .whereType<Map<String, dynamic>>();
      var passed = 0;
      var total = 0;
      final failing = <String>[];
      for (final run in runs) {
        total++;
        final conclusion = run['conclusion']?.toString() ?? '';
        if (conclusion == 'success' || conclusion == 'skipped') {
          passed++;
        } else if (conclusion == 'failure' ||
            conclusion == 'timed_out' ||
            conclusion == 'cancelled') {
          failing.add(run['name']?.toString() ?? 'check');
        }
      }
      return (passed: passed, total: total, failing: failing);
    } catch (_) {
      return (passed: 0, total: 0, failing: const []);
    }
  }

  void dispose() => _http.close();
}
