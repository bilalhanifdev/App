// lib/screens/alerts_screen.dart
// Security alerts for Head CA-CAD (dgm only). Supports acknowledge.

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../core/api_client.dart';

class AlertsScreen extends StatefulWidget {
  const AlertsScreen({super.key});
  @override
  State<AlertsScreen> createState() => _AlertsScreenState();
}

class _AlertsScreenState extends State<AlertsScreen> {
  List<dynamic> _alerts = [];
  bool _loading = true;
  String? _error;
  final _uuid = const Uuid();

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await apiRequest('/alerts');
      if (mounted) setState(() { _alerts = (data['alerts'] as List?) ?? []; _loading = false; });
    } on ApiError catch (e) {
      if (mounted) setState(() { _error = e.message; _loading = false; });
    }
  }

  Future<void> _acknowledge(int id) async {
    try {
      await apiRequest('/alerts/$id/ack',
          method: 'POST', idempotencyKey: _uuid.v4());
      await _load();
    } on ApiError catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(e.message), backgroundColor: Colors.red));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A1628),
        title: Text('Alerts (${_alerts.length})',
            style: const TextStyle(color: Colors.white)),
        actions: [IconButton(icon: const Icon(Icons.refresh, color: Colors.white70), onPressed: _load)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF009B3A)))
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center))
              : _alerts.isEmpty
                  ? const Center(child: Text('No alerts.',
                      style: TextStyle(color: Color(0xFF6B7FA3))))
                  : RefreshIndicator(
                      onRefresh: _load,
                      color: const Color(0xFF009B3A),
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _alerts.length,
                        itemBuilder: (_, i) {
                          final a = _alerts[i] as Map<String, dynamic>;
                          final id = a['id'] as int;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF162033),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: Colors.orange.withValues(alpha: 0.4)),
                            ),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Row(children: [
                                const Icon(Icons.warning_amber,
                                    color: Colors.orange, size: 18),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(a['action'] as String? ?? '-',
                                      style: const TextStyle(
                                          color: Colors.orange,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13)),
                                ),
                                TextButton(
                                  onPressed: () => _acknowledge(id),
                                  child: const Text('ACK',
                                      style: TextStyle(
                                          color: Color(0xFF009B3A),
                                          fontWeight: FontWeight.bold)),
                                ),
                              ]),
                              const SizedBox(height: 6),
                              Text(a['details'] as String? ?? '-',
                                  style: const TextStyle(
                                      color: Colors.white70, fontSize: 13)),
                              const SizedBox(height: 4),
                              Text(
                                  '${a['userName'] ?? '-'} (${a['role'] ?? '-'}) - ${_formatDate(a['createdAt'] as String?)}',
                                  style: const TextStyle(
                                      color: Color(0xFF6B7FA3), fontSize: 12)),
                            ]),
                          );
                        },
                      ),
                    ),
    );
  }

  String _formatDate(String? iso) {
    if (iso == null) return '-';
    try {
      final dt = DateTime.parse(iso).toLocal();
      return '${dt.day.toString().padLeft(2, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.year} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) { return iso; }
  }
}
