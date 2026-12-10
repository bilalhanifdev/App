// lib/widgets/camera_scanner_dialog.dart
// Full-screen camera scanner for QR codes & barcodes with crystal-clear viewfinder & torch.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

class CameraScannerDialog extends StatefulWidget {
  final String title;
  final String subtitle;

  const CameraScannerDialog({
    super.key,
    this.title = 'Scan QR Code / Barcode',
    this.subtitle = 'Align the file QR code or barcode within the frame',
  });

  /// Static helper to open the scanner and return the scanned code string.
  static Future<String?> scan(BuildContext context, {String? title, String? subtitle}) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CameraScannerDialog(
          title: title ?? 'Scan QR Code / Barcode',
          subtitle: subtitle ?? 'Align the file QR code or barcode within the frame',
        ),
      ),
    );
  }

  @override
  State<CameraScannerDialog> createState() => _CameraScannerDialogState();
}

class _CameraScannerDialogState extends State<CameraScannerDialog> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    facing: CameraFacing.back,
    torchEnabled: false,
  );

  bool _scanned = false;
  bool _torchOn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_scanned) return;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim() ?? barcode.displayValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        _scanned = true;
        HapticFeedback.mediumImpact();
        Navigator.of(context).pop(raw);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white, size: 28),
          onPressed: () => Navigator.of(context).pop(null),
        ),
        title: Text(widget.title,
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: Icon(_torchOn ? Icons.flash_on : Icons.flash_off,
                color: _torchOn ? Colors.amber : Colors.white70),
            tooltip: 'Toggle Flashlight',
            onPressed: () async {
              await _controller.toggleTorch();
              setState(() => _torchOn = !_torchOn);
            },
          ),
          IconButton(
            icon: const Icon(Icons.flip_camera_ios, color: Colors.white70),
            tooltip: 'Switch Camera',
            onPressed: () => _controller.switchCamera(),
          ),
        ],
      ),
      body: Stack(
        children: [
          // Live Camera Preview
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error, child) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.camera_alt_outlined, color: Colors.redAccent, size: 54),
                      const SizedBox(height: 16),
                      Text(
                        'Camera error: ${error.errorCode.name}',
                        style: const TextStyle(color: Colors.white, fontSize: 16),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Please verify camera permissions in Android settings.',
                        style: TextStyle(color: Colors.white70, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 20),
                      ElevatedButton(
                        onPressed: () => Navigator.of(context).pop(null),
                        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF009B3A)),
                        child: const Text('Back'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // Crystal-clear transparent cutout with dimmed outer boundary
          Positioned.fill(
            child: LayoutBuilder(
              builder: (ctx, constraints) {
                final scanSize = constraints.maxWidth * 0.74;
                final left = (constraints.maxWidth - scanSize) / 2;
                final top = (constraints.maxHeight - scanSize) / 2 - 20;
                final scanRect = Rect.fromLTWH(left, top, scanSize, scanSize);

                return Stack(
                  children: [
                    // Dimmed outer overlay with 100% transparent center window
                    CustomPaint(
                      size: Size(constraints.maxWidth, constraints.maxHeight),
                      painter: _ScannerCutoutPainter(scanWindow: scanRect),
                    ),

                    // Targeting frame border & corners
                    Positioned(
                      left: left,
                      top: top,
                      width: scanSize,
                      height: scanSize,
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFF009B3A), width: 2.5),
                        ),
                      ),
                    ),

                    // Instruction box at bottom
                    Positioned(
                      left: 20,
                      right: 20,
                      bottom: 36,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF162033).withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFF2A3A5C)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.subtitle,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Supports 2D QR Code, 1D Barcode & Token Slips',
                              style: TextStyle(color: Color(0xFF6B7FA3), fontSize: 11),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter that dims the outer screen and leaves the scan window 100% clear & transparent.
class _ScannerCutoutPainter extends CustomPainter {
  final Rect scanWindow;

  _ScannerCutoutPainter({required this.scanWindow});

  @override
  void paint(Canvas canvas, Size size) {
    final background = Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final cutout = Path()
      ..addRRect(RRect.fromRectAndRadius(scanWindow, const Radius.circular(16.0)));

    // Subtract the cutout from the background so the center is completely transparent
    final overlay = Path.combine(PathOperation.difference, background, cutout);
    final paint = Paint()..color = Colors.black.withValues(alpha: 0.52);
    canvas.drawPath(overlay, paint);
  }

  @override
  bool shouldRepaint(covariant _ScannerCutoutPainter oldDelegate) =>
      oldDelegate.scanWindow != scanWindow;
}
