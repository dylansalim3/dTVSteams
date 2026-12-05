/// Models for Kazumi (https://github.com/Predidit/Kazumi) — Bangumi catalog + KazumiRules aggregator.
class KazumiCategory {
  final String id;
  final String label;

  const KazumiCategory(this.id, this.label);

  String get typeSlug => id;
}

class KazumiCategories {
  static const KazumiCategory home = KazumiCategory('home', '精選');
  static const KazumiCategory calendar = KazumiCategory('calendar', '新番時間表');
  static const KazumiCategory tv = KazumiCategory('tv', 'TV 動畫');
  static const KazumiCategory movie = KazumiCategory('movie', '劇場版');
  static const KazumiCategory ova = KazumiCategory('ova', 'OVA');

  static const List<KazumiCategory> all = [
    home,
    calendar,
    tv,
    movie,
    ova,
  ];

  static const KazumiCategory defaultCategory = home;
}

class KazumiSortOption {
  final String label;
  final String value;

  const KazumiSortOption(this.label, this.value);
}

class KazumiFilterOption {
  final String label;
  final String value;

  const KazumiFilterOption({required this.label, required this.value});
}

class KazumiFilterGroup {
  final String title;
  final String key;
  final List<KazumiFilterOption> options;

  const KazumiFilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class KazumiFilterState {
  final String tag;
  final String year;
  final String sortBy;

  const KazumiFilterState({
    this.tag = '',
    this.year = '',
    this.sortBy = 'heat',
  });

  static const List<KazumiSortOption> sortOptions = [
    KazumiSortOption('最熱', 'heat'),
    KazumiSortOption('評分', 'rank'),
    KazumiSortOption('最新', 'match'),
  ];

  bool get hasActiveFilters => tag.isNotEmpty || year.isNotEmpty;

  int get activeFilterCount =>
      (tag.isNotEmpty ? 1 : 0) + (year.isNotEmpty ? 1 : 0);

  String valueForKey(String key) => switch (key) {
        'tag' => tag,
        'year' => year,
        _ => '',
      };

  KazumiFilterState copyWithKey(String key, String value) => switch (key) {
        'tag' => copyWith(tag: value),
        'year' => copyWith(year: value),
        _ => this,
      };

  KazumiFilterState copyWith({
    String? tag,
    String? year,
    String? sortBy,
  }) {
    return KazumiFilterState(
      tag: tag ?? this.tag,
      year: year ?? this.year,
      sortBy: sortBy ?? this.sortBy,
    );
  }

  KazumiFilterState clearFacets() => KazumiFilterState(sortBy: sortBy);
}

class KazumiVodItem {
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String score;
  final String status;
  final String year;
  final String region;
  final String categoryName;
  final String overview;

  const KazumiVodItem({
    required this.id,
    required this.title,
    required this.detailUrl,
    required this.posterUrl,
    this.score = '',
    this.status = '',
    this.year = '',
    this.region = '日本',
    this.categoryName = '',
    this.overview = '',
  });

  String get vodKey => 'kzmi_$id';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'detailUrl': detailUrl,
        'posterUrl': posterUrl,
        'score': score,
        'status': status,
        'year': year,
        'region': region,
        'categoryName': categoryName,
        'overview': overview,
      };

  factory KazumiVodItem.fromJson(Map<String, dynamic> json) {
    return KazumiVodItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      detailUrl: (json['detailUrl'] ?? '').toString(),
      posterUrl: (json['posterUrl'] ?? '').toString(),
      score: (json['score'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      year: (json['year'] ?? '').toString(),
      region: (json['region'] ?? '日本').toString(),
      categoryName: (json['categoryName'] ?? '').toString(),
      overview: (json['overview'] ?? '').toString(),
    );
  }
}

class KazumiHomeSection {
  final String title;
  final String? typeId;
  final List<KazumiVodItem> items;

  const KazumiHomeSection({
    required this.title,
    this.typeId,
    required this.items,
  });

  String? get typeSlug => typeId;
}

class KazumiPageResult {
  final List<KazumiVodItem> items;
  final int currentPage;
  final int totalPages;
  final int totalCount;
  final List<KazumiFilterGroup> filterGroups;

  const KazumiPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    this.totalCount = 0,
    this.filterGroups = const [],
  });
}

class KazumiEpisodeLink {
  final String label;
  final String playPath;

  const KazumiEpisodeLink({
    required this.label,
    required this.playPath,
  });
}

class KazumiSourceGroup {
  final String name;
  final List<KazumiEpisodeLink> episodes;

  const KazumiSourceGroup({
    required this.name,
    required this.episodes,
  });
}

class KazumiVodDetail {
  final String id;
  final String title;
  final String posterUrl;
  final String score;
  final String category;
  final String year;
  final String region;
  final String director;
  final String actors;
  final String blurb;
  final String status;
  final List<KazumiSourceGroup> sourceGroups;
  final List<KazumiVodItem> relatedItems;

  const KazumiVodDetail({
    required this.id,
    required this.title,
    required this.posterUrl,
    this.score = '',
    this.category = '',
    this.year = '',
    this.region = '日本',
    this.director = '',
    this.actors = '',
    this.blurb = '',
    this.status = '',
    this.sourceGroups = const [],
    this.relatedItems = const [],
  });
}
