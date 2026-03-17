import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:camera/camera.dart';
import 'dart:typed_data';
import 'dart:ui' show Size;
import '../models/template.dart';

class OCRService {
  final TextRecognizer _textRecognizer = TextRecognizer();

  // ─────────────────────────────────────────────────────────────
  // PUBLIC API
  // ─────────────────────────────────────────────────────────────

  /// Debug only: returns every raw line detected by ML Kit, NO filtering.
  Future<List<String>> getRawLines(CameraImage frame) async {
    try {
      final inputImage = _cameraImageToInputImage(frame);
      if (inputImage == null)
        return ['[format tidak didukung: ${frame.format.group}]'];

      final RecognizedText recognizedText =
          await _textRecognizer.processImage(inputImage);

      final lines = <String>[];
      for (var block in recognizedText.blocks) {
        for (var line in block.lines) {
          final text = line.text.trim();
          if (text.isNotEmpty) lines.add(text);
        }
      }
      return lines;
    } catch (e) {
      return ['[error: $e]'];
    }
  }

  /// Process a raw [CameraImage] frame directly — NO file I/O, NO temp files.
  Future<List<String>> processFrame(
      CameraImage frame, Template template) async {
    try {
      final inputImage = _cameraImageToInputImage(frame);
      if (inputImage == null) return [];

      final RecognizedText recognizedText =
          await _textRecognizer.processImage(inputImage);

      return _extractAllValidVouchers(recognizedText, template);
    } catch (e) {
      print('Error processing frame: $e');
      return [];
    }
  }

  /// Legacy: process XFile (gallery / manual capture) tanpa temp file.
  Future<List<String>> processImage(XFile imageFile, Template template) async {
    try {
      final inputImage = InputImage.fromFilePath(imageFile.path);
      final RecognizedText recognizedText =
          await _textRecognizer.processImage(inputImage);
      return _extractAllValidVouchers(recognizedText, template);
    } catch (e) {
      print('Error processing image: $e');
      return [];
    }
  }

  // ─────────────────────────────────────────────────────────────
  // CAMERA IMAGE → InputImage
  // ─────────────────────────────────────────────────────────────

  InputImage? _cameraImageToInputImage(CameraImage frame) {
    final group = frame.format.group;

    // ── iOS: bgra8888 — single plane ─────────────────────────────
    if (group == ImageFormatGroup.bgra8888) {
      return InputImage.fromBytes(
        bytes: frame.planes.first.bytes,
        metadata: InputImageMetadata(
          size: Size(frame.width.toDouble(), frame.height.toDouble()),
          rotation: InputImageRotation.rotation0deg,
          format: InputImageFormat.bgra8888,
          bytesPerRow: frame.planes.first.bytesPerRow,
        ),
      );
    }

    // ── Android: yuv420 / nv21 — konversi ke NV21 ────────────────
    if (group == ImageFormatGroup.yuv420 || group == ImageFormatGroup.nv21) {
      final nv21 = _yuv420toNv21(frame);
      if (nv21 == null) return null;

      return InputImage.fromBytes(
        bytes: nv21,
        metadata: InputImageMetadata(
          size: Size(frame.width.toDouble(), frame.height.toDouble()),
          rotation: InputImageRotation.rotation0deg,
          format: InputImageFormat.nv21,
          bytesPerRow: frame.width,
        ),
      );
    }

    print('Unsupported camera format: $group');
    return null;
  }

  /// Konversi YUV420 (3 planes) → NV21 (Y + VU interleaved).
  /// NV21 adalah format paling stabil untuk ML Kit di Android.
  Uint8List? _yuv420toNv21(CameraImage frame) {
    try {
      final yPlane = frame.planes[0];
      final uPlane = frame.planes[1];
      final vPlane = frame.planes[2];

      final int width = frame.width;
      final int height = frame.height;
      final int uvRowStride = uPlane.bytesPerRow;
      final int uvPixelStride = uPlane.bytesPerPixel ?? 1;

      final nv21 = Uint8List(width * height + (width * height / 2).round());
      int idx = 0;

      // Copy Y plane
      for (int row = 0; row < height; row++) {
        final rowStart = row * yPlane.bytesPerRow;
        for (int col = 0; col < width; col++) {
          nv21[idx++] = yPlane.bytes[rowStart + col];
        }
      }

      // Interleave V dan U (NV21 = VU, bukan UV)
      final int uvHeight = (height / 2).round();
      final int uvWidth = (width / 2).round();
      for (int row = 0; row < uvHeight; row++) {
        for (int col = 0; col < uvWidth; col++) {
          final int uvIndex = row * uvRowStride + col * uvPixelStride;
          nv21[idx++] = vPlane.bytes[uvIndex]; // V
          nv21[idx++] = uPlane.bytes[uvIndex]; // U
        }
      }

      return nv21;
    } catch (e) {
      print('YUV→NV21 conversion error: $e');
      return null;
    }
  }

  // ─────────────────────────────────────────────────────────────
  // VOUCHER EXTRACTION
  // ─────────────────────────────────────────────────────────────

  List<String> _extractAllValidVouchers(
      RecognizedText recognizedText, Template template) {
    List<VoucherCandidate> candidates = [];

    print('\n========== MULTIPLE VOUCHER DETECTION ==========');
    print('Template: ${template.name} (${template.digitCount} digits)');
    print('Pattern: ${template.pattern}');
    print('================================================\n');

    for (var block in recognizedText.blocks) {
      for (var line in block.lines) {
        String lineText = line.text.trim();

        if (lineText.isEmpty || lineText.length < 10) continue;

        String digits = lineText.replaceAll(RegExp(r'[^0-9]'), '');

        if (digits.length < template.digitCount) continue;

        int totalChars = lineText.replaceAll(RegExp(r'\s'), '').length;
        double digitRatio = digits.length / totalChars;

        if (digitRatio < 0.80) continue;

        double score = _calculateLineQuality(
          digits: digits,
          digitRatio: digitRatio,
          requiredLength: template.digitCount,
          lineText: lineText,
        );

        print('─────────────────────────────────');
        print('Line: "$lineText"');
        print('  Digits: $digits (${digits.length} digits)');
        print('  Ratio: ${(digitRatio * 100).toStringAsFixed(1)}%');
        print('  Score: ${score.toStringAsFixed(2)}');

        if (digits.length >= template.digitCount) {
          String extractedCode = digits.substring(0, template.digitCount);

          if (_isValidVoucherCode(extractedCode, template)) {
            candidates.add(VoucherCandidate(
              code: extractedCode,
              lineText: lineText,
              score: score,
              digitRatio: digitRatio,
            ));
            print('  ✅ Valid voucher found: $extractedCode');
          } else {
            print('  ❌ Invalid voucher pattern');
          }
        } else {
          print('  ❌ Not enough digits');
        }
      }
    }

    print('================================================');
    print('Total valid candidates: ${candidates.length}\n');

    if (candidates.isEmpty) {
      print('❌ No valid vouchers found');
      return [];
    }

    candidates.sort((a, b) => b.score.compareTo(a.score));

    Set<String> seenCodes = {};
    List<String> uniqueVouchers = [];

    for (var candidate in candidates) {
      if (!seenCodes.contains(candidate.code)) {
        seenCodes.add(candidate.code);
        String formatted = _formatDigits(candidate.code, template);
        uniqueVouchers.add(formatted);
        print(
            '✅ ACCEPTED: $formatted (score: ${candidate.score.toStringAsFixed(2)})');
      } else {
        print('⚠️  DUPLICATE: ${candidate.code} (skipped)');
      }
    }

    print('================================================');
    print('🎉 Found ${uniqueVouchers.length} unique voucher(s)');
    print('================================================\n');

    return uniqueVouchers;
  }

  // ─────────────────────────────────────────────────────────────
  // HELPERS
  // ─────────────────────────────────────────────────────────────

  double _calculateLineQuality({
    required String digits,
    required double digitRatio,
    required int requiredLength,
    required String lineText,
  }) {
    double score = 0.0;
    score += digitRatio * 40;

    if (digits.length == requiredLength) {
      score += 30;
    } else if (digits.length > requiredLength) {
      score += 20;
    } else {
      score += 10;
    }

    int nonDigitCount = lineText.replaceAll(RegExp(r'[\s0-9]'), '').length;
    if (nonDigitCount == 0) {
      score += 20;
    } else if (nonDigitCount <= 3) {
      score += 10;
    }

    if (lineText.contains(' ')) score += 10;

    return score;
  }

  bool _isValidVoucherCode(String code, Template template) {
    if (code.length != template.digitCount) return false;
    if (!RegExp(r'^\d+$').hasMatch(code)) return false;
    if (RegExp(r'^(\d)\1+$').hasMatch(code)) return false;

    Set<String> uniqueDigits = code.split('').toSet();
    if (uniqueDigits.length < 3) return false;

    if (_isSequential(code)) return false;

    return true;
  }

  bool _isSequential(String code) {
    int sequentialCount = 0;
    for (int i = 0; i < code.length - 1; i++) {
      int current = int.parse(code[i]);
      int next = int.parse(code[i + 1]);
      if (next == current + 1 || next == current - 1) sequentialCount++;
    }
    return sequentialCount > (code.length * 0.7);
  }

  String _formatDigits(String digits, Template template) {
    if (template.spaceCount == 0) return digits;

    List<String> segments = template.pattern.split('-');
    List<String> result = [];
    int position = 0;

    for (String segment in segments) {
      int length = segment.length;
      if (position + length <= digits.length) {
        result.add(digits.substring(position, position + length));
        position += length;
      }
    }

    return result.join(' ');
  }

  void dispose() {
    _textRecognizer.close();
  }
}

/// Helper class to store voucher candidates
class VoucherCandidate {
  final String code;
  final String lineText;
  final double score;
  final double digitRatio;

  VoucherCandidate({
    required this.code,
    required this.lineText,
    required this.score,
    required this.digitRatio,
  });
}
