// lib/screens/my_files_screen.dart
// Files currently checked out by the logged-in employee.
// Shows overdue marker if held > 4 hours.

import 'package:flutter/material.dart';
import '../core/api_client.dart';
import '../core/constants.dart';

class MyFilesScreen extends StatefulWidget {
  const MyFilesScreen({super.key});
  @override
  State<MyFilesScreen> createState() => _MyFilesScreenState();
}

class _MyFilesScreenState extends State<MyFilesScreen> {
  List<dynamic> _files = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await apiRequest('/my-files');
      if (mounted) {
        setState(() {
          _files = (data['files'] as List<dynamic>?) ?? [];
          _loading = false;
        });
      }
    } on ApiError catch (e) {
      if (mounted) setState(() { _error = e.message; _loading = false; });
    }
  }

  bool _isOverdue(String? checkedOutTime) {
    if (checkedOutTime == null) return false;
    try {
      final dt = DateTime.parse(checkedOutTime);
      return DateTime.now().difference(dt).inMilliseconds > AppConstants.overdueThresholdMs;
    } catch (_) { return false; }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A1628),
        title: const Text('My Files', style: TextStyle(color: Colors.white)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white70),
            onPressed: _load,
          )
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: Color(0xFF009B3A)))
          : _error != null
              ? Center(child: Text(_error!, style: const TextStyle(color: Colors.red)))
              : _files.isEmpty
                  ? const Center(child: Text('No files currently checked out.',
                      style: TextStyle(color: Color(0xFF6B7FA3))))
                  : RefreshIndicator(
                      onRefresh: _load,
                      color: const Color(0xFF009B3A),
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: _files.length,
                        itemBuilder: (_, i) {
                          final f = _files[i] as Map<String, dynamic>;
                          final overdue = _isOverdue(f['checkedOutTime'] as String?);
                          return Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFF162033),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                  color: overdue
                                      ? Colors.orange.withValues(alpha: 0.6)
                                      : const Color(0xFF2A3A5C)),
                            ),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Row(children: [
                                Expanded(
                                  child: Text(f['identifier'] as String? ?? '-',
                                      style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15)),
                                ),
                                if (overdue)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                        color: Colors.orange.withValues(alpha: 0.2),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                            color: Colors.orange.withValues(alpha: 0.5))),
                                    child: const Text('OVERDUE',
                                        style: TextStyle(
                                            color: Colors.orange,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold)),
                                  ),
                              ]),
                              const SizedBox(height: 6),
                              _row('Applicant', f['applicantName']),
                              _row('CNIC', f['cnic']),
                              _row('Safe-In No.', f['safeInNumber']),
                              _row('Checked Out', f['checkedOutTime']),
                            ]),
                          );
                        },
                      ),
                    ),
    );
  }

  Widget _row(String label, dynamic val) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(children: [
          Text('$label: ',
              style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 13)),
          Expanded(child: Text('${val ?? '-'}',
              style: const TextStyle(color: Colors.white70, fontSize: 13))),
        ]),
      );
}
