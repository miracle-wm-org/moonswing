// GitLab's REST API (v4): the transport every Moonswing reader of GitLab goes
// through — the token header, the timeout, one place a status code becomes a
// message — and the one request the account itself makes, who a token belongs
// to. What Moonlab reads with it (merge requests, issues, to-dos) is
// `package:moonlab/code/code_gitlab.dart`.
//
// Any GitLab, not only gitlab.com: the host is part of the account, because a
// great deal of GitLab is self-managed and the API is the same on all of it.
//
// The sign-in is a **personal access token**, not an OAuth flow. GitLab's
// device flow needs an OAuth application registered on *each* instance, which
// a shell that does not know the user's instance cannot ship — while a token is
// something every instance issues the same way, from a page the card links to
// with the name and scope already filled in. `read_api` is the scope asked for:
// everything Moonlab reads but its two to-do writes, which need `api` and say
// so when refused rather than signing the account out.
//
// Flutter-free and behind an interface, for `github_api.dart`'s reasons: the
// stores read through it and their tests never open a socket, and every parse
// is a pure function over decoded JSON.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// The instance a new account is on unless the user names another.
const String kGitlabDefaultHost = 'gitlab.com';

/// What the token page is asked to tick: read access to the API, nothing more.
const String kGitlabTokenScopes = 'read_api';

/// Thrown when a request fails in a way the user should be told about.
class GitlabException implements Exception {
  const GitlabException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The token is gone: revoked, expired — personal access tokens do — or never
/// valid. The account signs out on it, with the reason.
class GitlabAuthException extends GitlabException {
  const GitlabAuthException([
    super.message = 'GitLab rejected the saved token',
  ]);
}

/// Who a token belongs to.
class GitlabUser {
  const GitlabUser({
    required this.id,
    required this.username,
    this.name = '',
    this.webUrl = '',
  });

  final int id;
  final String username;
  final String name;
  final String webUrl;
}

/// The instance [raw] names, as the base every request is made against —
/// `https://host[:port]` with no path — or null when it names none.
///
/// Forgiving the way an address bar is: `gitlab.com`, `https://gitlab.com/`,
/// and a URL copied from a project page (`https://git.example.org/group/x`) all
/// name an instance. `http://` is kept when written, for an instance on a
/// network the user trusts, and the card warns about it.
Uri? gitlabInstanceUri(String raw) {
  var text = raw.trim();
  if (text.isEmpty) return null;
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'https' && uri.scheme != 'http') return null;
  // A host with no dot is not a typo of "gitlab.com" this can rescue — but
  // `localhost` is a real instance on a development machine.
  if (!uri.host.contains('.') && uri.host != 'localhost') return null;
  return Uri(
    scheme: uri.scheme,
    host: uri.host.toLowerCase(),
    port: uri.hasPort ? uri.port : null,
  );
}

/// Whether [raw] names an instance over plain http.
bool gitlabIsInsecure(String raw) => gitlabInstanceUri(raw)?.scheme == 'http';

/// The page that makes a token, with its name and scope filled in — GitLab
/// reads both off the query string.
Uri gitlabTokenPage(Uri instance) => instance.replace(
  path: '/-/user_settings/personal_access_tokens',
  queryParameters: {'name': 'Moonswing', 'scopes': kGitlabTokenScopes},
);

/// The account's one question for an instance.
abstract class GitlabClient {
  /// The token's owner — the sign-in's one check that the token works.
  Future<GitlabUser> fetchUser({required Uri instance, required String token});
}

/// The REST API at `<instance>/api/v4`: authenticated requests, a timeout, and
/// one place a status code becomes a message. Shared by every GitLab reader,
/// so a 401 reads as the same sign-out wherever it lands.
class GitlabRest {
  const GitlabRest({http.Client? httpClient}) : _client = httpClient;

  final http.Client? _client;

  static const Duration _timeout = Duration(seconds: 20);

  Uri url(Uri instance, String path, [Map<String, String>? query]) =>
      instance.replace(path: '/api/v4$path', queryParameters: query);

  Future<http.Response> send(
    String method,
    Uri url, {
    required String token,
  }) async {
    final request = http.Request(method, url)
      ..headers.addAll({
        'Accept': 'application/json',
        'User-Agent': 'moonswing',
        'PRIVATE-TOKEN': token,
      });
    try {
      final client = _client;
      final streamed =
          await (client == null ? request.send() : client.send(request))
              .timeout(_timeout);
      return await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw GitlabException('${url.host} did not answer');
    } catch (_) {
      throw GitlabException('Could not reach ${url.host}');
    }
  }

  /// The one place a status code becomes a message. [write] is a request that
  /// needs the `api` scope, whose refusal is said as that rather than as a
  /// refused token.
  Never fail(Uri url, http.Response response, {bool write = false}) {
    final code = response.statusCode;
    if (code == 401) {
      throw const GitlabAuthException(
        'GitLab rejected the saved token — it may have expired',
      );
    }
    if (code == 403 && write) {
      throw const GitlabException(
        'Marking to-dos done needs a token with the api scope',
      );
    }
    if (code == 403) throw const GitlabException('GitLab refused the request');
    if (code == 429) throw const GitlabException('GitLab rate limit reached');
    throw GitlabException('${url.host} answered $code');
  }

  /// GET [path], decoded.
  Future<Object?> get(
    Uri instance,
    String token,
    String path, [
    Map<String, String>? query,
  ]) async {
    final url = this.url(instance, path, query);
    final response = await send('GET', url, token: token);
    if (response.statusCode != 200) fail(url, response);
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw GitlabException('${url.host} sent an answer that would not parse');
    }
  }
}

/// [GitlabClient] over the network.
class HttpGitlabClient implements GitlabClient {
  const HttpGitlabClient({GitlabRest rest = const GitlabRest()}) : _rest = rest;

  final GitlabRest _rest;

  @override
  Future<GitlabUser> fetchUser({
    required Uri instance,
    required String token,
  }) async {
    final user = parseGitlabUser(await _rest.get(instance, token, '/user'));
    if (user == null) {
      throw const GitlabException('That does not look like a GitLab instance');
    }
    return user;
  }
}

/// `/user`, or null when the answer is not a user — which is what a host
/// that is not GitLab at all sends back.
GitlabUser? parseGitlabUser(Object? json) {
  if (json is! Map<String, dynamic>) return null;
  final id = json['id'];
  final username = _string(json['username']);
  if (id is! int || username.isEmpty) return null;
  return GitlabUser(
    id: id,
    username: username,
    name: _string(json['name']),
    webUrl: _string(json['web_url']),
  );
}

String _string(Object? value) => value is String ? value.trim() : '';
