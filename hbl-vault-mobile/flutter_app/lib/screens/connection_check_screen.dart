// lib/screens/connection_check_screen.dart
// DEV-only screen. Shows API URL, ping status, response time, and exact error.
// Excluded from release builds via dart.vm.product check.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../core/api_client.dart' show apiBase, authBase, activeBaseUrl;

class ConnectionCheckScreen extends StatefulWidget {
  const ConnectionCheckScreen({super.key});
  @override
  State<ConnectionCheckScreen> createState() => _ConnectionCheckScreenState();
}

class _ConnectionCheckScreenState extends State<ConnectionCheckScreen> {
  bool _checking = false;
  int? _statusCode;
  int? _responseMs;
  String? _error;
  bool? _ok;

  Future<void> _check() async {
    setState(() { _checking = true; _ok = null; _error = null; _statusCode = null; _responseMs = null; });
    final sw = Stopwatch()..start();
    try {
      final resp = await http
          .get(Uri.parse('$activeBaseUrl/health'))
          .timeout(const Duration(seconds: 8));
      sw.stop();
      setState(() {
        _statusCode = resp.statusCode;
        _responseMs = sw.elapsedMilliseconds;
        _ok = resp.statusCode < 500;
        _checking = false;
      });
    } on TimeoutException {
      sw.stop();
      setState(() {
        _error = 'Request timed out - server unreachable.';
        _responseMs = sw.elapsedMilliseconds;
        _ok = false;
        _checking = false;
      });
    } catch (e) {
      sw.stop();
      setState(() {
        _error = e.toString();
        _responseMs = sw.elapsedMilliseconds;
        _ok = false;
        _checking = false;
      });
    }
  }

  String _hostPort(String url) {
    try {
      final uri = Uri.parse(url);
      return '${uri.host}:${uri.port}';
    } catch (_) { return url; }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A1628),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Connection Check (DEV)',
            style: TextStyle(color: Colors.white, fontSize: 15)),
      ),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _infoRow('API Host:Port', _hostPort(apiBase)),
          _infoRow('Full API Base', apiBase),
          _infoRow('Auth Base', authBase),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.wifi_find),
              label: const Text('Ping Server'),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF009B3A),
                  padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: _checking ? null : _check,
            ),
          ),
          const SizedBox(height: 24),
          if (_checking)
            const Center(child: CircularProgressIndicator(color: Color(0xFF009B3A)))
          else if (_ok != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: (_ok! ? Colors.green : Colors.red).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: (_ok! ? Colors.green : Colors.red).withValues(alpha: 0.4)),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(_ok! ? Icons.check_circle : Icons.error,
                      color: _ok! ? Colors.green : Colors.red),
                  const SizedBox(width: 8),
                  Text(_ok! ? 'Server Reachable' : 'Server Unreachable',
                      style: TextStyle(
                          color: _ok! ? Colors.green : Colors.red,
                          fontWeight: FontWeight.bold,
                          fontSize: 16)),
                ]),
                const SizedBox(height: 12),
                if (_statusCode != null)
                  _infoRow('HTTP Status', '$_statusCode'),
                if (_responseMs != null)
                  _infoRow('Response Time', '${_responseMs}ms'),
                if (_error != null)
                  _infoRow('Error', _error!, valueColor: Colors.red),
              ]),
            ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.amber.withValues(alpha: 0.3))),
            child: const Text(
              'Notice: This screen only appears in development builds.\nIf status is 401 or 404, the server is reachable - check login credentials.\nIf error says "Network request failed", ensure phone and PC are on the same Wi-Fi.',
              style: TextStyle(color: Colors.amber, fontSize: 12),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _infoRow(String label, String value, {Color? valueColor}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 120,
            child: Text('$label:', style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 13)),
          ),
          Expanded(child: SelectableText(value,
              style: TextStyle(color: valueColor ?? Colors.white, fontSize: 13))),
        ]),
      );
}
