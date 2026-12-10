// lib/core/auth_provider.dart (FINAL VERSION)
// Manages global auth state: login, logout, inactivity lock.

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'constants.dart';
import 'token_store.dart';
import 'api_client.dart';
import 'auth_service.dart';

class AppUser {
  final int id;
  final String email;
  final String name;
  final String role;
  final String roleLabel;
  final String branchName;
  final String status;

  AppUser({
    required this.id,
    required this.email,
    required this.name,
    required this.role,
    required this.roleLabel,
    required this.branchName,
    required this.status,
  });

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: ((j['id'] ?? j['employee_id']) as num?)?.toInt() ?? 0,
        email: j['email'] as String? ?? '',
        name: j['name'] as String? ?? '',
        role: j['role'] as String? ?? '',
        roleLabel: j['roleLabel'] as String? ?? '',
        branchName: j['branch_name'] as String? ?? '',
        status: j['status'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'id': id, 'email': email, 'name': name, 'role': role,
        'roleLabel': roleLabel, 'branch_name': branchName, 'status': status,
      };

  bool get isHead => role == AppConstants.roleHead;
}

class AuthProvider extends ChangeNotifier {
  AppUser? _user;
  bool _loading = true;
  String? _lockReason;
  Timer? _inactivityTimer;

  AppUser? get user => _user;
  bool get loading => _loading;
  String? get lockReason => _lockReason;
  bool get isLoggedIn => _user != null && _lockReason == null;
  bool get isLocked => _lockReason != null;

  AuthProvider() {
    _init();
    setForceLogoutCallback(_forceLogout);
  }

  Future<void> _init() async {
    try {
      final userJson = await TokenStore.getUser();
      if (userJson != null) {
        _user = AppUser.fromJson(jsonDecode(userJson) as Map<String, dynamic>);
        _resetInactivityTimer();
      }
    } catch (_) {}
    _loading = false;
    notifyListeners();
  }

  void _forceLogout(String reason) {
    _user = null;
    _lockReason = reason;
    _inactivityTimer?.cancel();
    notifyListeners();
  }

  void resetInactivity() => _resetInactivityTimer();

  void _resetInactivityTimer() {
    _inactivityTimer?.cancel();
    if (_user == null) return;
    _inactivityTimer = Timer(
      const Duration(milliseconds: AppConstants.inactivityTimeoutMs),
      () => _forceLogout('Inactivity timeout — please log in again.'),
    );
  }

  /// Called after a successful login response from the backend.
  Future<void> handleLoginSuccess(Map<String, dynamic> data) async {
    await TokenStore.storeTokens(
        data['accessToken'] as String, data['refreshToken'] as String);
    final user = AppUser.fromJson(data['user'] as Map<String, dynamic>);
    await TokenStore.storeUser(jsonEncode(user.toJson()));
    _user = user;
    _lockReason = null;
    _resetInactivityTimer();
    notifyListeners();
  }

  Future<void> logout() async {
    try {
      final refreshToken = await TokenStore.getRefreshToken();
      if (refreshToken != null) await authLogout(refreshToken);
    } catch (_) {}
    _inactivityTimer?.cancel();
    await TokenStore.clearAll();
    _user = null;
    _lockReason = null;
    notifyListeners();
  }

  /// Called when user acknowledges the lock screen and wants to re-login.
  void clearLock() {
    _lockReason = null;
    _user = null;
    TokenStore.clearAll();
    notifyListeners();
  }
}
