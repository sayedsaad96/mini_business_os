import 'package:equatable/equatable.dart';

class UserGuideDocument extends Equatable {
  const UserGuideDocument({
    required this.appName,
    required this.version,
    required this.updatedAt,
    required this.titleAr,
    required this.titleEn,
    required this.subtitleAr,
    required this.subtitleEn,
    required this.chapters,
    required this.faq,
  });

  final String appName;
  final String version;
  final String updatedAt;
  final String titleAr;
  final String titleEn;
  final String subtitleAr;
  final String subtitleEn;
  final List<UserGuideChapter> chapters;
  final List<UserGuideFaq> faq;

  int get totalSections =>
      chapters.fold<int>(0, (sum, chapter) => sum + chapter.sections.length);

  String localizedTitle(bool isEnglish) => isEnglish ? titleEn : titleAr;
  String localizedSubtitle(bool isEnglish) =>
      isEnglish ? subtitleEn : subtitleAr;

  factory UserGuideDocument.fromJson(Map<String, dynamic> json) {
    return UserGuideDocument(
      appName: json['appName'] as String? ?? 'Mini Business OS',
      version: json['version'] as String? ?? '1.0.0',
      updatedAt: json['updatedAt'] as String? ?? '',
      titleAr: json['titleAr'] as String? ?? '',
      titleEn: json['titleEn'] as String? ?? '',
      subtitleAr: json['subtitleAr'] as String? ?? '',
      subtitleEn: json['subtitleEn'] as String? ?? '',
      chapters: ((json['chapters'] as List<dynamic>?) ?? const [])
          .map((e) => UserGuideChapter.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
      faq: ((json['faq'] as List<dynamic>?) ?? const [])
          .map((e) => UserGuideFaq.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }

  @override
  List<Object?> get props => [
    appName,
    version,
    updatedAt,
    titleAr,
    titleEn,
    subtitleAr,
    subtitleEn,
    chapters,
    faq,
  ];
}

class UserGuideChapter extends Equatable {
  const UserGuideChapter({
    required this.id,
    required this.number,
    required this.titleAr,
    required this.titleEn,
    required this.summaryAr,
    required this.summaryEn,
    required this.audienceAr,
    required this.icon,
    required this.sections,
  });

  final String id;
  final int number;
  final String titleAr;
  final String titleEn;
  final String summaryAr;
  final String summaryEn;
  final String audienceAr;
  final String icon;
  final List<UserGuideSection> sections;

  String localizedTitle(bool isEnglish) => isEnglish ? titleEn : titleAr;
  String localizedSummary(bool isEnglish) =>
      isEnglish ? summaryEn : summaryAr;

  factory UserGuideChapter.fromJson(Map<String, dynamic> json) {
    return UserGuideChapter(
      id: json['id'] as String? ?? '',
      number: (json['number'] as num?)?.toInt() ?? 0,
      titleAr: json['titleAr'] as String? ?? '',
      titleEn: json['titleEn'] as String? ?? '',
      summaryAr: json['summaryAr'] as String? ?? '',
      summaryEn: json['summaryEn'] as String? ?? '',
      audienceAr: json['audienceAr'] as String? ?? '',
      icon: json['icon'] as String? ?? 'help',
      sections: ((json['sections'] as List<dynamic>?) ?? const [])
          .map((e) => UserGuideSection.fromJson(e as Map<String, dynamic>))
          .toList(growable: false),
    );
  }

  @override
  List<Object?> get props => [
    id,
    number,
    titleAr,
    titleEn,
    summaryAr,
    summaryEn,
    audienceAr,
    icon,
    sections,
  ];
}

class UserGuideSection extends Equatable {
  const UserGuideSection({
    required this.id,
    required this.titleAr,
    required this.titleEn,
    required this.summaryAr,
    required this.summaryEn,
    required this.deviceFrame,
    required this.screenshot,
    this.route,
    this.capability,
    required this.stepsAr,
    required this.stepsEn,
    this.tipAr,
    this.tipEn,
    this.keywords = const [],
  });

  final String id;
  final String titleAr;
  final String titleEn;
  final String summaryAr;
  final String summaryEn;
  final String deviceFrame;
  final String screenshot;
  final String? route;
  final String? capability;
  final List<String> stepsAr;
  final List<String> stepsEn;
  final String? tipAr;
  final String? tipEn;
  final List<String> keywords;

  bool get isDesktopFrame => deviceFrame == 'desktop';
  String get assetPath => 'assets/catalog/screenshots/$screenshot';

  String localizedTitle(bool isEnglish) => isEnglish ? titleEn : titleAr;
  String localizedSummary(bool isEnglish) =>
      isEnglish ? summaryEn : summaryAr;
  List<String> localizedSteps(bool isEnglish) =>
      isEnglish && stepsEn.isNotEmpty ? stepsEn : stepsAr;
  String? localizedTip(bool isEnglish) =>
      isEnglish && (tipEn?.isNotEmpty ?? false) ? tipEn : tipAr;

  bool matchesQuery(String rawQuery, String chapterTitleAr, String chapterTitleEn) {
    final query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    final haystack = <String>[
      chapterTitleAr,
      chapterTitleEn,
      titleAr,
      titleEn,
      summaryAr,
      summaryEn,
      ...stepsAr,
      ...stepsEn,
      ?tipAr,
      ?tipEn,
      ...keywords,
    ].join(' ').toLowerCase();
    return haystack.contains(query);
  }

  factory UserGuideSection.fromJson(Map<String, dynamic> json) {
    return UserGuideSection(
      id: json['id'] as String? ?? '',
      titleAr: json['titleAr'] as String? ?? '',
      titleEn: json['titleEn'] as String? ?? '',
      summaryAr: json['summaryAr'] as String? ?? '',
      summaryEn: json['summaryEn'] as String? ?? '',
      deviceFrame: json['deviceFrame'] as String? ?? 'mobile',
      screenshot: json['screenshot'] as String? ?? '',
      route: json['route'] as String?,
      capability: json['capability'] as String?,
      stepsAr: ((json['stepsAr'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      stepsEn: ((json['stepsEn'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
      tipAr: json['tipAr'] as String?,
      tipEn: json['tipEn'] as String?,
      keywords: ((json['keywords'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList(growable: false),
    );
  }

  @override
  List<Object?> get props => [
    id,
    titleAr,
    titleEn,
    summaryAr,
    summaryEn,
    deviceFrame,
    screenshot,
    route,
    capability,
    stepsAr,
    stepsEn,
    tipAr,
    tipEn,
    keywords,
  ];
}

class UserGuideFaq extends Equatable {
  const UserGuideFaq({
    required this.questionAr,
    required this.answerAr,
    required this.questionEn,
    required this.answerEn,
  });

  final String questionAr;
  final String answerAr;
  final String questionEn;
  final String answerEn;

  String localizedQuestion(bool isEnglish) =>
      isEnglish && questionEn.isNotEmpty ? questionEn : questionAr;
  String localizedAnswer(bool isEnglish) =>
      isEnglish && answerEn.isNotEmpty ? answerEn : answerAr;

  bool matchesQuery(String rawQuery) {
    final query = rawQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    return '$questionAr $answerAr $questionEn $answerEn'
        .toLowerCase()
        .contains(query);
  }

  factory UserGuideFaq.fromJson(Map<String, dynamic> json) {
    return UserGuideFaq(
      questionAr: json['questionAr'] as String? ?? '',
      answerAr: json['answerAr'] as String? ?? '',
      questionEn: json['questionEn'] as String? ?? '',
      answerEn: json['answerEn'] as String? ?? '',
    );
  }

  @override
  List<Object?> get props => [questionAr, answerAr, questionEn, answerEn];
}
