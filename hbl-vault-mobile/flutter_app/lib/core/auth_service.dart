// lib/core/auth_service.dart
// Auth-specific API calls (login/logout/refresh) that hit AUTH_BASE, not API_BASE.

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';
import 'api_client.dart' show authBase, activeBaseUrl, ApiError, mapError;
import 'constants.dart';

const _uuid = Uuid();

Future<Map<String, dynamic>> authLogin(
    String email, String password, String deviceId) async {
  http.Response resp;
  try {
    resp = await http
        .post(
          Uri.parse('$authBase/login'),
          headers: {
            'Content-Type': 'application/json',
            'Idempotency-Key': _uuid.v4(),
          },
          body: jsonEncode({
            'email': email,
            'password': password,
            'device_id': deviceId,
          }),
        )
        .timeout(const Duration(seconds: AppConstants.timeoutSeconds));
  } on TimeoutException {
    throw ApiError(
        'Connection timed out — server unreachable at:\n$activeBaseUrl\n\n'
        'Ensure the backend server is running and your phone is connected to the same Wi-Fi.',
        'TIMEOUT',
        0);
  } catch (e) {
    if (e is ApiError) rethrow;
    throw ApiError(
        'Cannot connect to backend server:\n$activeBaseUrl\n\n'
        'Check Wi-Fi connection and verify server IP in settings.',
        'NETWORK',
        0);
  }

  Map<String, dynamic> data = {};
  if (resp.body.isNotEmpty) {
    try {
      data = jsonDecode(resp.body) as Map<String, dynamic>;
    } catch (_) {}
  }

  if (resp.statusCode != 200) {
    final code = data['code'] as String? ?? '';
    throw ApiError(
        mapError(resp.statusCode, code, data['message'] as String?),
        code,
        resp.statusCode);
  }
  return data;
}

Future<void> authLogout(String refreshToken) async {
  try {
    await http
        .post(
          Uri.parse('$authBase/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Idempotency-Key': _uuid.v4(),
          },
          body: jsonEncode({'refreshToken': refreshToken}),
        )
        .timeout(const Duration(seconds: AppConstants.timeoutSeconds));
  } catch (_) {
    // Best-effort logout; ignore network failures during logout
  }
}
