// lib/screens/scan_screen.dart
// ENTRY/EXIT barcode & QR code scan station.
// Supports both Camera Scanner (with viewfinder & torch) and Handheld Barcode Readers.

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../core/api_client.dart';
import '../core/constants.dart';
import '../core/token_store.dart';
import '../widgets/camera_scanner_dialog.dart';
import '../widgets/offline_banner.dart';

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _keyboardCtrl = TextEditingController();
  final _focusNode = FocusNode();
  String _scanType =
      AppConstants.scanExit; // Default to EXIT for retrieval staff
  bool _processing = false;
  Map<String, dynamic>? _lastResult;
  String? _error;

  // Duplicate guard (5-second window for identical successful scans)
  String? _lastSuccessfulCode;
  DateTime? _lastSuccessfulTime;
  final _uuid = const Uuid();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _focusNode.requestFocus());
  }

  @override
  void dispose() {
    _keyboardCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  bool _isDuplicate(String code) {
    if (_lastSuccessfulCode == code && _lastSuccessfulTime != null) {
      final diff =
          DateTime.now().difference(_lastSuccessfulTime!).inMilliseconds;
      if (diff < AppConstants.scanDuplicateWindowMs) return true;
    }
    return false;
  }

  Future<void> _processScan(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty || _processing) return;

    if (_isDuplicate(trimmed)) {
      setState(() => _error = 'Duplicate scan ignored (within 5 seconds).');
      return;
    }

    setState(() {
      _processing = true;
      _error = null;
      _lastResult = null;
    });

    final deviceId = await TokenStore.getDeviceId() ?? 'MOBILE-DEVICE';
    final idempotencyKey = _uuid.v4();

    try {
      final data = await apiRequest(
        '/scan',
        method: 'POST',
        body: {
          'code': trimmed,
          'scanType': _scanType,
          'source': 'mobile-camera',
          'deviceId': deviceId,
        },
        idempotencyKey: idempotencyKey,
      );

      _lastSuccessfulCode = trimmed;
      _lastSuccessfulTime = DateTime.now();

      if (mounted) {
        setState(() {
          _lastResult = data;
          _processing = false;
        });
      }
    } on ApiError catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _processing = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Scan request failed. Please check network connection.';
          _processing = false;
        });
      }
    }

    _keyboardCtrl.clear();
    _focusNode.requestFocus();
  }

  Future<void> _openCameraScanner() async {
    final code = await CameraScannerDialog.scan(
      context,
      title: '$_scanType Barcode / QR Scanner',
      subtitle: 'Align the file barcode or QR code within the frame',
    );

    if (code != null && code.isNotEmpty) {
      _processScan(code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEntry = _scanType == AppConstants.scanEntry;

    return Scaffold(
      backgroundColor: const Color(0xFF0A1628),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0A1628),
        title: const Text('Vault Scan Station',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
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
            // Mode Banner
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color:
                    isEntry ? const Color(0xFF1B4332) : const Color(0xFF7F1D1D),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(isEntry ? Icons.login : Icons.logout,
                      color:
                          isEntry ? const Color(0xFF52B788) : Colors.redAccent,
                      size: 24),
                  const SizedBox(width: 8),
                  Text(
                    isEntry
                        ? 'ENTRY MODE (Return to Vault)'
                        : 'EXIT MODE (File Release)',
                    style: TextStyle(
                      color:
                          isEntry ? const Color(0xFF52B788) : Colors.redAccent,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Mode Toggle
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isEntry
                          ? const Color(0xFF009B3A)
                          : const Color(0xFF162033),
                      side: BorderSide(
                          color: isEntry
                              ? const Color(0xFF009B3A)
                              : const Color(0xFF2A3A5C)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () =>
                        setState(() => _scanType = AppConstants.scanEntry),
                    child: Text(
                      'ENTRY',
                      style: TextStyle(
                        color: isEntry ? Colors.white : const Color(0xFF6B7FA3),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: !isEntry
                          ? const Color(0xFFC53030)
                          : const Color(0xFF162033),
                      side: BorderSide(
                          color: !isEntry
                              ? const Color(0xFFC53030)
                              : const Color(0xFF2A3A5C)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: () =>
                        setState(() => _scanType = AppConstants.scanExit),
                    child: Text(
                      'EXIT',
                      style: TextStyle(
                        color:
                            !isEntry ? Colors.white : const Color(0xFF6B7FA3),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 18),

            // Camera Launcher Button (Prominent)
            ElevatedButton.icon(
              onPressed: _openCameraScanner,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2B6CB0),
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                elevation: 3,
              ),
              icon: const Icon(Icons.qr_code_scanner,
                  color: Colors.white, size: 24),
              label: Text(
                'Open Camera to Scan $_scanType',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.bold),
              ),
            ),

            const SizedBox(height: 16),

            // Keyboard / Handheld Scanner Input
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF162033),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFF2A3A5C)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Or use Handheld USB/Bluetooth Scanner or type code:',
                    style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _keyboardCtrl,
                          focusNode: _focusNode,
                          style: const TextStyle(color: Colors.white),
                          decoration: InputDecoration(
                            hintText: 'Enter code / barcode...',
                            hintStyle: const TextStyle(
                                color: Color(0xFF6B7FA3), fontSize: 13),
                            prefixIcon: const Icon(Icons.barcode_reader,
                                color: Color(0xFF6B7FA3)),
                            filled: true,
                            fillColor: const Color(0xFF0A1628),
                            contentPadding: const EdgeInsets.symmetric(
                                vertical: 12, horizontal: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  const BorderSide(color: Color(0xFF2A3A5C)),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide:
                                  const BorderSide(color: Color(0xFF2A3A5C)),
                            ),
                          ),
                          onSubmitted: _processScan,
                        ),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton(
                        onPressed: () => _processScan(_keyboardCtrl.text),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF009B3A),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                        ),
                        child: const Text('Scan',
                            style: TextStyle(color: Colors.white)),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // Loading indicator
            if (_processing)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(16.0),
                  child: CircularProgressIndicator(color: Color(0xFF009B3A)),
                ),
              ),

            // Error display
            if (_error != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.withValues(alpha: 0.5)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline,
                        color: Colors.redAccent, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(
                            color: Colors.redAccent, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),

            // Result Card
            if (_lastResult != null) _buildResultCard(_lastResult!),
          ],
        ),
      ),
    );
  }

  Widget _buildResultCard(Map<String, dynamic> data) {
    final isAlert = data['alert'] == 'UNAUTHORIZED_EXIT';
    final isPendingSafeOut = data['pendingSafeOutApproval'] == true;
    final isIgnored = data['ignored'] == true;
    final file = data['file'] as Map<String, dynamic>?;
    final color = isAlert || isPendingSafeOut
        ? Colors.orange
        : isIgnored
            ? Colors.grey
            : const Color(0xFF009B3A);
    final icon = isAlert
        ? Icons.warning_amber_rounded
        : isPendingSafeOut
            ? Icons.schedule
            : isIgnored
                ? Icons.block
                : Icons.check_circle;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 24),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  data['message'] as String? ??
                      'Movement recorded successfully.',
                  style: TextStyle(
                      color: color, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
            ],
          ),
          if (file != null) ...[
            const Divider(color: Color(0xFF2A3A5C), height: 20),
            _resultRow('Identifier', file['identifier']),
            _resultRow('LOS ID', file['los']),
            _resultRow('Applicant', file['applicantName']),
            _resultRow('CNIC', file['cnicMasked'] ?? file['cnic']),
            _resultRow('Status', file['statusText'] ?? file['status']),
            _resultRow('Location', file['location']),
            if (file['checkedOutBy'] != null)
              _resultRow('Checked Out By', file['checkedOutBy']),
            if (file['checkedOutTime'] != null)
              _resultRow('Timestamp', file['checkedOutTime']),
          ],
        ],
      ),
    );
  }

  Widget _resultRow(String label, dynamic value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            SizedBox(
              width: 110,
              child: Text('$label:',
                  style:
                      const TextStyle(color: Color(0xFF6B7FA3), fontSize: 12)),
            ),
            Expanded(
              child: Text(
                '${value ?? '—'}',
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w500),
              ),
            ),
          ],
        ),
      );
}
