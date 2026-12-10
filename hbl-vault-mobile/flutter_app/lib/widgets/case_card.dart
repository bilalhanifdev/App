// lib/widgets/case_card.dart
// Reusable card for search results.

import 'package:flutter/material.dart';

class CaseCard extends StatelessWidget {
  final Map<String, dynamic> caseData;
  const CaseCard({super.key, required this.caseData});

  Color _statusColor(String? s) {
    switch (s) {
      case 'in_vault': return Colors.green;
      case 'checked_out': return Colors.orange;
      case 'awaiting_vault': return Colors.blue;
      default: return Colors.grey;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = caseData['status'] as String?;
    final statusText = caseData['statusText'] as String? ?? status ?? '-';
    final color = _statusColor(status);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF162033),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF2A3A5C)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(caseData['identifier'] as String? ?? '-',
                style: const TextStyle(color: Colors.white,
                    fontWeight: FontWeight.bold, fontSize: 14)),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: color.withValues(alpha: 0.5))),
            child: Text(statusText,
                style: TextStyle(color: color, fontSize: 11,
                    fontWeight: FontWeight.bold)),
          ),
        ]),
        const SizedBox(height: 8),
        _row('Applicant', caseData['applicantName']),
        _row('CNIC', caseData['cnicMasked'] ?? caseData['cnic']),
        _row('Branch', caseData['branch']),
        _row('Safe-In', caseData['safeInNumber']),
        _row('Tag', caseData['tagId']),
        if (caseData['location'] != null)
          _row('Location', caseData['location']),
        if (caseData['proposedAmount'] != null)
          _row('Amount', _formatAmount(caseData['proposedAmount'])),
      ]),
    );
  }

  Widget _row(String label, dynamic val) {
    if (val == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(children: [
        Text('$label: ',
            style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 12)),
        Expanded(child: Text('$val',
            style: const TextStyle(color: Colors.white70, fontSize: 12))),
      ]),
    );
  }

  String _formatAmount(dynamic raw) {
    try {
      final d = double.parse('$raw');
      final parts = d.toStringAsFixed(2).split('.');
      final whole = parts[0].replaceAllMapped(
          RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');
      return '$whole.${parts[1]}';
    } catch (_) { return '$raw'; }
  }
}
