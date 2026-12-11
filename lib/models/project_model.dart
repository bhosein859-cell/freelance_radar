class ProjectModel {
  const ProjectModel({
    required this.id,
    required this.title,
    required this.url,
    required this.platform,
    this.description = '',
    this.budget,
    this.postedAt,
  });

  final String id;
  final String title;
  final String url;
  final String platform;
  final String description;
  final String? budget;
  final DateTime? postedAt;

  factory ProjectModel.fromJson(Map<String, dynamic> json) => ProjectModel(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        url: json['url'] as String? ?? '',
        platform: json['platform'] as String? ?? '',
        description: json['description'] as String? ?? '',
        budget: json['budget'] as String?,
        postedAt: DateTime.tryParse(json['postedAt'] as String? ?? ''),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'platform': platform,
        'description': description,
        'budget': budget,
        'postedAt': postedAt?.toIso8601String(),
      };

  ProjectModel copyWith({String? id, String? title, String? url, String? platform,
      String? description, String? budget, DateTime? postedAt}) =>
      ProjectModel(
        id: id ?? this.id,
        title: title ?? this.title,
        url: url ?? this.url,
        platform: platform ?? this.platform,
        description: description ?? this.description,
        budget: budget ?? this.budget,
        postedAt: postedAt ?? this.postedAt,
      );
}
