// The Code tab's GitLab read: the merge requests waiting on the user's review,
// their own open ones, the issues assigned to them, what they merged lately,
// and the to-do list — GitLab's inbox — with the two writes that mark to-dos
// done.
//
// The counterpart of `code_github.dart`. The account — the instance, the
// token, a rejected token's sign-out — is `GitlabAccountStore`'s
// (`package:moonswing_accounts`), shared by every Moonswing app; this is handed
// an instance and a token and nothing else, and makes its requests through the
// same `GitlabRest` transport, so a 401 here is the same sign-out as anywhere.
// Flutter-free behind an interface, and every parse is a pure function over
// decoded JSON in which one malformed row costs that row.

import 'package:moonswing_accounts/gitlab_api.dart';

import 'package:moonlab/code/code_model.dart';

/// What the Code tab asks GitLab for.
abstract class CodeGitlabClient {
  /// Everything the Code tab shows from this instance, as [username].
  Future<CodeSnapshot> fetchDashboard({
    required Uri instance,
    required String token,
    required String username,
    required DateTime since,
  });

  /// Marks one to-do done.
  Future<void> markTodoDone({
    required Uri instance,
    required String token,
    required String id,
  });

  /// Marks every pending to-do done.
  Future<void> markAllTodosDone({required Uri instance, required String token});
}

/// [CodeGitlabClient] over the network.
class HttpCodeGitlabClient implements CodeGitlabClient {
  const HttpCodeGitlabClient({GitlabRest rest = const GitlabRest()})
    : _rest = rest;

  final GitlabRest _rest;

  @override
  Future<CodeSnapshot> fetchDashboard({
    required Uri instance,
    required String token,
    required String username,
    required DateTime since,
  }) async {
    const page = {'per_page': '30', 'order_by': 'updated_at'};
    final results = await Future.wait([
      _rest.get(instance, token, '/merge_requests', {
        ...page,
        'scope': 'all',
        'state': 'opened',
        'reviewer_username': username,
      }),
      _rest.get(instance, token, '/merge_requests', {
        ...page,
        'scope': 'created_by_me',
        'state': 'opened',
      }),
      _rest.get(instance, token, '/issues', {
        ...page,
        'scope': 'assigned_to_me',
        'state': 'opened',
      }),
      _rest.get(instance, token, '/merge_requests', {
        ...page,
        'scope': 'created_by_me',
        'state': 'merged',
        'updated_after': since.toUtc().toIso8601String(),
      }),
      _rest.get(instance, token, '/todos', {
        'state': 'pending',
        'per_page': '50',
      }),
    ]);
    return CodeSnapshot(
      reviews: parseGitlabMergeRequests(results[0]),
      authored: parseGitlabMergeRequests(results[1]),
      assigned: parseGitlabIssues(results[2]),
      merged: [
        // `updated_after` is the closest the endpoint has to "merged after";
        // a change merged long ago and commented on since is not shipped now.
        for (final mr in parseGitlabMergeRequests(results[3]))
          if (mr.mergedAt == null || !mr.mergedAt!.isBefore(since)) mr,
      ],
      inbox: parseGitlabTodos(results[4]),
    );
  }

  @override
  Future<void> markTodoDone({
    required Uri instance,
    required String token,
    required String id,
  }) async {
    final url = _rest.url(instance, '/todos/$id/mark_as_done');
    final response = await _rest.send('POST', url, token: token);
    final code = response.statusCode;
    // 404 is a to-do already gone, which is the state asked for.
    if (code == 404 || (code >= 200 && code < 300)) return;
    _rest.fail(url, response, write: true);
  }

  @override
  Future<void> markAllTodosDone({
    required Uri instance,
    required String token,
  }) async {
    final url = _rest.url(instance, '/todos/mark_as_done');
    final response = await _rest.send('POST', url, token: token);
    final code = response.statusCode;
    if (code >= 200 && code < 300) return;
    _rest.fail(url, response, write: true);
  }
}

/// A merge request list.
List<CodeItem> parseGitlabMergeRequests(Object? json) => [
  if (json is List)
    for (final row in json)
      if (row is Map<String, dynamic>) ?parseGitlabMergeRequest(row),
];

/// An issue list.
List<CodeItem> parseGitlabIssues(Object? json) => [
  if (json is List)
    for (final row in json)
      if (row is Map<String, dynamic>) ?parseGitlabIssue(row),
];

/// The to-do list.
List<CodeNotice> parseGitlabTodos(Object? json) => [
  if (json is List)
    for (final row in json)
      if (row is Map<String, dynamic>) ?parseGitlabTodo(row),
];

/// One merge request, or null without an id or a page to open.
///
/// GitLab says what stands between a merge request and the merge button in one
/// field, `detailed_merge_status`; it is read into the same checks/review/
/// conflicts triple a GitHub pull request is, so the row draws both alike. An
/// instance older than that field (15.6) falls back on `merge_status` and
/// `has_conflicts`, which say less.
CodeItem? parseGitlabMergeRequest(Map<String, dynamic> json) {
  final id = json['id'];
  final url = _string(json['web_url']);
  if (id is! int || url.isEmpty) return null;
  final status = _string(json['detailed_merge_status']);
  final draft =
      json['draft'] == true ||
      json['work_in_progress'] == true ||
      status == 'draft_status';
  final reference = _reference(json, '!');
  return CodeItem(
    provider: CodeProvider.gitlab,
    kind: CodeItemKind.pullRequest,
    id: 'gitlab-mr-$id',
    title: _string(json['title']),
    repository: reference.$1,
    reference: reference.$2,
    url: url,
    author: _author(json),
    createdAt: _date(json['created_at']),
    updatedAt: _date(json['updated_at']),
    mergedAt: _date(json['merged_at']),
    draft: draft,
    checks: switch (status) {
      'ci_must_pass' => CodeChecks.failing,
      'ci_still_running' => CodeChecks.pending,
      'mergeable' => CodeChecks.passing,
      _ => CodeChecks.none,
    },
    review: switch (status) {
      'not_approved' => CodeReview.required,
      'requested_changes' => CodeReview.changesRequested,
      'mergeable' => CodeReview.approved,
      _ => CodeReview.none,
    },
    conflicts:
        json['has_conflicts'] == true ||
        status == 'conflict' ||
        status == 'need_rebase',
    comments: _int(json['user_notes_count']),
  );
}

/// One issue, or null without an id or a page to open.
CodeItem? parseGitlabIssue(Map<String, dynamic> json) {
  final id = json['id'];
  final url = _string(json['web_url']);
  if (id is! int || url.isEmpty) return null;
  final reference = _reference(json, '#');
  return CodeItem(
    provider: CodeProvider.gitlab,
    kind: CodeItemKind.issue,
    id: 'gitlab-issue-$id',
    title: _string(json['title']),
    repository: reference.$1,
    reference: reference.$2,
    url: url,
    author: _author(json),
    createdAt: _date(json['created_at']),
    updatedAt: _date(json['updated_at']),
    comments: _int(json['user_notes_count']),
  );
}

/// One to-do, or null without an id.
CodeNotice? parseGitlabTodo(Map<String, dynamic> json) {
  final id = json['id'];
  if (id is! int) return null;
  final target = json['target'];
  final targetMap = target is Map<String, dynamic> ? target : const {};
  final project = json['project'];
  final author = json['author'];
  final targetUrl = _string(json['target_url']);
  return CodeNotice(
    provider: CodeProvider.gitlab,
    id: '$id',
    title: _string(targetMap['title']).isNotEmpty
        ? _string(targetMap['title'])
        : _string(json['body']),
    repository: project is Map ? _string(project['path_with_namespace']) : '',
    subject: switch (_string(json['target_type'])) {
      'MergeRequest' => CodeNoticeSubject.pullRequest,
      'Issue' || 'WorkItem' => CodeNoticeSubject.issue,
      'Commit' => CodeNoticeSubject.commit,
      'DiscussionNote' || 'Note' => CodeNoticeSubject.discussion,
      _ => CodeNoticeSubject.other,
    },
    reason: gitlabTodoReason(_string(json['action_name'])),
    url: targetUrl.isNotEmpty ? targetUrl : _string(targetMap['web_url']),
    // A pending to-do is GitLab's unread; the list asks for pending only.
    unread: _string(json['state']) != 'done',
    updatedAt: _date(json['updated_at']) ?? _date(json['created_at']),
    author: author is Map ? _string(author['username']) : '',
  );
}

/// Why a to-do arrived, in the words the GitHub inbox uses for the same
/// thing, so one inbox reads as one.
String gitlabTodoReason(String action) => switch (action) {
  'assigned' => 'Assigned to you',
  'mentioned' => 'Mentioned you',
  'directly_addressed' => 'Mentioned you',
  'build_failed' => 'Pipeline failed',
  'marked' => 'Added to your to-dos',
  'approval_required' => 'Approval requested',
  'unmergeable' => 'Can no longer merge',
  'review_requested' => 'Review requested',
  'review_submitted' => 'Review submitted',
  'member_access_requested' => 'Access requested',
  'merge_train_removed' => 'Removed from merge train',
  '' => '',
  _ => _unsnake(action),
};

/// `group/project` and `!12` out of `references.full` (`group/project!12`), or
/// the bare `iid` when an instance sends no references.
(String, String) _reference(Map<String, dynamic> json, String sigil) {
  final refs = json['references'];
  final full = refs is Map ? _string(refs['full']) : '';
  final at = full.lastIndexOf(sigil);
  if (at > 0) return (full.substring(0, at), full.substring(at));
  final iid = json['iid'];
  return ('', iid is int ? '$sigil$iid' : '');
}

String _author(Map<String, dynamic> json) {
  final author = json['author'];
  return author is Map ? _string(author['username']) : '';
}

String _unsnake(String raw) {
  final words = raw.split('_').where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return raw;
  final first = words.first;
  return [
    first[0].toUpperCase() + first.substring(1),
    ...words.skip(1),
  ].join(' ');
}

String _string(Object? value) => value is String ? value.trim() : '';

int _int(Object? value) => value is int ? value : 0;

DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value)?.toLocal() : null;
