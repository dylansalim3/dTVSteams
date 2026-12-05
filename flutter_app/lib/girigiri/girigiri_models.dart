/// Models for GiriGiri愛 (https://ani.girigirilove.com/) — JSON API portal.
class GirigiriCategory {
  final String id;
  final String label;

  const GirigiriCategory(this.id, this.label);

  String get typeSlug => id;
}

class GirigiriCategories {
  static const GirigiriCategory home = GirigiriCategory('home', '精選');
  static const GirigiriCategory jpAnime = GirigiriCategory('2', '日番');
  static const GirigiriCategory usAnime = GirigiriCategory('3', '美番');
  static const GirigiriCategory movie = GirigiriCategory('21', '劇場版');
  static const GirigiriCategory liveAction = GirigiriCategory('20', '真人番劇');
  static const GirigiriCategory bdAudio = GirigiriCategory('24', 'BD副音軌');
  static const GirigiriCategory concerts = GirigiriCategory('26', '演唱會及其他');

  static const List<GirigiriCategory> all = [
    home,
    jpAnime,
    usAnime,
    movie,
    liveAction,
    bdAudio,
    concerts,
  ];

  static const GirigiriCategory defaultCategory = home;

  static String nameForId(String id) {
    for (final cat in all) {
      if (cat.id == id && cat.id != 'home') return cat.label;
    }
    return '';
  }
}

class GirigiriSortOption {
  final String label;
  final String value;

  const GirigiriSortOption(this.label, this.value);
}

class GirigiriFilterOption {
  final String label;
  final String value;

  const GirigiriFilterOption({required this.label, required this.value});
}

class GirigiriFilterGroup {
  final String title;
  final String key;
  final List<GirigiriFilterOption> options;

  const GirigiriFilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class GirigiriFilterState {
  final String vodClass;
  final String area;
  final String year;
  final String version;
  final String state;
  final String lang;
  final String sortBy;

  const GirigiriFilterState({
    this.vodClass = '',
    this.area = '',
    this.year = '',
    this.version = '',
    this.state = '',
    this.lang = '',
    this.sortBy = '',
  });

  static const List<GirigiriSortOption> sortOptions = [
    GirigiriSortOption('最新', ''),
    GirigiriSortOption('最熱', 'hits'),
    GirigiriSortOption('評分', 'score'),
  ];

  bool get hasActiveFilters =>
      vodClass.isNotEmpty ||
      area.isNotEmpty ||
      year.isNotEmpty ||
      version.isNotEmpty ||
      state.isNotEmpty ||
      lang.isNotEmpty;

  int get activeFilterCount =>
      (vodClass.isNotEmpty ? 1 : 0) +
      (area.isNotEmpty ? 1 : 0) +
      (year.isNotEmpty ? 1 : 0) +
      (version.isNotEmpty ? 1 : 0) +
      (state.isNotEmpty ? 1 : 0) +
      (lang.isNotEmpty ? 1 : 0);

  String valueForKey(String key) => switch (key) {
        'class' => vodClass,
        'area' => area,
        'year' => year,
        'version' => version,
        'state' => state,
        'lang' => lang,
        _ => '',
      };

  GirigiriFilterState copyWithKey(String key, String value) => switch (key) {
        'class' => copyWith(vodClass: value),
        'area' => copyWith(area: value),
        'year' => copyWith(year: value),
        'version' => copyWith(version: value),
        'state' => copyWith(state: value),
        'lang' => copyWith(lang: value),
        _ => this,
      };

  GirigiriFilterState copyWith({
    String? vodClass,
    String? area,
    String? year,
    String? version,
    String? state,
    String? lang,
    String? sortBy,
  }) {
    return GirigiriFilterState(
      vodClass: vodClass ?? this.vodClass,
      area: area ?? this.area,
      year: year ?? this.year,
      version: version ?? this.version,
      state: state ?? this.state,
      lang: lang ?? this.lang,
      sortBy: sortBy ?? this.sortBy,
    );
  }

  GirigiriFilterState clearFacets() => GirigiriFilterState(sortBy: sortBy);
}

class GirigiriVodItem {
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String score;
  final String status;
  final String year;
  final String region;
  final String remarks;
  final String categoryName;
  final String actors;
  final String overview;

  const GirigiriVodItem({
    required this.id,
    required this.title,
    required this.detailUrl,
    required this.posterUrl,
    this.score = '',
    this.status = '',
    this.year = '',
    this.region = '',
    this.remarks = '',
    this.categoryName = '',
    this.actors = '',
    this.overview = '',
  });

  String get vodKey => 'giri_$id';

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'detailUrl': detailUrl,
        'posterUrl': posterUrl,
        'score': score,
        'status': status,
        'year': year,
        'region': region,
        'remarks': remarks,
        'categoryName': categoryName,
        'actors': actors,
        'overview': overview,
      };

  factory GirigiriVodItem.fromJson(Map<String, dynamic> json) {
    return GirigiriVodItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      detailUrl: (json['detailUrl'] ?? '').toString(),
      posterUrl: (json['posterUrl'] ?? '').toString(),
      score: (json['score'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      year: (json['year'] ?? '').toString(),
      region: (json['region'] ?? '').toString(),
      remarks: (json['remarks'] ?? '').toString(),
      categoryName: (json['categoryName'] ?? '').toString(),
      actors: (json['actors'] ?? '').toString(),
      overview: (json['overview'] ?? '').toString(),
    );
  }
}

class GirigiriHomeSection {
  final String title;
  final String? typeId;
  final List<GirigiriVodItem> items;

  const GirigiriHomeSection({
    required this.title,
    this.typeId,
    required this.items,
  });

  String? get typeSlug => typeId;
}

class GirigiriPageResult {
  final List<GirigiriVodItem> items;
  final int currentPage;
  final int totalPages;
  final int totalCount;
  final List<GirigiriFilterGroup> filterGroups;

  const GirigiriPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    this.totalCount = 0,
    this.filterGroups = const [],
  });
}

class GirigiriEpisodeLink {
  final String label;
  final String playPath;

  const GirigiriEpisodeLink({
    required this.label,
    required this.playPath,
  });
}

class GirigiriSourceGroup {
  final String name;
  final List<GirigiriEpisodeLink> episodes;

  const GirigiriSourceGroup({
    required this.name,
    required this.episodes,
  });
}

class GirigiriVodDetail {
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
  final List<GirigiriSourceGroup> sourceGroups;
  final List<GirigiriVodItem> relatedItems;

  const GirigiriVodDetail({
    required this.id,
    required this.title,
    required this.posterUrl,
    this.score = '',
    this.category = '',
    this.year = '',
    this.region = '',
    this.director = '',
    this.actors = '',
    this.blurb = '',
    this.status = '',
    this.sourceGroups = const [],
    this.relatedItems = const [],
  });
}
