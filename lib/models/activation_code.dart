class ActivationCode {
  final String id;
  final String code;
  final DateTime expiryDate;
  final bool isUsed;
  final String? deviceId;
  final DateTime? activatedAt;

  ActivationCode({
    required this.id,
    required this.code,
    required this.expiryDate,
    required this.isUsed,
    this.deviceId,
    this.activatedAt,
  });

  factory ActivationCode.fromJson(Map<String, dynamic> json) {
    return ActivationCode(
      id: json['id'],
      code: json['code'],
      expiryDate: DateTime.parse(json['expiry_date']),
      isUsed: json['is_used'] ?? false,
      deviceId: json['device_id'],
      activatedAt: json['activated_at'] != null
          ? DateTime.parse(json['activated_at'])
          : null,
    );
  }

  bool isExpired() {
    return DateTime.now().isAfter(expiryDate);
  }
}
