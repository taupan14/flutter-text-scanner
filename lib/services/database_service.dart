import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/template.dart';
import '../models/scan_result.dart';

class DatabaseService {
  final SupabaseClient _supabase = Supabase.instance.client;

  // Template Methods
  Future<List<Template>> getTemplates() async {
    try {
      final response = await _supabase.from('templates').select().order('name');

      return (response as List).map((json) => Template.fromJson(json)).toList();
    } catch (e) {
      print('Error fetching templates: $e');
      return [];
    }
  }

  // Check if voucher code already exists (duplicate detection)
  Future<bool> isDuplicate(String scannedText, String deviceId) async {
    try {
      final response = await _supabase
          .from('scan_results')
          .select()
          .eq('device_id', deviceId)
          .eq('scanned_text', scannedText)
          .limit(1);

      return (response as List).isNotEmpty;
    } catch (e) {
      print('Error checking duplicate: $e');
      return false;
    }
  }

  // Scan Result Methods
  Future<bool> saveScanResult(ScanResult result) async {
    try {
      await _supabase.from('scan_results').insert(result.toJson());
      return true;
    } catch (e) {
      print('Error saving scan result: $e');
      return false;
    }
  }

  Future<List<ScanResult>> getScanResults(String deviceId) async {
    try {
      final response = await _supabase
          .from('scan_results')
          .select()
          .eq('device_id', deviceId)
          .order('scanned_at', ascending: false);

      return (response as List)
          .map((json) => ScanResult.fromJson(json))
          .toList();
    } catch (e) {
      print('Error fetching scan results: $e');
      return [];
    }
  }

  Future<bool> deleteScanResult(String id) async {
    try {
      await _supabase.from('scan_results').delete().eq('id', id);
      return true;
    } catch (e) {
      print('Error deleting scan result: $e');
      return false;
    }
  }

  // Delete multiple scan results (loop method)
  Future<bool> deleteScanResults(List<String> ids) async {
    try {
      for (String id in ids) {
        await _supabase.from('scan_results').delete().eq('id', id);
      }
      return true;
    } catch (e) {
      print('Error deleting scan results: $e');
      return false;
    }
  }

  Future<bool> deleteAllScanResults(String deviceId) async {
    try {
      await _supabase.from('scan_results').delete().eq('device_id', deviceId);
      return true;
    } catch (e) {
      print('Error deleting all scan results: $e');
      return false;
    }
  }

  // Get statistics
  Future<Map<String, int>> getStatistics(String deviceId) async {
    try {
      final response = await _supabase
          .from('scan_results')
          .select()
          .eq('device_id', deviceId);

      final results = response as List;

      return {
        'total': results.length,
        'today': results.where((r) {
          final scannedAt = DateTime.parse(r['scanned_at']);
          final now = DateTime.now();
          return scannedAt.year == now.year &&
              scannedAt.month == now.month &&
              scannedAt.day == now.day;
        }).length,
      };
    } catch (e) {
      print('Error getting statistics: $e');
      return {'total': 0, 'today': 0};
    }
  }
}
