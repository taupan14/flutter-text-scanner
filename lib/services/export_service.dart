// import 'package:path_provider/path_provider.dart';
// import 'dart:io';
// import '../models/scan_result.dart';
// import 'package:intl/intl.dart';

// class ExportService {
//   /// Nama subfolder di dalam Downloads
//   static const String _outputFolder = 'ocr_voucher';

//   Future<String> exportToCsv(List<ScanResult> results) async {
//     try {
//       print('========== EXPORT TO CSV ==========');
//       print('Total results to export: ${results.length}');

//       // Step 1: Build CSV content
//       print('Step 1: Building CSV content...');
//       StringBuffer csvContent = StringBuffer();

//       // Add data rows (separate columns with apostrophe at end)
//       for (int i = 0; i < results.length; i++) {
//         final result = results[i];

//         try {
//           // Column 1: Date (dd/MM/yyyy)
//           String dateStr;
//           try {
//             dateStr = DateFormat('dd/MM/yyyy').format(result.scannedAt);
//           } catch (e) {
//             dateStr = '-';
//           }

//           // Column 2: Voucher Code (WITHOUT SPACES + APOSTROPHE at end)
//           String voucherCode = result.scannedText;
//           voucherCode = voucherCode.replaceAll(' ', ''); // Remove all spaces
//           voucherCode = voucherCode + "'"; // Add apostrophe at end

//           // Add CSV row with SEPARATE columns using semicolon separator
//           // This ensures date and voucher are in different columns when opened in Excel
//           csvContent.writeln('$dateStr;$voucherCode');

//           if ((i + 1) % 10 == 0) {
//             print('  Progress: ${i + 1}/${results.length} rows');
//           }
//         } catch (e) {
//           print('ERROR adding row ${i + 1}: $e');
//         }
//       }

//       print('✅ CSV content built (${results.length} rows)');

//       // Step 2: Get save directory (Downloads/ocr_voucher/)
//       print('Step 2: Getting save directory...');
//       final directory = await _getOutputDirectory();
//       print('Save directory: ${directory.path}');

//       // Step 3: Create filename
//       final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
//       final fileName = 'scan_results_$timestamp.csv';
//       final filePath = '${directory.path}/$fileName';
//       print('File path: $filePath');

//       // Step 4: Save CSV file
//       print('Step 4: Saving CSV file...');
//       final file = File(filePath);
//       await file.writeAsString(csvContent.toString());
//       print('✅ File saved successfully');

//       // Step 5: Verify file exists
//       if (await file.exists()) {
//         final fileSize = await file.length();
//         print('✅ File verified: $fileSize bytes');
//         print('=====================================');
//         return filePath;
//       } else {
//         print('ERROR: File not found after save');
//         throw Exception('File tidak ditemukan setelah disimpan');
//       }
//     } catch (e, stackTrace) {
//       print('=====================================');
//       print('❌ EXPORT ERROR:');
//       print('Error: $e');
//       print('Stack trace: $stackTrace');
//       print('=====================================');
//       rethrow;
//     }
//   }

//   /// Menyimpan ke Downloads/ocr_voucher/
//   /// Fallback ke app-specific directory jika Downloads tidak tersedia.
//   Future<Directory> _getOutputDirectory() async {
//     // Coba akses folder Downloads publik di Android
//     // Path standar Android: /storage/emulated/0/Download
//     try {
//       const downloadsPath = '/storage/emulated/0/Download';
//       final downloadsDir = Directory(downloadsPath);

//       if (await downloadsDir.exists()) {
//         final targetDir = Directory('$downloadsPath/$_outputFolder');

//         if (!await targetDir.exists()) {
//           await targetDir.create(recursive: true);
//           print('Created directory: ${targetDir.path}');
//         }

//         print('Using Downloads/$_outputFolder directory');
//         return targetDir;
//       }
//     } catch (e) {
//       print('Downloads directory not accessible: $e');
//     }

//     // Fallback 1: getExternalStorageDirectory (app-specific external)
//     try {
//       final appDir = await getExternalStorageDirectory();

//       if (appDir != null) {
//         // Naik ke root external storage, lalu masuk ke Download/ocr_voucher
//         // Contoh path: /storage/emulated/0/Android/data/<pkg>/files
//         // Naik 4 level -> /storage/emulated/0
//         final externalRoot = appDir.parent.parent.parent.parent;
//         final targetDir =
//             Directory('${externalRoot.path}/Download/$_outputFolder');

//         if (await externalRoot.exists()) {
//           if (!await targetDir.exists()) {
//             await targetDir.create(recursive: true);
//             print('Created directory: ${targetDir.path}');
//           }
//           print('Using external Download/$_outputFolder directory');
//           return targetDir;
//         }

//         // Jika root tidak bisa diakses, simpan di app-specific external
//         final fallbackDir = Directory('${appDir.path}/$_outputFolder');
//         if (!await fallbackDir.exists()) {
//           await fallbackDir.create(recursive: true);
//         }
//         print('Using app-specific external/$_outputFolder directory');
//         return fallbackDir;
//       }
//     } catch (e) {
//       print('External storage error: $e');
//     }

//     // Fallback 2: internal app documents directory
//     print('Using internal app documents as last fallback');
//     final appDocDir = await getApplicationDocumentsDirectory();
//     final fallbackDir = Directory('${appDocDir.path}/$_outputFolder');
//     if (!await fallbackDir.exists()) {
//       await fallbackDir.create(recursive: true);
//     }
//     return fallbackDir;
//   }

//   Future<List<String>> getExportedFiles() async {
//     try {
//       final directory = await _getOutputDirectory();
//       final dir = Directory(directory.path);

//       if (!await dir.exists()) {
//         return [];
//       }

//       final files = await dir
//           .list()
//           .where((entity) =>
//               entity is File &&
//               entity.path.endsWith('.csv') &&
//               entity.path.contains('scan_results_'))
//           .map((entity) => entity.path)
//           .toList();

//       return files;
//     } catch (e) {
//       print('Error getting exported files: $e');
//       return [];
//     }
//   }
// }

import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../models/scan_result.dart';
import 'package:intl/intl.dart';

class ExportService {
  Future<String> exportToCsv(List<ScanResult> results) async {
    try {
      // print('========== EXPORT TO CSV ==========');
      // print('Total results to export: ${results.length}');

      // Step 1: Build CSV content
      print('Step 1: Building CSV content...');
      StringBuffer csvContent = StringBuffer();

      // Add data rows (separate columns with apostrophe at end)
      for (int i = 0; i < results.length; i++) {
        final result = results[i];

        try {
          // Column 1: Date (dd/MM/yyyy)
          String dateStr;
          try {
            dateStr = DateFormat('dd/MM/yyyy').format(result.scannedAt);
          } catch (e) {
            dateStr = '-';
          }

          // Column 2: Voucher Code (WITHOUT SPACES + APOSTROPHE at end)
          String voucherCode = result.scannedText;
          voucherCode = voucherCode.replaceAll(' ', ''); // Remove all spaces
          voucherCode = voucherCode + "'"; // Add apostrophe at end

          // Add CSV row with SEPARATE columns using semicolon separator
          // This ensures date and voucher are in different columns when opened in Excel
          csvContent.writeln('$dateStr;$voucherCode');

          if ((i + 1) % 10 == 0) {
            print('  Progress: ${i + 1}/${results.length} rows');
          }
        } catch (e) {
          // print('ERROR adding row ${i + 1}: $e');
        }
      }

      // print('✅ CSV content built (${results.length} rows)');

      // Step 2: Get save directory
      print('Step 2: Getting save directory...');
      final directory = await _getAppSpecificDirectory();
      print('Save directory: ${directory.path}');

      // Step 3: Create filename
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final fileName = 'scan_results_$timestamp.csv';
      final filePath = '${directory.path}/$fileName';
      print('File path: $filePath');

      // Step 4: Save CSV file
      print('Step 4: Saving CSV file...');
      final file = File(filePath);
      await file.writeAsString(csvContent.toString());
      print('✅ File saved successfully');

      // Step 5: Verify file exists
      if (await file.exists()) {
        final fileSize = await file.length();
        print('✅ File verified: $fileSize bytes');
        // print('CSV format: date;vouchercode\'');
        print('=====================================');
        return filePath;
      } else {
        print('ERROR: File not found after save');
        throw Exception('File tidak ditemukan setelah disimpan');
      }
    } catch (e, stackTrace) {
      print('=====================================');
      print('❌ EXPORT ERROR:');
      print('Error: $e');
      print('Stack trace: $stackTrace');
      print('=====================================');
      rethrow;
    }
  }

  /// ALWAYS use app-specific directory - no permission needed!
  Future<Directory> _getAppSpecificDirectory() async {
    try {
      final appDir = await getExternalStorageDirectory();

      if (appDir != null) {
        final documentsDir = Directory('${appDir.path}/Documents');

        if (!await documentsDir.exists()) {
          await documentsDir.create(recursive: true);
          print('Created Documents directory: ${documentsDir.path}');
        }

        print('Using app-specific Documents directory');
        return documentsDir;
      }

      print('External storage not available, using app documents');
      return await getApplicationDocumentsDirectory();
    } catch (e) {
      print('Error getting app directory: $e');
      return await getApplicationDocumentsDirectory();
    }
  }

  Future<List<String>> getExportedFiles() async {
    try {
      final directory = await _getAppSpecificDirectory();
      final dir = Directory(directory.path);

      if (!await dir.exists()) {
        return [];
      }

      final files = await dir
          .list()
          .where((entity) =>
              entity is File &&
              entity.path.endsWith('.csv') &&
              entity.path.contains('scan_results_'))
          .map((entity) => entity.path)
          .toList();

      return files;
    } catch (e) {
      print('Error getting exported files: $e');
      return [];
    }
  }
}
