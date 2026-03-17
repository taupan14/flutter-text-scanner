class Template {
  final String id;
  final String name;
  final int digitCount;
  final int spaceCount;
  final String pattern;

  Template({
    required this.id,
    required this.name,
    required this.digitCount,
    required this.spaceCount,
    required this.pattern,
  });

  factory Template.fromJson(Map<String, dynamic> json) {
    return Template(
      id: json['id'],
      name: json['name'],
      digitCount: json['digit_count'],
      spaceCount: json['space_count'],
      pattern: json['pattern'],
    );
  }
}
