// lib/screens/search_screen.dart
// Retrieval & Locate Dashboard — mirrors web LocateView.jsx exactly.
//
// Features:
// 1. Search by CNIC, LOS ID, Identifier, or Token.
// 2. Clear button (resets search and previous records).
// 3. Multi-case LOS-ID picker modal when customer holds multiple files.
// 4. Exact vault location display (Line · Almariah · Row · Slot).
// 5. Case detail popup with TWO buttons (Exit & Close) if case is In Vault.
// 6. Camera opens on Exit tap → scans QR/barcode → saves exit with employee name, date & time.
// 7. Shows who exited the file & when if case is already checked out.
// 8. Alerts Head CA-CAD in real time via backend.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../core/api_client.dart';
import '../core/constants.dart';
import '../core/token_store.dart';
import '../core/auth_provider.dart';
import '../widgets/camera_scanner_dialog.dart';
import '../widgets/offline_banner.dart';
import 'package:provider/provider.dart';

// ─── helpers ──────────────────────────────────────────────────────────────────

bool _isInVault(Map<String, dynamic> c) {
  final s = (c['status'] as String? ?? '').toLowerCase();
  final st = (c['statusText'] as String? ?? '').toLowerCase();
  return s == 'in_vault' || st == 'in vault' || (!s.contains('out') && !st.contains('out'));
}

bool _isCheckedOut(Map<String, dynamic> c) {
  final s = (c['status'] as String? ?? '').toLowerCase();
  final st = (c['statusText'] as String? ?? '').toLowerCase();
  return s == 'checked_out' || s == 'out' || st.contains('out') || c['isSafeOut'] == true;
}

String _losLabel(Map<String, dynamic> c) {
  if ((c['los'] as String?)?.isNotEmpty == true) return c['los'] as String;
  final id = c['identifier'] as String? ?? '';
  final digits = id.replaceAll(RegExp(r'\D'), '');
  return digits.isNotEmpty ? 'LOS-$digits' : id.isNotEmpty ? id : 'Case';
}

String _loc(Map<String, dynamic> c) {
  final loc = c['location'] as String?;
  if (loc != null && loc.isNotEmpty) return loc;
  final line = c['line'];
  final almariah = c['almariah'];
  final row = c['row'] ?? c['row_no'];
  final slot = c['slot'];
  if (line != null && almariah != null && row != null && slot != null) {
    return '$line · $almariah · $row · $slot';
  }
  return 'Line 1 · Almariah A · Row 1 · Slot 1';
}

// ─── screen ───────────────────────────────────────────────────────────────────

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> with SingleTickerProviderStateMixin {
  final _ctrl = TextEditingController();
  final _uuid = const Uuid();

  // Search state
  String _locateState = 'idle'; // 'idle', 'scanning', 'found', 'missing'
  String _foundQuery = '';
  Map<String, dynamic>? _selectedCase;
  bool _loading = false;
  String? _error;

  // ── QR Scan Attempt Tracking (Bug Fix: validate scanned code matches case) ──
  // Each search session allows up to 5 scan attempts to match the loaded case.
  // On the 6th failure the session resets and the employee must search again.
  int _scanAttempts = 0;
  static const int _maxScanAttempts = 5;

  late AnimationController _radarAnimCtrl;

  @override
  void initState() {
    super.initState();
    _radarAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
  }

  @override
  void dispose() {
    _radarAnimCtrl.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  // ── Reset session back to idle after max scan attempts or manual clear ──
  void _resetSearchSession() {
    _ctrl.clear();
    setState(() {
      _locateState = 'idle';
      _foundQuery = '';
      _selectedCase = null;
      _loading = false;
      _error = null;
      _scanAttempts = 0;
    });
  }

  // ── Validate scanned QR code matches the loaded case ──────────────────────
  // Checks token, identifier, safeInNumber, tagId, los, and CNIC digit fragments.
  bool _scannedCodeMatchesCase(String scannedCode, Map<String, dynamic> caseData) {
    final code = scannedCode.trim().toLowerCase();
    final codeDigits = scannedCode.replaceAll(RegExp(r'\D'), '');

    // Normalize a value for comparison
    String norm(dynamic v) => (v as String? ?? '').trim().toLowerCase();

    // Direct field comparisons (token, identifier, safeInNumber, tagId, los)
    final fields = [
      norm(caseData['token']),
      norm(caseData['token_number']),
      norm(caseData['identifier']),
      norm(caseData['safeInNumber']),
      norm(caseData['safe_in_number']),
      norm(caseData['tagId']),
      norm(caseData['tag_code']),
      norm(caseData['los']),
    ];

    for (final f in fields) {
      if (f.isNotEmpty && (f == code || f.contains(code) || code.contains(f))) {
        return true;
      }
    }

    // Digit-only match on token/identifier (e.g. token barcode encodes digits only)
    if (codeDigits.length >= 4) {
      final tokenDigits = norm(caseData['token']).replaceAll(RegExp(r'\D'), '');
      final idDigits = norm(caseData['identifier']).replaceAll(RegExp(r'\D'), '');
      final sinDigits = norm(caseData['safeInNumber'] ?? caseData['safe_in_number'] ?? '').replaceAll(RegExp(r'\D'), '');
      for (final d in [tokenDigits, idDigits, sinDigits]) {
        if (d.length >= 4 && (d == codeDigits || d.contains(codeDigits) || codeDigits.contains(d))) {
          return true;
        }
      }
      // CNIC digit match
      final cnicDigits = norm(caseData['cnic'] ?? caseData['cnicMasked'] ?? '').replaceAll(RegExp(r'\D'), '');
      if (cnicDigits.length >= 8 && cnicDigits == codeDigits) return true;
    }

    // JSON payload from QR (e.g. {"token":"CA-CAD-Agri-000001"}) — extract inner code
    if (scannedCode.trim().startsWith('{')) {
      try {
        // Simple regex extraction without dart:convert for inner values
        final match = RegExp(r'"(?:code|token|identifier|tagId|tag_code|safeInNumber)[^"]*"\s*:\s*"([^"]+)"')
            .firstMatch(scannedCode);
        if (match != null) {
          return _scannedCodeMatchesCase(match.group(1)!, caseData);
        }
      } catch (_) {}
    }

    return false;
  }

  // ─── Clear ──────────────────────────────────────────────────────────────────

  void _handleClear() {
    _resetSearchSession();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('🧹 Search field & previous records cleared.'),
        backgroundColor: Color(0xFF2B6CB0),
        duration: Duration(seconds: 2),
      ),
    );
  }

  // ─── Locate with Reader ─────────────────────────────────────────────────────

  Future<void> _startLocate([String? queryOverride]) async {
    final query = (queryOverride ?? _ctrl.text).trim();
    if (query.isEmpty) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _loading = true;
      _error = null;
      _foundQuery = query;
      _locateState = 'scanning';
      _selectedCase = null;
    });

    try {
      final res = await apiRequest('/search?q=${Uri.encodeComponent(query)}');
      final cases = (res['cases'] as List<dynamic>? ?? [])
          .whereType<Map<String, dynamic>>()
          .toList();

      if (!mounted) return;

      setState(() {
        _loading = false;
      });

      if (cases.isEmpty) {
        setState(() {
          _locateState = 'missing';
        });
        return;
      }

      // Check if multiple cases returned (e.g. customer with multiple LOS files)
      final cleanDigits = query.replaceAll(RegExp(r'\D'), '');
      if (cleanDigits.length >= 4 && cases.length > 1) {
        // Multi-case hit: show LOS Picker
        setState(() {
          _locateState = 'idle';
        });
        _showLosPicker(cases);
      } else {
        // Exactly one match: select and open detail popup
        _selectAndLocateCase(cases.first);
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = e.message;
          _locateState = 'missing';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Unable to connect to vault system.';
          _locateState = 'missing';
        });
      }
    }
  }

  void _selectAndLocateCase(Map<String, dynamic> c) {
    setState(() {
      _selectedCase = c;
      _locateState = 'found';
    });

    // Automatically show Case Location popup as per web LocateView
    _showCaseLocationPopup(c);
  }

  // ─── LOS Picker modal bottom sheet ──────────────────────────────────────────

  void _showLosPicker(List<Map<String, dynamic>> cases) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0E1A2E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _LosPickerModal(
        cases: cases,
        onSelect: (selected) {
          Navigator.pop(ctx);
          _selectAndLocateCase(selected);
        },
      ),
    );
  }

  // ─── Case Location Popup ───────────────────────────────────────────────────

  void _showCaseLocationPopup(Map<String, dynamic> caseData) {
    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => _CaseLocationDialog(
        caseData: caseData,
        onExitRequested: () async {
          Navigator.pop(ctx);
          await _handleExitScan(caseData);
        },
      ),
    );
  }

  // ─── Handle Exit QR Scan ────────────────────────────────────────────────────

  Future<void> _handleExitScan(Map<String, dynamic> caseData) async {
    // Open full-screen camera scanner
    final scannedCode = await CameraScannerDialog.scan(
      context,
      title: 'Scan File for EXIT',
      subtitle: 'Scan QR code / barcode for ${_losLabel(caseData)} (Attempt ${_scanAttempts + 1} of $_maxScanAttempts)',
    );

    if (scannedCode == null || !mounted) return;

    // ── CRITICAL BUG FIX: Validate scanned code matches the LOADED CASE ──────
    // Before sending to backend, check if the scanned QR/barcode actually
    // belongs to this customer's file. If not, warn the employee and track
    // attempts. After 5 failed attempts the session resets entirely.
    if (!_scannedCodeMatchesCase(scannedCode, caseData)) {
      _scanAttempts++;
      final remaining = _maxScanAttempts - _scanAttempts;

      if (_scanAttempts >= _maxScanAttempts) {
        // Max attempts reached — reset session
        if (!mounted) return;
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF0E1A2E),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.block, color: Colors.redAccent, size: 28),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Maximum Attempts Reached',
                    style: TextStyle(color: Colors.white, fontSize: 16),
                  ),
                ),
              ],
            ),
            content: const Text(
              '⛔ You have made 5 failed scan attempts.\n\n'
              'The scanned QR codes did not match the selected customer\'s file.\n\n'
              'Search session has been reset. Please search the customer CNIC again to start a new session.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFC53030)),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK — Search Again', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        );
        if (!mounted) return;
        _resetSearchSession();
        return;
      }

      // Show mismatch warning with attempts remaining
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF0E1A2E),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
              SizedBox(width: 10),
              Text('Wrong QR Code Scanned', style: TextStyle(color: Colors.white, fontSize: 16)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '⚠️ The scanned QR code does NOT match the file for:\n'
                '${caseData["applicantName"] ?? "this customer"}\n'
                '${_losLabel(caseData)}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF7F1D1D).withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.redAccent.withValues(alpha: 0.5)),
                ),
                child: Text(
                  'Attempt $_scanAttempts of $_maxScanAttempts — $remaining attempt${remaining == 1 ? '' : 's'} remaining.',
                  style: const TextStyle(
                    color: Colors.redAccent,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Please scan the correct QR code that was printed on the token slip for this file.',
                style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Try Again', style: TextStyle(color: Color(0xFF009B3A))),
            ),
          ],
        ),
      );
      return;
    }

    // ── Code matched — reset attempt counter and proceed with exit ────────────
    _scanAttempts = 0;

    // Send EXIT movement to backend
    final deviceId = await TokenStore.getDeviceId() ?? 'MOBILE-DEVICE';
    final idempotencyKey = _uuid.v4();

    if (!mounted) return;

    // Show loading indicator
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(
        child: CircularProgressIndicator(color: Color(0xFF009B3A)),
      ),
    );

    try {
      final res = await apiRequest(
        '/scan',
        method: 'POST',
        body: {
          'code': scannedCode.trim(),
          'scanType': AppConstants.scanExit,
          'source': 'mobile-camera',
          'deviceId': deviceId,
        },
        idempotencyKey: idempotencyKey,
      );

      if (!mounted) return;
      Navigator.pop(context); // Close loading indicator

      final updatedFile = res['file'] as Map<String, dynamic>? ?? {
        ...caseData,
        'status': 'checked_out',
        'statusText': 'Out',
        'checkedOutBy': context.read<AuthProvider>().user?.name ?? 'Retrieval Staff',
        'checkedOutTime': 'Just now',
      };

      setState(() {
        _selectedCase = updatedFile;
        _scanAttempts = 0; // reset on success
      });

      // Show confirmation dialog with exit recorded details
      _showExitSuccessDialog(updatedFile, res['message'] as String? ?? 'EXIT scan confirmed.');
    } on ApiError catch (e) {
      if (!mounted) return;
      Navigator.pop(context); // Close loading indicator
      _showErrorDialog(e.message);
    } catch (_) {
      if (!mounted) return;
      Navigator.pop(context); // Close loading indicator
      _showErrorDialog('Exit scan failed. Please check network connection.');
    }
  }

  void _showExitSuccessDialog(Map<String, dynamic> file, String message) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: Color(0xFF009B3A), size: 28),
            SizedBox(width: 10),
            Text('Exit Recorded', style: TextStyle(color: Colors.white, fontSize: 18)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message, style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF162033),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF2A3A5C)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('File: ${_losLabel(file)}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text('Exited By: ${file['checkedOutBy'] ?? 'Staff'}',
                      style: const TextStyle(color: Colors.orange, fontSize: 12)),
                  Text('Date & Time: ${file['checkedOutTime'] ?? 'Recorded'}',
                      style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF009B3A)),
            onPressed: () {
              Navigator.pop(ctx);
              // Re-open case dialog showing updated checked-out state
              _showCaseLocationPopup(file);
            },
            child: const Text('View Case Record', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showErrorDialog(String error) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0E1A2E),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.error_outline, color: Colors.redAccent, size: 28),
            SizedBox(width: 10),
            Text('Scan Notice', style: TextStyle(color: Colors.white, fontSize: 18)),
          ],
        ),
        content: Text(error, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK', style: TextStyle(color: Color(0xFF009B3A))),
          ),
        ],
      ),
    );
  }

  // ─── UI Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;

    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A1628),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Welcome ${user?.name ?? 'Staff'} — Locate File',
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.bold)),
            const Text('CA-CAD Vault HBL · Handheld locator',
                style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 11)),
          ],
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: OfflineBanner(),
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Search box & buttons
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF162033),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF2A3A5C)),
              ),
              child: Column(
                children: [
                  TextField(
                    controller: _ctrl,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Enter CNIC, LOS ID, Identifier, or Token...',
                      hintStyle: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 13),
                      prefixIcon: const Icon(Icons.search, color: Color(0xFF6B7FA3)),
                      suffixIcon: _ctrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, color: Color(0xFF6B7FA3)),
                              onPressed: () => setState(() => _ctrl.clear()),
                            )
                          : null,
                      filled: true,
                      fillColor: const Color(0xFF0A1628),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFF2A3A5C)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFF2A3A5C)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: const BorderSide(color: Color(0xFF009B3A), width: 2),
                      ),
                    ),
                    onSubmitted: (v) => _startLocate(v),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: _loading ? null : () => _startLocate(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF009B3A),
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          icon: _loading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                )
                              : const Icon(Icons.location_searching, color: Colors.white, size: 18),
                          label: const Text(
                            'Locate with Reader',
                            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: _handleClear,
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: Color(0xFF4A5568)),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.cleaning_services_outlined, color: Colors.white70, size: 16),
                        label: const Text('Clear', style: TextStyle(color: Colors.white70, fontSize: 13)),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Locate Panel States (Idle, Scanning, Found, Missing)
            _buildLocatePanel(),

            // If a case is selected, show its full detail card below the panel
            if (_selectedCase != null && _locateState == 'found') ...[
              const SizedBox(height: 20),
              _buildSelectedCaseCard(_selectedCase!),
            ],
          ],
        ),
      ),
    );
  }

  // ─── Locate Panel Widget ────────────────────────────────────────────────────

  Widget _buildLocatePanel() {
    switch (_locateState) {
      case 'idle':
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF162033),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF2A3A5C)),
          ),
          child: const Column(
            children: [
              Icon(Icons.contactless_outlined, color: Color(0xFF6B7FA3), size: 48),
              SizedBox(height: 12),
              Text(
                'Enter a file reference (CNIC number, LOS ID, or Identifier code) and press "Locate with Reader". Real-time updates dispatched to Head CA-CAD.',
                style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 13, height: 1.5),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        );

      case 'scanning':
        return Container(
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: const Color(0xFF162033),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF009B3A).withValues(alpha: 0.4)),
          ),
          child: Column(
            children: [
              RotationTransition(
                turns: _radarAnimCtrl,
                child: const Icon(Icons.radar, color: Color(0xFF009B3A), size: 64),
              ),
              const SizedBox(height: 16),
              const Text(
                'Scanning vault lines…',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                'Querying records for "$_foundQuery"',
                style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 12),
              ),
            ],
          ),
        );

      case 'found':
        final c = _selectedCase;
        final outOfVault = c != null && _isCheckedOut(c);
        return Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: const Color(0xFF0E2A1E),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF009B3A), width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF009B3A).withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.check_circle, color: Color(0xFF009B3A), size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'SUCCESSFULLY FOUND — $_foundQuery',
                          style: const TextStyle(
                            color: Color(0xFF009B3A),
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          c?['applicantName'] ?? 'Valued Customer',
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (outOfVault) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.warning_amber_rounded, color: Colors.redAccent, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '⚠️ File is currently OUTSIDE THE VAULT — Exited by ${c['checkedOutBy'] ?? 'another employee'} on ${c['checkedOutTime'] ?? 'recorded date'}.',
                          style: const TextStyle(color: Colors.redAccent, fontSize: 11, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  const Icon(Icons.location_on, color: Color(0xFF009B3A), size: 18),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Exact location: ${_loc(c ?? {})}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: () => _showCaseLocationPopup(c ?? {}),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF162033),
                    side: const BorderSide(color: Color(0xFF009B3A)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.open_in_new, color: Color(0xFF009B3A), size: 16),
                  label: const Text(
                    'Open Case Location Details',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12),
                  ),
                ),
              ),
            ],
          ),
        );

      case 'missing':
        return Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF2A1515),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.redAccent, width: 1.5),
          ),
          child: Column(
            children: [
              const Icon(Icons.cancel_outlined, color: Colors.redAccent, size: 48),
              const SizedBox(height: 12),
              Text(
                'NOT FOUND — $_foundQuery',
                style: const TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                _error ?? 'File Missing / Not in Vault Record',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'No RFID tag signal detected across vault lines.\nThis file is either missing from the vault or not registered in the CAD database.',
                style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 12, height: 1.5),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              const Text(
                '🚨 Automated missing file alert sent to Head CA-CAD.',
                style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 12),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        );

      default:
        return const SizedBox.shrink();
    }
  }

  // ─── Selected Case Card (matches web result card) ───────────────────────────

  Widget _buildSelectedCaseCard(Map<String, dynamic> c) {
    final inVault = _isInVault(c);
    final checkedOut = _isCheckedOut(c);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF162033),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF2A3A5C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _losLabel(c),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 17),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: inVault
                      ? Colors.green.withValues(alpha: 0.15)
                      : Colors.orange.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: inVault ? Colors.green : Colors.orange,
                  ),
                ),
                child: Text(
                  inVault ? '✅ In Vault' : '🚪 Out of Vault',
                  style: TextStyle(
                    color: inVault ? Colors.green : Colors.orange,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const Divider(color: Color(0xFF2A3A5C), height: 24),
          _fieldRow('Customer Name', c['applicantName'] ?? '—'),
          _fieldRow('CNIC', c['cnicMasked'] ?? c['cnic'] ?? '—'),
          _fieldRow('Identifier', c['identifier'] ?? '—'),
          _fieldRow('Token Number', c['token'] ?? '—'),
          _fieldRow('Exact Location', _loc(c)),
          _fieldRow('Tag ID', c['tagId'] ?? 'Not Tagged'),
          _fieldRow('Branch', c['branch'] ?? '—'),
          _fieldRow('Product', c['product'] ?? '—'),
          if (checkedOut && c['checkedOutBy'] != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.orange.withValues(alpha: 0.4)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Exited By: ${c['checkedOutBy']}',
                      style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.bold, fontSize: 12)),
                  Text('Exit Date & Time: ${c['checkedOutTime'] ?? '—'}',
                      style: const TextStyle(color: Colors.white70, fontSize: 12)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _fieldRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(
              '$label:',
              style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── LOS Picker Modal (Multiple files for one CNIC) ───────────────────────────

class _LosPickerModal extends StatelessWidget {
  final List<Map<String, dynamic>> cases;
  final ValueChanged<Map<String, dynamic>> onSelect;

  const _LosPickerModal({required this.cases, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final customerName = cases.first['applicantName'] ?? 'Customer';
    final cnic = cases.first['cnicMasked'] ?? cases.first['cnic'] ?? '—';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFF2A3A5C),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2B6CB0).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.folder_shared, color: Color(0xFF63B3ED), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${cases.length} LOS-IDs Found for Customer',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      Text(
                        '$customerName · CNIC: $cnic',
                        style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF2B6CB0).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF2B6CB0).withValues(alpha: 0.3)),
              ),
              child: const Text(
                'This customer holds multiple LOS-IDs. Select the file you want to locate — the system will show the exact vault location.',
                style: TextStyle(color: Color(0xFF63B3ED), fontSize: 12, height: 1.4),
              ),
            ),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.5),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: cases.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (ctx, i) {
                  final c = cases[i];
                  final inVault = _isInVault(c);
                  return Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF162033),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: const Color(0xFF2A3A5C)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    _losLabel(c),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: inVault
                                          ? Colors.green.withValues(alpha: 0.15)
                                          : Colors.orange.withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: inVault ? Colors.green : Colors.orange),
                                    ),
                                    child: Text(
                                      inVault ? '✅ In Vault' : '🚪 Out',
                                      style: TextStyle(
                                        color: inVault ? Colors.green : Colors.orange,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${c['product'] ?? 'Product'} · ${c['branch'] ?? 'Branch'} · Token: ${c['token'] ?? '—'}',
                                style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 11),
                              ),
                              Text(
                                'Location: ${_loc(c)}',
                                style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        ElevatedButton(
                          onPressed: () => onSelect(c),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF2B6CB0),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                          ),
                          child: const Text('Locate', style: TextStyle(color: Colors.white, fontSize: 12)),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Case Location Dialog (with EXIT & CLOSE buttons) ──────────────────────────

class _CaseLocationDialog extends StatelessWidget {
  final Map<String, dynamic> caseData;
  final VoidCallback onExitRequested;

  const _CaseLocationDialog({
    required this.caseData,
    required this.onExitRequested,
  });

  @override
  Widget build(BuildContext context) {
    final inVault = _isInVault(caseData);
    final checkedOut = _isCheckedOut(caseData);
    final exitedBy = caseData['checkedOutBy'] ?? caseData['checked_out_by'] ?? 'Another Employee';
    final exitedTime = caseData['checkedOutTime'] ?? caseData['checked_out_time'] ?? 'Recorded in audit log';

    // Tag and Safe-In checks
    final tag = (caseData['tagId'] ?? caseData['tag_code'] ?? '').toString().trim();
    final isTagged = tag.isNotEmpty && tag != 'Not Tagged' && !tag.contains('Pending');
    final sin = (caseData['safeInNumber'] ?? caseData['safe_in_number'] ?? '').toString().trim();
    final id = (caseData['identifier'] ?? '').toString().trim();
    final isSafeIn = (caseData['safeInDate'] != null || caseData['safe_in_date'] != null) ||
        (sin.isNotEmpty && sin != id && !sin.toUpperCase().startsWith('ID-'));
    final notInVaultSystem = !isTagged || !isSafeIn;

    return Dialog(
      backgroundColor: const Color(0xFF0E1A2E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: inVault
                        ? [const Color(0xFF1B4332), const Color(0xFF081C15)]
                        : [const Color(0xFF7F1D1D), const Color(0xFF450A0A)],
                  ),
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                ),
                child: Row(
                  children: [
                    Icon(
                      inVault ? Icons.verified : Icons.warning_rounded,
                      color: inVault ? const Color(0xFF52B788) : Colors.redAccent,
                      size: 28,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _losLabel(caseData),
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 18),
                          ),
                          Text(
                            inVault ? '✅ File is Currently IN VAULT' : '🛑 FILE ALREADY OUT OF VAULT',
                            style: TextStyle(
                              color: inVault ? const Color(0xFF52B788) : Colors.redAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),

              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Out of Vault Warning Banner
                    if (checkedOut) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.red.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.red.withValues(alpha: 0.4)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'File Out of Vault',
                              style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'This file is not inside the CA-CAD vault right now. It was exited by $exitedBy on $exitedTime. Please contact that employee before attempting retrieval.',
                              style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.4),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // File Not in Vault System Warning (Not tagged or not safe-in)
                    if (notInVaultSystem) ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFF59E0B)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Row(
                              children: [
                                Icon(Icons.warning_amber_rounded, color: Color(0xFFF59E0B), size: 20),
                                SizedBox(width: 8),
                                Text(
                                  'File Not in Vault System',
                                  style: TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold, fontSize: 13),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            if (!isTagged)
                              const Text(
                                '• This file has not been tagged (no RFID/QR tag assigned).',
                                style: TextStyle(color: Colors.white70, fontSize: 11),
                              ),
                            if (!isSafeIn)
                              const Text(
                                '• This file has not been Safe-In\'d into the vault.',
                                style: TextStyle(color: Colors.white70, fontSize: 11),
                              ),
                            const SizedBox(height: 4),
                            const Text(
                              'The case is disbursed but the physical file is not registered in the vault. Contact Intake Officer before retrieval.',
                              style: TextStyle(color: Color(0xFFFBBF24), fontSize: 11, fontWeight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                    ],

                    // Exact Vault Location Highlight
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF162033),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: notInVaultSystem
                              ? const Color(0xFFF59E0B)
                              : (inVault ? const Color(0xFF009B3A) : Colors.orange),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'EXACT VAULT LOCATION',
                            style: TextStyle(
                              color: Color(0xFF6B7FA3),
                              fontWeight: FontWeight.bold,
                              fontSize: 10,
                              letterSpacing: 1.1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            notInVaultSystem
                                ? '⚠️ Not in vault yet (Pending Safe-In)'
                                : _loc(caseData),
                            style: TextStyle(
                              color: notInVaultSystem
                                  ? const Color(0xFFF59E0B)
                                  : (inVault ? const Color(0xFF009B3A) : Colors.orange),
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Details Grid
                    _detailItem('Customer Name', caseData['applicantName'] ?? '—'),
                    _detailItem('CNIC', caseData['cnicMasked'] ?? caseData['cnic'] ?? '—'),
                    _detailItem('Identifier', caseData['identifier'] ?? '—'),
                    _detailItem('Token Number', caseData['token'] ?? '—'),
                    _detailItem('Tag ID', caseData['tagId'] ?? 'Not Tagged'),
                    _detailItem('Branch', caseData['branch'] ?? '—'),
                    _detailItem('Product', caseData['product'] ?? '—'),
                    _detailItem('Safe-In Date', caseData['safeInDate'] ?? '—'),
                    if (checkedOut) ...[
                      _detailItem('Exited By (Employee)', exitedBy),
                      _detailItem('Exit Date & Time', exitedTime),
                    ],

                    const SizedBox(height: 20),

                    // Action Buttons (TWO BUTTONS if In Vault: Exit + Close; Otherwise just Close)
                    if (inVault) ...[
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: Color(0xFF4A5568)),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              child: const Text('Close', style: TextStyle(color: Colors.white70)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton.icon(
                              onPressed: onExitRequested,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFC53030),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                              ),
                              icon: const Icon(Icons.qr_code_scanner, color: Colors.white, size: 20),
                              label: const Text(
                                'EXIT FILE',
                                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else ...[
                      ElevatedButton(
                        onPressed: () => Navigator.pop(context),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF2B6CB0),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text('Close', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _detailItem(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text('$label:', style: const TextStyle(color: Color(0xFF6B7FA3), fontSize: 12)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}
