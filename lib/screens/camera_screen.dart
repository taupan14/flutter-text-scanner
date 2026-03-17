import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:audioplayers/audioplayers.dart';
import 'dart:async';
import '../models/template.dart';
import '../models/scan_result.dart';
import '../services/ocr_service.dart';
import '../services/database_service.dart';
import '../services/activation_service.dart';

class CameraScreen extends StatefulWidget {
  final Template template;

  const CameraScreen({Key? key, required this.template}) : super(key: key);

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraController? _cameraController;
  final OCRService _ocrService = OCRService();
  final DatabaseService _databaseService = DatabaseService();
  final ActivationService _activationService = ActivationService();
  final AudioPlayer _audioPlayer = AudioPlayer();

  bool _isProcessing = false;
  bool _isInitialized = false;
  bool _isScanning = false;
  String? _lastScannedText;
  bool _isDisposed = false;
  String _deviceId = '';

  // Throttle: minimum gap between two OCR calls (replaces Timer periodic)
  static const Duration _scanInterval = Duration(milliseconds: 1500);
  DateTime _lastScanTime = DateTime.fromMillisecondsSinceEpoch(0);

  // ── failed-attempt counter (same logic as before) ──────────────
  int _scanCount = 0;
  static const int _maxFailedAttempts = 5;

  // Statistics
  int _totalScanned = 0;
  int _duplicateCount = 0;

  // Debug overlay
  bool _debugMode = true;
  List<String> _debugRawLines = [];
  String _debugDigitsFound = '';
  int _debugFrameCount = 0;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
    _loadDeviceId();
  }

  Future<void> _loadDeviceId() async {
    _deviceId = await _activationService.getDeviceId();
  }

  // ── CAMERA INIT ────────────────────────────────────────────────
  Future<void> _initializeCamera() async {
    try {
      final cameras = await availableCameras();
      if (_isDisposed) return;

      if (cameras.isEmpty) {
        if (mounted) _showMessage('Kamera tidak tersedia', isError: true);
        return;
      }

      _cameraController = CameraController(
        cameras.first,
        ResolutionPreset.high,
        enableAudio: false,
        // Android → yuv420 (dikonversi ke NV21 di OCRService)
        // iOS     → bgra8888 (single plane, langsung ke ML Kit)
        imageFormatGroup: Theme.of(context).platform == TargetPlatform.iOS
            ? ImageFormatGroup.bgra8888
            : ImageFormatGroup.yuv420,
      );

      await _cameraController!.initialize();
      if (_isDisposed || !mounted) return;

      setState(() => _isInitialized = true);
      _startAutoScan();
    } catch (e) {
      print('Error initializing camera: $e');
      if (mounted && !_isDisposed) {
        _showMessage('Gagal menginisialisasi kamera', isError: true);
      }
    }
  }

  // ── SCAN CONTROL ───────────────────────────────────────────────

  /// ✅ CHANGED: Instead of a Timer that calls takePicture(), we start
  /// startImageStream() which feeds raw frames directly to OCR — no file I/O.
  void _startAutoScan() {
    if (_isScanning || !mounted || _isDisposed) return;
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return;
    }

    setState(() => _isScanning = true);
    _lastScanTime = DateTime.fromMillisecondsSinceEpoch(0);

    _cameraController!.startImageStream(_onFrameAvailable);
  }

  /// ✅ CHANGED: Stop the stream instead of cancelling a Timer.
  void _stopAutoScan() {
    if (!_isScanning) return;

    try {
      // stopImageStream() is safe to call even if the stream is already off
      if (_cameraController != null &&
          _cameraController!.value.isStreamingImages) {
        _cameraController!.stopImageStream();
      }
    } catch (e) {
      print('Error stopping image stream: $e');
    }

    if (mounted && !_isDisposed) {
      setState(() => _isScanning = false);
    }
  }

  void _toggleAutoScan() {
    if (_isDisposed || !mounted) return;

    if (_isScanning) {
      _stopAutoScan();
      if (mounted && !_isDisposed)
        _showMessage('Auto-scan dihentikan', duration: 1);
    } else {
      _scanCount = 0;
      _startAutoScan();
      if (mounted && !_isDisposed)
        _showMessage('Auto-scan dimulai', duration: 1);
    }
  }

  // ── FRAME CALLBACK ─────────────────────────────────────────────

  /// ✅ NEW: Called for every camera frame.
  /// Throttled to _scanInterval so we don't flood ML Kit.
  void _onFrameAvailable(CameraImage frame) {
    if (_isDisposed || !mounted || !_isScanning || _isProcessing) return;

    final now = DateTime.now();
    if (now.difference(_lastScanTime) < _scanInterval) return;

    _lastScanTime = now;
    _processFrame(frame); // fire-and-forget; guarded by _isProcessing flag
  }

  /// ✅ CHANGED: Was _captureAndProcess() using takePicture() + XFile.
  /// Now receives a raw CameraImage — zero disk I/O.
  /// Highlight baris yang kemungkinan voucher (≥80% digit) di debug overlay
  bool _looksLikeVoucher(String line) {
    final clean = line.replaceAll(RegExp(r'\s'), '');
    if (clean.isEmpty) return false;
    final digits = clean.replaceAll(RegExp(r'[^0-9]'), '');
    return digits.length / clean.length >= 0.8;
  }

  Future<void> _processFrame(CameraImage frame) async {
    if (_isDisposed || !mounted || _isProcessing) return;

    if (mounted && !_isDisposed) {
      setState(() => _isProcessing = true);
    }

    try {
      // ✅ CHANGED: processFrame() instead of processImage()
      final List<String> results =
          await _ocrService.processFrame(frame, widget.template);

      // ── Debug: ambil raw lines tanpa filter dari OCR service ──
      if (_debugMode && mounted && !_isDisposed) {
        final rawLines = await _ocrService.getRawLines(frame);
        final allDigits = rawLines
            .map((l) => l.replaceAll(RegExp(r'[^0-9]'), ''))
            .where((d) => d.isNotEmpty)
            .join(' | ');
        setState(() {
          _debugFrameCount++;
          _debugRawLines = rawLines;
          _debugDigitsFound = allDigits.isEmpty ? '' : allDigits;
        });
        // print("\n========== FRAME $_debugFrameCount ==========");
        // print(rawLines);
        // print("\n=============================================");
      }

      if (_isDisposed || !mounted) return;

      if (results.isNotEmpty) {
        _scanCount = 0;
        // print('\n🎉 Found ${results.length} voucher(s) in frame');

        int savedCount = 0;
        int duplicateCount = 0;

        for (String scannedText in results) {
          if (_isDisposed || !mounted) break;

          // print('\nProcessing voucher: $scannedText');

          final isDuplicate = await _databaseService.isDuplicate(
            scannedText,
            _deviceId,
          );

          if (_isDisposed || !mounted) break;

          if (isDuplicate) {
            // print('⚠️  Duplicate: $scannedText');
            duplicateCount++;
            await _playErrorSound();
            if (mounted && !_isDisposed) {
              setState(() => _duplicateCount++);
            }
            // _showDuplicateDialog(scannedText);
          } else {
            // print('✅ New voucher: $scannedText');

            final scanResult = ScanResult(
              id: '',
              deviceId: _deviceId,
              templateId: widget.template.id,
              templateName: widget.template.name,
              scannedText: scannedText,
              scannedAt: DateTime.now(),
            );

            final saved = await _databaseService.saveScanResult(scanResult);
            if (_isDisposed || !mounted) break;

            if (saved) {
              savedCount++;
              await _playBeepSound();
              if (mounted && !_isDisposed) {
                setState(() {
                  _totalScanned++;
                  _lastScannedText = scannedText;
                });
              }
              _showMessage('✅ Tersimpan: $scannedText', duration: 2);
            } else {
              _showMessage('Gagal menyimpan: $scannedText', isError: true);
            }
          }

          await Future.delayed(const Duration(milliseconds: 500));
        }

        if (results.length > 1) {
          String summary = 'Scan selesai:\n';
          if (savedCount > 0) summary += '✅ $savedCount tersimpan';
          if (duplicateCount > 0) {
            if (savedCount > 0) summary += '\n';
            summary += '⚠️  $duplicateCount duplikat';
          }
          _showMessage(summary, duration: 3);
        }

        if (savedCount > 0) {
          _showSuccessOverlay(results.last);
        }
      } else {
        // No vouchers detected
        _scanCount++;
        if (_scanCount >= _maxFailedAttempts) {
          // _stopAutoScan();
          if (mounted && !_isDisposed) {
            _showMessage(
              'Tidak dapat membaca voucher. Pastikan lighting cukup dan voucher jelas.',
              isError: true,
              duration: 3,
            );
          }
          _scanCount = 0;
        }
      }
    } catch (e) {
      print('Error processing frame: $e');
      if (_isDisposed || !mounted) return;

      _scanCount++;
      if (_scanCount >= _maxFailedAttempts) {
        _stopAutoScan();
        if (mounted && !_isDisposed) {
          _showMessage('Terlalu banyak error. Auto-scan dihentikan.',
              isError: true);
        }
        _scanCount = 0;
      }
    } finally {
      if (mounted && !_isDisposed) {
        setState(() => _isProcessing = false);
      }
    }
  }

  // ── UI HELPERS (unchanged) ─────────────────────────────────────

  void _showSuccessOverlay(String text) {
    if (_isDisposed || !mounted) return;
    setState(() => _lastScannedText = text);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && !_isDisposed) {
        setState(() => _lastScannedText = null);
      }
    });
  }

  // void _showDuplicateDialog(String text) {
  //   if (_isDisposed || !mounted) return;

  //   showDialog(
  //     context: context,
  //     barrierDismissible: true,
  //     builder: (context) => AlertDialog(
  //       backgroundColor: Colors.orange[50],
  //       title: const Row(
  //         children: [
  //           Icon(Icons.warning_amber, color: Colors.orange, size: 32),
  //           SizedBox(width: 12),
  //           Text('Voucher Duplicate'),
  //         ],
  //       ),
  //       content: Column(
  //         mainAxisSize: MainAxisSize.min,
  //         crossAxisAlignment: CrossAxisAlignment.start,
  //         children: [
  //           const Text(
  //             'Voucher ini sudah pernah di-scan:',
  //             style: TextStyle(fontWeight: FontWeight.bold),
  //           ),
  //           const SizedBox(height: 12),
  //           Container(
  //             padding: const EdgeInsets.all(12),
  //             decoration: BoxDecoration(
  //               color: Colors.white,
  //               borderRadius: BorderRadius.circular(8),
  //               border: Border.all(color: Colors.orange[300]!),
  //             ),
  //             child: Text(
  //               text,
  //               style: const TextStyle(
  //                 fontSize: 16,
  //                 fontWeight: FontWeight.bold,
  //                 fontFamily: 'monospace',
  //               ),
  //             ),
  //           ),
  //           const SizedBox(height: 8),
  //           const Text(
  //             'Data tidak akan disimpan lagi.',
  //             style: TextStyle(fontSize: 12, color: Colors.grey),
  //           ),
  //         ],
  //       ),
  //       actions: [
  //         TextButton(
  //           onPressed: () => Navigator.of(context).pop(),
  //           child: const Text('OK'),
  //         ),
  //       ],
  //     ),
  //   );

  //   Future.delayed(const Duration(seconds: 3), () {
  //     if (mounted && Navigator.of(context).canPop()) {
  //       Navigator.of(context).pop();
  //     }
  //   });
  // }

  Future<void> _playBeepSound() async {
    try {
      await _audioPlayer.play(AssetSource('sounds/beep.wav'));
    } catch (e) {
      print('Error playing sound: $e');
    }
  }

  Future<void> _playErrorSound() async {
    try {
      await _audioPlayer.play(AssetSource('sounds/beep.wav'));
      await Future.delayed(const Duration(milliseconds: 300));
      await _audioPlayer.play(AssetSource('sounds/beep.wav'));
    } catch (e) {
      print('Error playing sound: $e');
    }
  }

  void _showMessage(String message, {bool isError = false, int duration = 3}) {
    if (_isDisposed || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red : Colors.green,
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: duration),
      ),
    );
  }

  void _handleBack() {
    _stopAutoScan();
    if (mounted && !_isDisposed) {
      // Kembalikan jumlah data yang berhasil disimpan.
      // Jika > 0, home_screen akan otomatis reload history.
      Navigator.of(context).pop(_totalScanned);
    }
  }

  // ── BUILD (unchanged UI) ───────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        _stopAutoScan();
        // Return _totalScanned ke home_screen agar history ter-reload otomatis
        Navigator.of(context).pop(_totalScanned);
        return false; // false karena kita sudah pop manual di atas
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.template.name,
                style: const TextStyle(fontSize: 16),
              ),
              Text(
                _isScanning
                    ? '🟢 Scanning... ($_totalScanned saved${_duplicateCount > 0 ? ", $_duplicateCount dup" : ""})'
                    : '⏸️ Paused',
                style: TextStyle(
                  fontSize: 11,
                  color: _isScanning ? Colors.greenAccent : Colors.grey,
                ),
              ),
            ],
          ),
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: _handleBack,
          ),
          actions: [
            // Debug toggle button
            IconButton(
              icon: Icon(
                Icons.bug_report,
                color: _debugMode ? Colors.yellowAccent : Colors.white54,
              ),
              onPressed: () => setState(() => _debugMode = !_debugMode),
              tooltip: 'Debug Mode',
            ),
            IconButton(
              icon: Icon(_isScanning ? Icons.pause_circle : Icons.play_circle),
              onPressed: _toggleAutoScan,
              tooltip: _isScanning ? 'Pause Scan' : 'Resume Scan',
            ),
          ],
        ),
        body: _isInitialized
            ? Column(
                children: [
                  Expanded(
                    child: Stack(
                      children: [
                        // Camera Preview
                        SizedBox.expand(
                          child: CameraPreview(_cameraController!),
                        ),

                        // Scan frame guide
                        Center(
                          child: Container(
                            width: MediaQuery.of(context).size.width * 0.90,
                            height: 120,
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: _isScanning
                                    ? Colors.greenAccent
                                    : Colors.white,
                                width: 3,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.crop_free,
                                  color: _isScanning
                                      ? Colors.greenAccent
                                      : Colors.white,
                                  size: 48,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Posisikan voucher di sini',
                                  style: TextStyle(
                                    color: _isScanning
                                        ? Colors.greenAccent
                                        : Colors.white,
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Dapat detect multiple voucher',
                                  style: TextStyle(
                                    color: _isScanning
                                        ? Colors.greenAccent.withOpacity(0.7)
                                        : Colors.white70,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Processing indicator
                        if (_isProcessing)
                          Container(
                            color: Colors.black54,
                            child: const Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                      color: Colors.white),
                                  SizedBox(height: 16),
                                  Text(
                                    'Memproses...',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        // Success notification
                        if (_lastScannedText != null)
                          Positioned(
                            top: 20,
                            left: 20,
                            right: 20,
                            child: Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.green,
                                borderRadius: BorderRadius.circular(12),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withOpacity(0.3),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.check_circle,
                                    color: Colors.white,
                                    size: 32,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Berhasil!',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 16,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          _lastScannedText!,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        // Scanning indicator
                        // if (_isScanning && !_isProcessing)
                        //   Positioned(
                        //     bottom: 100,
                        //     left: 0,
                        //     right: 0,
                        //     child: Center(
                        //       child: Container(
                        //         padding: const EdgeInsets.symmetric(
                        //           horizontal: 24,
                        //           vertical: 12,
                        //         ),
                        //         decoration: BoxDecoration(
                        //           color: Colors.green.withOpacity(0.9),
                        //           borderRadius: BorderRadius.circular(24),
                        //         ),
                        //         child: const Row(
                        //           mainAxisSize: MainAxisSize.min,
                        //           children: [
                        //             SizedBox(
                        //               width: 16,
                        //               height: 16,
                        //               child: CircularProgressIndicator(
                        //                 strokeWidth: 2,
                        //                 valueColor:
                        //                     AlwaysStoppedAnimation<Color>(
                        //                   Colors.white,
                        //                 ),
                        //               ),
                        //             ),
                        //             SizedBox(width: 12),
                        //             Text(
                        //               'Auto-Scanning...',
                        //               style: TextStyle(
                        //                 color: Colors.white,
                        //                 fontWeight: FontWeight.bold,
                        //               ),
                        //             ),
                        //           ],
                        //         ),
                        //       ),
                        //     ),
                        //   ),

                        // ── DEBUG OVERLAY ──────────────────────────
                        if (_debugMode)
                          Positioned(
                            bottom: 0,
                            left: 0,
                            right: 0,
                            child: Container(
                              constraints: const BoxConstraints(maxHeight: 260),
                              color: Colors.black.withOpacity(0.82),
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // Header row
                                  Row(
                                    children: [
                                      const Icon(Icons.bug_report,
                                          color: Colors.yellowAccent, size: 14),
                                      const SizedBox(width: 6),
                                      Text(
                                        'DEBUG — Frame #$_debugFrameCount',
                                        style: const TextStyle(
                                          color: Colors.yellowAccent,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const Spacer(),
                                      // Digits found badge
                                      if (_debugDigitsFound.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color:
                                                Colors.green.withOpacity(0.8),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: Text(
                                            'digits: $_debugDigitsFound',
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 10,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const Divider(
                                      color: Colors.white24, height: 8),
                                  // Raw lines list
                                  if (_debugRawLines.isEmpty)
                                    const Text(
                                      '— tidak ada teks terdeteksi —',
                                      style: TextStyle(
                                          color: Colors.white38, fontSize: 11),
                                    )
                                  else
                                    ..._debugRawLines.map(
                                      (line) => Padding(
                                        padding:
                                            const EdgeInsets.only(bottom: 3),
                                        child: Text(
                                          line,
                                          style: TextStyle(
                                            color: _looksLikeVoucher(line)
                                                ? Colors.greenAccent
                                                : Colors.white70,
                                            fontSize: 11,
                                            fontFamily: 'monospace',
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),

                  // Bottom control panel
                  Container(
                    padding: const EdgeInsets.all(20),
                    color: Colors.black,
                    child: Column(
                      children: [
                        // Statistics
                        if (_totalScanned > 0 || _duplicateCount > 0)
                          Container(
                            padding: const EdgeInsets.all(12),
                            margin: const EdgeInsets.only(bottom: 12),
                            decoration: BoxDecoration(
                              color: Colors.grey[900],
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceAround,
                              children: [
                                Column(
                                  children: [
                                    Text(
                                      '$_totalScanned',
                                      style: const TextStyle(
                                        color: Colors.greenAccent,
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const Text(
                                      'Tersimpan',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                                if (_duplicateCount > 0)
                                  Column(
                                    children: [
                                      Text(
                                        '$_duplicateCount',
                                        style: const TextStyle(
                                          color: Colors.orange,
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const Text(
                                        'Duplikat',
                                        style: TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),

                        // Template info
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.grey[900],
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline,
                                color: Colors.white70,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Pola: ${widget.template.pattern}',
                                  style: const TextStyle(
                                    color: Colors.white70,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Control buttons
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: _handleBack,
                                icon: const Icon(Icons.arrow_back, size: 20),
                                label: const Text('Kembali'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.grey[800],
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: ElevatedButton.icon(
                                onPressed: _toggleAutoScan,
                                icon: Icon(
                                  _isScanning ? Icons.pause : Icons.play_arrow,
                                  size: 20,
                                ),
                                label: Text(_isScanning ? 'Pause' : 'Resume'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _isScanning
                                      ? Colors.orange
                                      : Colors.green,
                                  foregroundColor: Colors.white,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              )
            : const Center(
                child: CircularProgressIndicator(color: Colors.white),
              ),
      ),
    );
  }

  // ── DISPOSE ───────────────────────────────────────────────────

  @override
  void dispose() {
    _isDisposed = true;

    // ✅ CHANGED: Stop the stream (no Timer to cancel anymore)
    try {
      if (_cameraController != null &&
          _cameraController!.value.isStreamingImages) {
        _cameraController!.stopImageStream();
      }
    } catch (_) {}

    _cameraController?.dispose();
    _ocrService.dispose();
    _audioPlayer.dispose();

    super.dispose();
  }
}
