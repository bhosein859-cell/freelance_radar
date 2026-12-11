/// Data model for a single freelance project listing.
///
/// The model is deliberately storage friendly: every field is JSON
/// serialisable so projects can be cached locally with
/// `shared_preferences` without pulling in a database dependency.
class FreelanceProject {
  const FreelanceProject({
    required this.id,
    required this.sourceKey,
    required this.sourceName,
    required this.title,
    required this.url,
    this.description = '',
    this.budget,
    this.postedAt,
    this.skills = const <String>[],
    this.proposalCount,
    this.isNew = false,
  });

  /// Stable identifier derived from the canonical project URL.
  /// It survives app restarts, so "seen"/"favourite" flags stay attached.
  final String id;

  /// Machine key of the source, e.g. `karlancer`, `ponisha`, `parscoders`.
  final String sourceKey;

  /// Human readable (Persian) source name, e.g. `کارلنسر`.
  final String sourceName;

  final String title;
  final String url;
  final String description;

  /// Budget exactly as shown on the source site, normalised to a single
  /// line. Free-form because every marketplace formats it differently.
  final String? budget;

  /// Normalised publication time (Gregorian). Parsed from Jalali dates or
  /// relative phrases such as «۳ ساعت پیش».
  final DateTime? postedAt;

  final List<String> skills;
  final int? proposalCount;

  /// `true` when this project was first seen during the latest refresh.
  /// Purely presentational: it is not persisted (see `toJson`).
  final bool isNew;

  bool get hasBudget => budget != null && budget!.trim().isNotEmpty;

  bool get hasSkills => skills.isNotEmpty;

  factory FreelanceProject.fromJson(Map<String, dynamic> json) =>
      FreelanceProject(
        id: json['id'] as String? ?? '',
        sourceKey: json['sourceKey'] as String? ?? '',
        sourceName: json['sourceName'] as String? ?? json['platform'] as String? ?? '',
        title: json['title'] as String? ?? '',
        url: json['url'] as String? ?? '',
        description: json['description'] as String? ?? '',
        budget: json['budget'] as String?,
        postedAt: DateTime.tryParse(json['postedAt'] as String? ?? ''),
        skills: (json['skills'] as List<dynamic>? ?? const <dynamic>[])
            .map((skill) => skill.toString())
            .toList(growable: false),
        proposalCount: json['proposalCount'] is int
            ? json['proposalCount'] as int
            : int.tryParse('${json['proposalCount']}'),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'sourceKey': sourceKey,
        'sourceName': sourceName,
        // Legacy key kept so previously stored payloads keep loading.
        'platform': sourceName,
        'title': title,
        'url': url,
        'description': description,
        'budget': budget,
        'postedAt': postedAt?.toIso8601String(),
        'skills': skills,
        'proposalCount': proposalCount,
      };

  FreelanceProject copyWith({
    String? id,
    String? sourceKey,
    String? sourceName,
    String? title,
    String? url,
    String? description,
    String? budget,
    DateTime? postedAt,
    List<String>? skills,
    int? proposalCount,
    bool? isNew,
  }) =>
      FreelanceProject(
        id: id ?? this.id,
        sourceKey: sourceKey ?? this.sourceKey,
        sourceName: sourceName ?? this.sourceName,
        title: title ?? this.title,
        url: url ?? this.url,
        description: description ?? this.description,
        budget: budget ?? this.budget,
        postedAt: postedAt ?? this.postedAt,
        skills: skills ?? this.skills,
        proposalCount: proposalCount ?? this.proposalCount,
        isNew: isNew ?? this.isNew,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FreelanceProject &&
          other.id == id &&
          other.url == url &&
          other.title == title &&
          other.budget == budget &&
          other.postedAt == postedAt;

  @override
  int get hashCode => Object.hash(id, url, title, budget, postedAt);

  @override
  String toString() => 'FreelanceProject($sourceKey, $title, $url)';
}

/// Backwards compatible alias for code written against the old model name.
typedef ProjectModel = FreelanceProject;
