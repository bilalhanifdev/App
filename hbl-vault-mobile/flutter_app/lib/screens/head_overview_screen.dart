// lib/screens/head_overview_screen.dart
// KPI dashboard for Head CA-CAD (dgm role only).

import 'package:flutter/material.dart';
import '../core/api_client.dart';

class HeadOverviewScreen extends StatefulWidget {
  const HeadOverviewScreen({super.key});
  @override
  State<HeadOverviewScreen> createState() => _HeadOverviewScreenState();
}

class _HeadOverviewScreenState extends State<HeadOverviewScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await apiRequest('/head/overview');
      if (mounted) setState(() { _data = data; _loading = false; });
    } on ApiError catch (e) {
      if (mounted) setState(() { _error = e.message; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A1628),
        title: const Text('Head Overview', style: TextStyle(color: Colors.white)),
        actions: [IconButton(icon: const Icon(Icons.refresh, color: Colors.white70), onPressed: _load)],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF009B3A)))
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red), textAlign: TextAlign.center))
              : RefreshIndicator(
                  onRefresh: _load,
                  color: const Color(0xFF009B3A),
                  child: GridView.count(
                    crossAxisCount: 2,
                    padding: const EdgeInsets.all(16),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.3,
                    children: [
                      _kpiCard('New Cases Today', '${_data!['newCasesToday'] ?? 0}', Icons.add_circle_outline, Colors.blue),
                      _kpiCard('Completed Today', '${_data!['completedToday'] ?? 0}', Icons.check_circle_outline, Colors.green),
                      _kpiCard('Pending Disbursement', '${_data!['pendingDisbursement'] ?? 0}', Icons.pending_outlined, Colors.orange),
                      _kpiCard('Disbursed Total', '${_data!['disbursedTotal'] ?? 0}', Icons.account_balance_wallet_outlined, Colors.teal),
                      _kpiCard('Active Employees', '${_data!['activeEmployees'] ?? 0}', Icons.people_outline, Colors.cyan),
                      _kpiCard('Blocked Employees', '${_data!['blockedEmployees'] ?? 0}', Icons.block_outlined, Colors.red),
                      _kpiCard('Active Alerts', '${_data!['alertCount'] ?? 0}', Icons.warning_amber_outlined, Colors.amber),
                    ],
                  ),
                ),
    );
  }

  Widget _kpiCard(String label, String value, IconData icon, Color color) =>
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFF162033),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: 8),
          Text(value,
              style: TextStyle(color: color, fontSize: 24, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(label,
              style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 11),
              textAlign: TextAlign.center),
        ]),
      );
}
