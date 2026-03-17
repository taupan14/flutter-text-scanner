import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../models/scan_result.dart';
import 'package:intl/intl.dart';

class ExportService {
  Future<String> exportToExcel(List<ScanResult> results) async {
    try {
      // print('========== EXPORT TO EXCEL ==========');
      // print('Total results to export: ${results.length}');

      // NO PERMISSION CHECK - Just use app-specific storage!
      // print('Step 1: Using app-specific storage (no permission needed)');

      // Step 2: Create Excel file
      // print('Step 2: Creating Excel workbook...');
      final excel = Excel.createExcel();

      Sheet sheet;
      if (excel.sheets.containsKey('Sheet1')) {
        sheet = excel['Sheet1'];
        // print('Using existing Sheet1');
      } else {
        sheet = excel['Scan Results'];
        // print('Created new sheet');
      }

      // print('✅ Workbook created');

      // Step 3: Add headers with styling (ONLY 2 COLUMNS)
      // print('Step 3: Adding headers...');
      final headers = ['Tanggal', 'Kode Voucher'];

      for (int i = 0; i < headers.length; i++) {
        final cell =
            sheet.cell(CellIndex.indexByColumnRow(columnIndex: i, rowIndex: 0));
        cell.value = TextCellValue(headers[i]);

        cell.cellStyle = CellStyle(
          bold: true,
          fontSize: 12,
          backgroundColorHex: '#4CAF50',
          fontColorHex: '#FFFFFF',
        );
      }
      // print('✅ Headers added');

      // Step 4: Add data rows (ONLY 2 COLUMNS)
      // print('Step 4: Adding data rows...');
      for (int i = 0; i < results.length; i++) {
        final result = results[i];
        final rowIndex = i + 1;

        try {
          // Column 0: Date (dd/MM/yyyy)
          try {
            final dateStr = DateFormat('dd/MM/yyyy').format(result.scannedAt);
            final cellDate = sheet.cell(
                CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex));
            cellDate.value = TextCellValue(dateStr);
          } catch (e) {
            final cellDate = sheet.cell(
                CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: rowIndex));
            cellDate.value = const TextCellValue('-');
          }

          // Column 1: Voucher Code (WITHOUT SPACES)
          String voucherCode = result.scannedText;
          // Remove all spaces
          voucherCode = voucherCode.replaceAll(' ', '');

          final cellVoucher = sheet.cell(
              CellIndex.indexByColumnRow(columnIndex: 1, rowIndex: rowIndex));
          cellVoucher.value = TextCellValue(voucherCode);

          if ((i + 1) % 10 == 0) {
            // print('  Progress: ${i + 1}/${results.length} rows');
          }
        } catch (e) {
          // print('ERROR adding row ${i + 1}: $e');
        }
      }
      // print('✅ All data rows added (${results.length} rows)');

      // Step 5: Get save directory - ALWAYS use app-specific storage
      // print('Step 5: Getting save directory...');
      final directory = await _getAppSpecificDirectory();
      // print('Save directory: ${directory.path}');

      // Step 6: Create filename
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final fileName = 'scan_results_$timestamp.xlsx';
      final filePath = '${directory.path}/$fileName';
      // print('File path: $filePath');

      // Step 7: Save file
      // print('Step 7: Saving Excel file...');
      final fileBytes = excel.save();

      if (fileBytes == null) {
        // print('ERROR: Failed to generate Excel bytes');
        throw Exception('Gagal membuat file Excel');
      }
      // print('Excel bytes generated: ${fileBytes.length} bytes');

      final file = File(filePath);
      await file.writeAsBytes(fileBytes);
      // print('✅ File saved successfully');

      // Step 8: Verify file exists
      if (await file.exists()) {
        final fileSize = await file.length();
        print('✅ File verified: $fileSize bytes');
        // print('=====================================');
        return filePath;
      } else {
        // print('ERROR: File not found after save');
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
      // Try external storage directory first (app-specific)
      final appDir = await getExternalStorageDirectory();

      if (appDir != null) {
        // Create Documents folder in app-specific storage
        final documentsDir = Directory('${appDir.path}/Documents');

        if (!await documentsDir.exists()) {
          await documentsDir.create(recursive: true);
          print('Created Documents directory: ${documentsDir.path}');
        }

        print('Using app-specific Documents directory');
        return documentsDir;
      }

      // Fallback to app documents directory
      print('External storage not available, using app documents');
      return await getApplicationDocumentsDirectory();
    } catch (e) {
      print('Error getting app directory: $e');
      // Final fallback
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
              entity.path.endsWith('.xlsx') &&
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
