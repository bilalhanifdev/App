// lib/core/api_client.dart
// Single HTTP client for all backend communication.
// - Reads base URL from API_BASE_URL (passed via --dart-define)
// - Adds Bearer token to every request
// - Handles 401 TOKEN_EXPIRED with single-flight refresh
// - Forces logout on SESSION_REVOKED / ACCESS_BLOCKED
// - Maps errors to user-facing messages
// - Adds Idempotency-Key to all write requests

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'constants.dart';
import 'token_store.dart';

// Injected at build time via --dart-define=API_BASE_URL=http://10.70.134.90:5000
const String _rawBase = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'http://10.70.134.90:5000',
);

const String _defaultBaseUrl = 'http://10.70.134.90:5000';
String _activeBaseUrl = _defaultBaseUrl;

String get activeBaseUrl => _activeBaseUrl;
String get apiBase =>
    '${_activeBaseUrl.replaceAll(RegExp(r'/$'), '')}${AppConstants.mobileBasePath}';
String get authBase =>
    '${_activeBaseUrl.replaceAll(RegExp(r'/$'), '')}${AppConstants.authBasePath}';

String normalizeServerBaseUrl(String value) {
  var candidate = value.trim();
  if (candidate.isEmpty) {
    throw const FormatException('Enter a backend server URL.');
  }

  if (!RegExp(r'^https?://', caseSensitive: false).hasMatch(candidate)) {
    candidate = 'http://$candidate';
  }

  // Correct the common LAN address typo where the port was separated by a dot.
  final malformedPort = RegExp(
    r'^https?://((?:\d{1,3}\.){3}\d{1,3})\.(5000)/?$',
    caseSensitive: false,
  ).firstMatch(candidate);
  if (malformedPort != null) {
    candidate = 'http://${malformedPort.group(1)}:${malformedPort.group(2)}';
  }

  final uri = Uri.tryParse(candidate);
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException(
      'Enter a server origin such as http://192.168.1.10:5000.',
    );
  }

  final hostOctets = uri.host.split('.').map(int.tryParse).toList();
  final isPrivateIpv4 = hostOctets.length == 4 &&
      hostOctets
          .every((octet) => octet != null && octet >= 0 && octet <= 255) &&
      (hostOctets[0] == 10 ||
          (hostOctets[0] == 172 &&
              hostOctets[1]! >= 16 &&
              hostOctets[1]! <= 31) ||
          (hostOctets[0] == 192 && hostOctets[1] == 168));
  final scheme =
      uri.scheme.toLowerCase() == 'https' && isPrivateIpv4 && uri.port == 5000
          ? 'http'
          : uri.scheme.toLowerCase();

  return uri.replace(scheme: scheme, path: '').toString();
}

String resolveServerBaseUrl(String value) {
  return normalizeServerBaseUrl(value);
}

Future<void> setBaseUrl(String url) async {
  _activeBaseUrl = resolveServerBaseUrl(url);
  await TokenStore.storeServerUrl(_activeBaseUrl);
}

Future<void> initBaseUrl() async {
  final saved = await TokenStore.getServerUrl();
  final configured = _rawBase.trim().isNotEmpty ? _rawBase : _defaultBaseUrl;
  final candidate =
      saved != null && saved.trim().isNotEmpty ? saved : configured;
  _activeBaseUrl = resolveServerBaseUrl(candidate);
  if (saved != _activeBaseUrl) {
    await TokenStore.storeServerUrl(_activeBaseUrl);
  }
}

// Force-logout callback set by AuthProvider
typedef ForceLogoutCallback = void Function(String reason);
ForceLogoutCallback? _onForceLogout;

void setForceLogoutCallback(ForceLogoutCallback fn) {
  _onForceLogout = fn;
}

void _triggerForceLogout(String reason) {
  TokenStore.clearAll();
  _onForceLogout?.call(reason);
}

// Single-flight refresh lock
Future<bool>? _refreshFuture;

Future<bool> _doRefresh() async {
  _refreshFuture ??= _performRefresh().whenComplete(() {
    _refreshFuture = null;
  });
  return _refreshFuture!;
}

Future<bool> _performRefresh() async {
  final refreshToken = await TokenStore.getRefreshToken();
  if (refreshToken == null) {
    _triggerForceLogout('No refresh token');
    return false;
  }
  try {
    final resp = await http
        .post(
          Uri.parse('$authBase/refresh'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'refreshToken': refreshToken}),
        )
        .timeout(const Duration(seconds: AppConstants.timeoutSeconds));
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    if (resp.statusCode == 200 && data['accessToken'] != null) {
      await TokenStore.storeTokens(
          data['accessToken'] as String, data['refreshToken'] as String);
      return true;
    }
    _triggerForceLogout(data['code'] as String? ?? 'Refresh failed');
    return false;
  } catch (_) {
    return false;
  }
}

class ApiError implements Exception {
  final String message;
  final String code;
  final int status;
  ApiError(this.message, this.code, this.status);
  @override
  String toString() => message;
}

String mapError(int status, String code, String? serverMessage) {
  switch (status) {
    case 0:
      return serverMessage ?? 'Server unreachable — check your connection.';
    case 400:
      return serverMessage ?? 'Invalid request.';
    case 401:
      if (code == AppConstants.tokenExpired) {
        return 'Session expired — refreshing…';
      }
      if (code == AppConstants.sessionRevoked) {
        return 'Session revoked — please log in again.';
      }
      return serverMessage ?? 'Unauthorized — please log in again.';
    case 403:
      if (code == AppConstants.accessBlocked) {
        return 'Access blocked by Head CA-CAD.';
      }
      if (code == 'FORBIDDEN_HEAD_ONLY') {
        return 'This feature is for Head CA-CAD only.';
      }
      if (code == 'FOLDER_HELD_BY_ANOTHER') {
        return serverMessage ?? 'Folder is held by another employee.';
      }
      return serverMessage ?? 'Access denied.';
    case 404:
      return serverMessage ?? 'Not found — barcode or record does not exist.';
    case 409:
      return serverMessage ?? 'Awaiting Vault folders cannot be checked out.';
    case 422:
      return 'Request conflict — please try the action again.';
    case 429:
      return 'Too many requests — please wait a moment.';
    default:
      if (status >= 500) {
        return 'Server error — please try again.';
      }
      return serverMessage ?? 'Unexpected error ($status).';
  }
}

/// Make an authenticated API request.
/// [path] is relative to mobileBasePath, e.g. '/search?q=test'
/// [idempotencyKey] required for write requests
Future<Map<String, dynamic>> apiRequest(
  String path, {
  String method = 'GET',
  Map<String, dynamic>? body,
  String? idempotencyKey,
  bool isRetry = false,
}) async {
  final accessToken = await TokenStore.getAccessToken();
  final headers = <String, String>{
    'Content-Type': 'application/json',
    if (accessToken != null) 'Authorization': 'Bearer $accessToken',
    if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
  };

  final url = Uri.parse('$apiBase$path');
  http.Response resp;
  try {
    final bodyStr = body != null ? jsonEncode(body) : null;
    resp = await _send(method, url, headers, bodyStr)
        .timeout(const Duration(seconds: AppConstants.timeoutSeconds));
  } on TimeoutException {
    throw ApiError('Request timed out — server unreachable.', 'TIMEOUT', 0);
  } catch (e) {
    throw ApiError('Server unreachable — check your connection.', 'NETWORK', 0);
  }

  Map<String, dynamic> data = {};
  final ct = resp.headers['content-type'] ?? '';
  if (ct.contains('application/json') && resp.body.isNotEmpty) {
    data = jsonDecode(resp.body) as Map<String, dynamic>;
  }

  if (resp.statusCode == 401) {
    final code = data['code'] as String? ?? '';
    if (code == AppConstants.tokenExpired && !isRetry) {
      final refreshed = await _doRefresh();
      if (refreshed) {
        return apiRequest(path,
            method: method,
            body: body,
            idempotencyKey: idempotencyKey,
            isRetry: true);
      }
    }
    _triggerForceLogout(code.isEmpty ? 'Unauthorized' : code);
    throw ApiError(mapError(401, code, data['message'] as String?), code, 401);
  }

  if (resp.statusCode == 403) {
    final code = data['code'] as String? ?? '';
    if (code == AppConstants.accessBlocked) {
      _triggerForceLogout('ACCESS_BLOCKED');
    }
    throw ApiError(mapError(403, code, data['message'] as String?), code, 403);
  }

  if (resp.statusCode < 200 || resp.statusCode >= 300) {
    final code = data['code'] as String? ?? '';
    throw ApiError(mapError(resp.statusCode, code, data['message'] as String?),
        code, resp.statusCode);
  }

  return data;
}

Future<http.Response> _send(
    String method, Uri url, Map<String, String> headers, String? body) {
  switch (method.toUpperCase()) {
    case 'POST':
      return http.post(url, headers: headers, body: body);
    case 'PUT':
      return http.put(url, headers: headers, body: body);
    case 'DELETE':
      return http.delete(url, headers: headers, body: body);
    default:
      return http.get(url, headers: headers);
  }
}
