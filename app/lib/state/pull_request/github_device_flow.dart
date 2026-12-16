import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

// GitHub OAuth device clients have a public application ID and no client secret.
const gitHubClientId = String.fromEnvironment('DSH_GITHUB_CLIENT_ID', defaultValue: 'Ov23liTzDLV00cgtMBqG');

class GitHubSignInUnavailable implements Exception {
  const GitHubSignInUnavailable();
}

final githubWebOrigin = Uri.parse('https://github.com');
final githubApiOrigin = Uri.parse('https://api.github.com');
final _token = RegExp(r'^[A-Za-z0-9_]{1,255}$');

class GitHubDeviceCode {
  const GitHubDeviceCode({
    required this.deviceCode,
    required this.userCode,
    required this.verificationUri,
    required this.expiresIn,
    required this.interval,
  });

  /// Whoever holds this and the public client id can collect the token.
  final String deviceCode;
  final String userCode;
  final Uri verificationUri;
  final Duration expiresIn, interval;
  @override
  String toString() => 'GitHubDeviceCode(redacted)';
}

enum GitHubPollStatus { pending, slowDown, expired, denied, token }

class GitHubTokenPoll {
  const GitHubTokenPoll._(this.status, [this.token]);
  final GitHubPollStatus status;

  /// Set only for [GitHubPollStatus.token].
  final String? token;
  @override
  String toString() => 'GitHubTokenPoll(${status.name})';
}

class GitHubDeviceFlow {
  GitHubDeviceFlow(this._client);
  final http.Client _client;

  Future<GitHubDeviceCode> requestCode(String clientId) async {
    final m = await _form('/login/device/code', {'client_id': clientId, 'scope': 'repo'});
    if (const {'incorrect_client_credentials', 'device_flow_disabled'}.contains(m['error'])) {
      throw const GitHubSignInUnavailable();
    }
    final device = m['device_code'], user = m['user_code'], expires = m['expires_in'];
    final interval = m['interval'] ?? 5;
    final verification = m['verification_uri'] is String ? Uri.tryParse(m['verification_uri'] as String) : null;
    if (device is! String ||
        device.isEmpty ||
        device.length > 255 ||
        user is! String ||
        !RegExp(r'^[A-Z0-9-]{1,32}$').hasMatch(user) ||
        verification == null ||
        verification.scheme != 'https' ||
        verification.host != 'github.com' ||
        verification.hasPort ||
        verification.userInfo.isNotEmpty ||
        expires is! int ||
        expires < 1 ||
        interval is! int ||
        interval < 1) {
      throw const FormatException('github_account_unavailable');
    }
    return GitHubDeviceCode(
      deviceCode: device,
      userCode: user,
      verificationUri: verification,
      expiresIn: Duration(seconds: expires),
      interval: Duration(seconds: interval),
    );
  }

  Future<GitHubTokenPoll> pollToken(String clientId, GitHubDeviceCode code) async {
    final m = await _form('/login/oauth/access_token', {
      'client_id': clientId,
      'device_code': code.deviceCode,
      'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
    });
    final status = switch (m['error']) {
      'authorization_pending' => GitHubPollStatus.pending,
      'slow_down' => GitHubPollStatus.slowDown,
      'expired_token' => GitHubPollStatus.expired,
      'access_denied' => GitHubPollStatus.denied,
      null => GitHubPollStatus.token,
      _ => throw const FormatException('github_account_unavailable'),
    };
    if (status != GitHubPollStatus.token) return GitHubTokenPoll._(status);
    final token = m['access_token'];
    if (token is! String || !_token.hasMatch(token)) throw const FormatException('github_account_unavailable');
    return GitHubTokenPoll._(status, token);
  }

  Future<({int id, String login})> user(String token) async {
    final request = http.Request('GET', githubApiOrigin.resolve('/user'))
      ..headers.addAll({
        'authorization': 'Bearer $token',
        'accept': 'application/vnd.github+json',
        'x-github-api-version': '2022-11-28',
      });
    final m = await _send(request);
    final id = m['id'], login = m['login'];
    if (id is! int || id < 1 || login is! String || !RegExp(r'^[A-Za-z0-9-]{1,39}$').hasMatch(login)) {
      throw const FormatException('github_account_unavailable');
    }
    return (id: id, login: login);
  }

  Future<Map<String, Object?>> _form(String path, Map<String, String> fields) => _send(
    http.Request('POST', githubWebOrigin.resolve(path))
      ..headers['accept'] = 'application/json'
      ..bodyFields = fields,
  );

  Future<Map<String, Object?>> _send(http.Request request) async {
    // Never forward device credentials or an Authorization header on redirects.
    request.followRedirects = false;
    const timeout = Duration(seconds: 30);
    final response = await _client.send(request).timeout(timeout);
    if (response.statusCode != 200 && !(request.method == 'POST' && response.statusCode == 400)) {
      await response.stream.listen(null).cancel();
      throw const FormatException('github_account_unavailable');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(timeout)) {
      if (bytes.length + chunk.length > 64 * 1024) throw const FormatException('github_response_too_large');
      bytes.add(chunk);
    }
    return jsonDecode(utf8.decode(bytes.takeBytes())) as Map<String, Object?>;
  }
}
