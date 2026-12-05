/// Models for XifanACG / 稀飯動漫 (https://next.xifanacg.com/).
class XifanacgCategory {
  final String id;
  final String label;

  const XifanacgCategory(this.id, this.label);

  String get typeSlug => id;
}

class XifanacgCategories {
  static const XifanacgCategory home = XifanacgCategory('home', '精選');
  static const XifanacgCategory ongoing = XifanacgCategory('1', '連載新番');
  static const XifanacgCategory finished = XifanacgCategory('2', '完結舊番');
  static const XifanacgCategory movie = XifanacgCategory('3', '劇場版');
  static const XifanacgCategory usAnime = XifanacgCategory('4', '美漫');

  static const List<XifanacgCategory> all = [
    home,
    ongoing,
    finished,
    movie,
    usAnime,
  ];
}

class XifanacgSortOption {
  final String label;
  final String value;

  const XifanacgSortOption(this.label, this.value);
}

class XifanacgFilterOption {
  final String label;
  final String value;

  const XifanacgFilterOption({required this.label, required this.value});
}

class XifanacgFilterGroup {
  final String title;
  final String key;
  final List<XifanacgFilterOption> options;

  const XifanacgFilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class XifanacgFilterState {
  final String tag;
  final String format;
  final String year;
  final String sortBy;

  const XifanacgFilterState({
    this.tag = '',
    this.format = '',
    this.year = '',
    this.sortBy = 'updated_at',
  });

  static const List<XifanacgSortOption> sortOptions = [
    XifanacgSortOption('最新', 'updated_at'),
    XifanacgSortOption('最熱', 'view_count'),
    XifanacgSortOption('評分', 'bangumi_score'),
    XifanacgSortOption('首播', 'release_date'),
  ];

  bool get hasActiveFilters => tag.isNotEmpty || format.isNotEmpty || year.isNotEmpty;

  int get activeFilterCount =>
      (tag.isNotEmpty ? 1 : 0) + (format.isNotEmpty ? 1 : 0) + (year.isNotEmpty ? 1 : 0);

  String valueForKey(String key) => switch (key) {
        'tag' => tag,
        'format' => format,
        'year' => year,
        _ => '',
      };

  XifanacgFilterState copyWithKey(String key, String value) => switch (key) {
        'tag' => copyWith(tag: value),
        'format' => copyWith(format: value),
        'year' => copyWith(year: value),
        _ => this,
      };

  XifanacgFilterState copyWith({
    String? tag,
    String? format,
    String? year,
    String? sortBy,
  }) {
    return XifanacgFilterState(
      tag: tag ?? this.tag,
      format: format ?? this.format,
      year: year ?? this.year,
      sortBy: sortBy ?? this.sortBy,
    );
  }

  XifanacgFilterState clearFacets() => XifanacgFilterState(sortBy: sortBy);
}

class XifanacgVodItem {
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String score;
  final String status;
  final String year;
  final String region;
  final String categoryName;
  final String actors;
  final String overview;

  const XifanacgVodItem({
    required this.id,
    required this.title,
    required this.detailUrl,
    required this.posterUrl,
    this.score = '',
    this.status = '',
    this.year = '',
    this.region = '日本',
    this.categoryName = '',
    this.actors = '',
    this.overview = '',
  });

  String get vodKey => 'xfan_$id';
}

class XifanacgHomeSection {
  final String title;
  final String? typeId;
  final List<XifanacgVodItem> items;

  const XifanacgHomeSection({
    required this.title,
    this.typeId,
    required this.items,
  });
}

class XifanacgPageResult {
  final List<XifanacgVodItem> items;
  final int currentPage;
  final int totalPages;
  final int totalCount;
  final List<XifanacgFilterGroup> filterGroups;

  const XifanacgPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    this.totalCount = 0,
    this.filterGroups = const [],
  });
}

class XifanacgEpisodeLink {
  final String label;
  final String playPath;

  const XifanacgEpisodeLink({
    required this.label,
    required this.playPath,
  });
}

class XifanacgSourceGroup {
  final String name;
  final List<XifanacgEpisodeLink> episodes;

  const XifanacgSourceGroup({
    required this.name,
    required this.episodes,
  });
}

class XifanacgVodDetail {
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
  final List<XifanacgSourceGroup> sourceGroups;
  final List<XifanacgVodItem> relatedItems;

  const XifanacgVodDetail({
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
