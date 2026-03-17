class ScanResult {
  final String id;
  final String deviceId;
  final String? templateId;
  final String? templateName;
  final String scannedText;
  final DateTime scannedAt;

  ScanResult({
    required this.id,
    required this.deviceId,
    this.templateId,
    this.templateName,
    required this.scannedText,
    required this.scannedAt,
  });

  factory ScanResult.fromJson(Map<String, dynamic> json) {
    return ScanResult(
      id: json['id'],
      deviceId: json['device_id'],
      templateId: json['template_id'],
      templateName: json['template_name'],
      scannedText: json['scanned_text'],
      scannedAt: DateTime.parse(json['scanned_at']),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'device_id': deviceId,
      'template_id': templateId,
      'template_name': templateName,
      'scanned_text': scannedText,
    };
  }
}
