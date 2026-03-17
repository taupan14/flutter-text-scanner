import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/activation_code.dart';
import 'dart:io' show Platform;
import 'package:device_info_plus/device_info_plus.dart';

class ActivationService {
  final SupabaseClient _supabase = Supabase.instance.client;
  static const String _activationKey = 'activation_status';
  static const String _expiryDateKey = 'expiry_date';
  static const String _deviceIdKey = 'device_id';

  Future<String> getDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    String? deviceId = prefs.getString(_deviceIdKey);

    if (deviceId == null) {
      final deviceInfo = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final androidInfo = await deviceInfo.androidInfo;
        deviceId = androidInfo.id;
      } else {
        deviceId = DateTime.now().millisecondsSinceEpoch.toString();
      }
      await prefs.setString(_deviceIdKey, deviceId);
    }

    return deviceId;
  }

  Future<bool> isActivated() async {
    final prefs = await SharedPreferences.getInstance();
    final isActivated = prefs.getBool(_activationKey) ?? false;

    if (!isActivated) return false;

    final expiryDateString = prefs.getString(_expiryDateKey);
    if (expiryDateString == null) return false;

    final expiryDate = DateTime.parse(expiryDateString);
    if (DateTime.now().isAfter(expiryDate)) {
      await clearActivation();
      return false;
    }

    return true;
  }

  Future<Map<String, dynamic>> activateCode(String code) async {
    try {
      // Cari kode aktivasi
      final response = await _supabase
          .from('activation_codes')
          .select()
          .eq('code', code.toUpperCase())
          .single();

      final activationCode = ActivationCode.fromJson(response);

      // Validasi
      if (activationCode.isUsed) {
        return {'success': false, 'message': 'Kode aktivasi sudah digunakan'};
      }

      if (activationCode.isExpired()) {
        return {'success': false, 'message': 'Kode aktivasi sudah expired'};
      }

      // Update status kode aktivasi
      final deviceId = await getDeviceId();
      await _supabase.from('activation_codes').update({
        'is_used': true,
        'device_id': deviceId,
        'activated_at': DateTime.now().toIso8601String(),
      }).eq('code', code.toUpperCase());

      // Simpan status aktivasi lokal
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_activationKey, true);
      await prefs.setString(
          _expiryDateKey, activationCode.expiryDate.toIso8601String());

      return {
        'success': true,
        'message': 'Aktivasi berhasil',
        'expiryDate': activationCode.expiryDate,
      };
    } catch (e) {
      return {'success': false, 'message': 'Kode aktivasi tidak valid'};
    }
  }

  Future<void> clearActivation() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_activationKey);
    await prefs.remove(_expiryDateKey);
  }

  Future<DateTime?> getExpiryDate() async {
    final prefs = await SharedPreferences.getInstance();
    final expiryDateString = prefs.getString(_expiryDateKey);
    if (expiryDateString == null) return null;
    return DateTime.parse(expiryDateString);
  }
}
