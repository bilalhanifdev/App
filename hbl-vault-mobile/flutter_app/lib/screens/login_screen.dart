// lib/screens/login_screen.dart

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import '../core/api_client.dart' show activeBaseUrl, setBaseUrl, initBaseUrl;
import '../core/auth_provider.dart';
import '../core/auth_service.dart';
import '../core/token_store.dart';
import 'package:uuid/uuid.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    initBaseUrl().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _fillCredentials(String email, String pass) {
    setState(() {
      _emailCtrl.text = email;
      _passCtrl.text = pass;
      _error = null;
    });
  }

  Future<void> _showServerDialog() async {
    final ctrl = TextEditingController(text: activeBaseUrl);
    String? pingResult;
    bool pinging = false;
    bool? pingOk;

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) => AlertDialog(
          backgroundColor: const Color(0xFF162033),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Backend Server Settings',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.bold)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Set the backend URL (e.g. http://<server Wi-Fi IP>:5000):',
                  style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 13),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ctrl,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                  decoration: InputDecoration(
                    labelText: 'Server URL',
                    labelStyle: const TextStyle(color: Color(0xFF6B7FA3)),
                    filled: true,
                    fillColor: const Color(0xFF0E1A2E),
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8)),
                  ),
                ),
                const SizedBox(height: 12),
                if (pingResult != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (pingOk == true ? Colors.green : Colors.red)
                          .withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: (pingOk == true ? Colors.green : Colors.red)
                            .withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      pingResult!,
                      style: TextStyle(
                        color: pingOk == true
                            ? Colors.greenAccent
                            : Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF009B3A),
                      side: const BorderSide(color: Color(0xFF009B3A)),
                    ),
                    icon: pinging
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(Icons.network_check, size: 16),
                    label: const Text('Test Connection (/health)'),
                    onPressed: pinging
                        ? null
                        : () async {
                            setDlgState(() {
                              pinging = true;
                              pingResult = null;
                            });
                            try {
                              final target = ctrl.text
                                  .trim()
                                  .replaceAll(RegExp(r'/$'), '');
                              final res = await http
                                  .get(Uri.parse('$target/health'))
                                  .timeout(const Duration(seconds: 4));
                              if (res.statusCode == 200) {
                                setDlgState(() {
                                  pinging = false;
                                  pingOk = true;
                                  pingResult =
                                      'Connected! Server is reachable and healthy (HTTP 200).';
                                });
                              } else {
                                setDlgState(() {
                                  pinging = false;
                                  pingOk = false;
                                  pingResult =
                                      'Server responded with HTTP ${res.statusCode}.';
                                });
                              }
                            } catch (err) {
                              setDlgState(() {
                                pinging = false;
                                pingOk = false;
                                pingResult =
                                    'Unreachable: $err\nCheck Wi-Fi and IP address.';
                              });
                            }
                          },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel',
                  style: TextStyle(color: Color(0xFF6B7FA3))),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF009B3A)),
              onPressed: () async {
                final newUrl = ctrl.text.trim();
                if (newUrl.isNotEmpty) {
                  try {
                    await setBaseUrl(newUrl);
                  } on FormatException catch (error) {
                    setDlgState(() {
                      pingOk = false;
                      pingResult = error.message;
                    });
                    return;
                  }
                  if (!mounted || !ctx.mounted) return;
                  setState(() {});
                }
                Navigator.pop(ctx);
              },
              child: const Text('Save & Apply',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final email = _emailCtrl.text.trim();
    final password = _passCtrl.text;
    if (email.isEmpty || password.isEmpty) {
      setState(() => _error = 'Please enter email and password.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await initBaseUrl();
      String? deviceId = await TokenStore.getDeviceId();
      deviceId ??= const Uuid().v4();
      await TokenStore.storeDeviceId(deviceId);

      final data = await authLogin(email, password, deviceId);
      if (!mounted) return;

      // ── Role guard: this app is ONLY for Retrieval Officers ──────────────
      final userMap = data['user'] as Map<String, dynamic>?;
      final role = userMap?['role'] as String? ?? '';
      if (role != 'retrieval_staff') {
        setState(() {
          _loading = false;
          _error = 'Access denied. This app is only for Retrieval Officers.\n'
              'Please use the web portal for Head CA-CAD and Intake roles.';
        });
        return;
      }
      // ─────────────────────────────────────────────────────────────────────

      await context.read<AuthProvider>().handleLoginSuccess(data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 30),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // HBL Logo
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: const Color(0xFF009B3A),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Center(
                    child: Text('HBL',
                        style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 22)),
                  ),
                ),
                const SizedBox(height: 18),
                const Text('HBL Vault',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 26,
                        fontWeight: FontWeight.bold)),
                const Text('CA-CAD Mobile',
                    style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 14)),
                const SizedBox(height: 14),

                // Server Status & Config Chip
                InkWell(
                  onTap: _showServerDialog,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF162033),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF2A3A5C)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.wifi,
                            size: 14, color: Color(0xFF009B3A)),
                        const SizedBox(width: 6),
                        Text(
                          activeBaseUrl,
                          style: const TextStyle(
                              color: Color(0xFF6B7FA3), fontSize: 12),
                        ),
                        const SizedBox(width: 6),
                        const Icon(Icons.edit,
                            size: 12, color: Color(0xFF6B7FA3)),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 32),

                // Quick Demo Accounts
                // Quick select — only Retrieval Officer (app is restricted to this role)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Quick Select (Retrieval Officer):',
                        style:
                            TextStyle(color: Color(0xFF6B7FA3), fontSize: 12)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          backgroundColor: const Color(0xFF162033),
                          side: const BorderSide(color: Color(0xFF009B3A)),
                          label: const Text('Retrieval Officer (Bilal)',
                              style: TextStyle(
                                  color: Color(0xFF009B3A), fontSize: 11)),
                          onPressed: () => _fillCredentials(
                              'retrieval@hbl.com', 'Password123!'),
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Email
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  style: const TextStyle(color: Colors.white),
                  decoration: _inputDec('Email', Icons.email_outlined),
                  onSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 14),

                // Password
                TextField(
                  controller: _passCtrl,
                  obscureText: _obscure,
                  style: const TextStyle(color: Colors.white),
                  decoration:
                      _inputDec('Password', Icons.lock_outline).copyWith(
                    suffixIcon: IconButton(
                      icon: Icon(
                          _obscure ? Icons.visibility_off : Icons.visibility,
                          color: const Color(0xFF6B7FA3)),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                  onSubmitted: (_) => _submit(),
                ),

                if (_error != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: Colors.red.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                            color: Colors.red.withValues(alpha: 0.4))),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.error_outline,
                            color: Colors.red, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                            child: Text(_error!,
                                style: const TextStyle(
                                    color: Colors.red, fontSize: 13))),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 22),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _loading ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF009B3A),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _loading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white))
                        : const Text('Sign In',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white)),
                  ),
                ),
                const SizedBox(height: 14),

                // Connection Check Button (visible in all builds)
                TextButton.icon(
                  icon: const Icon(Icons.settings_ethernet,
                      size: 15, color: Color(0xFF6B7FA3)),
                  onPressed: () =>
                      Navigator.pushNamed(context, '/connection-check'),
                  label: const Text('Check Connection / Server Status',
                      style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 12)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDec(String label, IconData icon) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: Color(0xFF6B7FA3)),
        prefixIcon: Icon(icon, color: const Color(0xFF6B7FA3)),
        filled: true,
        fillColor: const Color(0xFF162033),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF2A3A5C)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF2A3A5C)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF009B3A), width: 2),
        ),
      );
}
