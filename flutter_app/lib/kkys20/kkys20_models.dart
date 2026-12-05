/// Models for 可可影視 (https://www.kkys20.com) — MacCMS-style portal.
class Kkys20Category {
  final String id;
  final String label;

  const Kkys20Category(this.id, this.label);

  /// Alias used by the shared browse-screen layout.
  String get typeSlug => id;
}

class Kkys20Categories {
  static const Kkys20Category home = Kkys20Category('home', '首頁');
  static const Kkys20Category movie = Kkys20Category('1', '電影');
  static const Kkys20Category tv = Kkys20Category('2', '連續劇');
  static const Kkys20Category anime = Kkys20Category('3', '動漫');
  static const Kkys20Category show = Kkys20Category('4', '綜藝紀錄');
  static const Kkys20Category short = Kkys20Category('6', '短劇');
  static const Kkys20Category updates = Kkys20Category('new', '今日更新');

  static const List<Kkys20Category> all = [
    home,
    movie,
    tv,
    anime,
    show,
    short,
    updates,
  ];

  static const Kkys20Category defaultCategory = home;
}

class Kkys20SortOption {
  final String label;
  final String value;

  const Kkys20SortOption(this.label, this.value);
}

class Kkys20FilterGroup {
  final String title;
  final String key;
  final List<Kkys20FilterOption> options;

  const Kkys20FilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class Kkys20FilterOption {
  final String label;
  final String value;

  const Kkys20FilterOption({required this.label, required this.value});
}

class Kkys20FilterState {
  final String genre;
  final String country;
  final String language;
  final String year;
  final String sortBy;

  const Kkys20FilterState({
    this.genre = '',
    this.country = '',
    this.language = '',
    this.year = '',
    this.sortBy = '',
  });

  static const List<Kkys20SortOption> sortOptions = [
    Kkys20SortOption('最熱', ''),
    Kkys20SortOption('最新', '2'),
    Kkys20SortOption('評分', '4'),
    Kkys20SortOption('綜合', '1'),
  ];

  bool get hasActiveFilters =>
      genre.isNotEmpty || country.isNotEmpty || language.isNotEmpty || year.isNotEmpty;

  int get activeFilterCount =>
      (genre.isNotEmpty ? 1 : 0) +
      (country.isNotEmpty ? 1 : 0) +
      (language.isNotEmpty ? 1 : 0) +
      (year.isNotEmpty ? 1 : 0);

  Kkys20FilterState copyWith({
    String? genre,
    String? country,
    String? language,
    String? year,
    String? sortBy,
  }) {
    return Kkys20FilterState(
      genre: genre ?? this.genre,
      country: country ?? this.country,
      language: language ?? this.language,
      year: year ?? this.year,
      sortBy: sortBy ?? this.sortBy,
    );
  }

  String valueForKey(String key) => switch (key) {
        'class' || 'genre' => genre,
        'area' || 'country' => country,
        'lang' || 'language' => language,
        'year' => year,
        _ => '',
      };

  Kkys20FilterState copyWithKey(String key, String value) => switch (key) {
        'class' || 'genre' => copyWith(genre: value),
        'area' || 'country' => copyWith(country: value),
        'lang' || 'language' => copyWith(language: value),
        'year' => copyWith(year: value),
        _ => this,
      };

  Kkys20FilterState clearFacets() => Kkys20FilterState(sortBy: sortBy);
}

class Kkys20VodItem {
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String score;
  final String status;
  final String year;
  final String region;
  final String remarks;

  const Kkys20VodItem({
    required this.id,
    required this.title,
    required this.detailUrl,
    required this.posterUrl,
    this.score = '',
    this.status = '',
    this.year = '',
    this.region = '',
    this.remarks = '',
  });

  String get vodKey => 'kkys_$id';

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
      };

  factory Kkys20VodItem.fromJson(Map<String, dynamic> json) {
    return Kkys20VodItem(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      detailUrl: (json['detailUrl'] ?? '').toString(),
      posterUrl: (json['posterUrl'] ?? '').toString(),
      score: (json['score'] ?? '').toString(),
      status: (json['status'] ?? '').toString(),
      year: (json['year'] ?? '').toString(),
      region: (json['region'] ?? '').toString(),
      remarks: (json['remarks'] ?? '').toString(),
    );
  }
}

class Kkys20HomeSection {
  final String title;
  final String? typeId;
  final List<Kkys20VodItem> items;

  const Kkys20HomeSection({
    required this.title,
    this.typeId,
    required this.items,
  });

  /// Alias used by the shared browse-screen layout.
  String? get typeSlug => typeId;
}

class Kkys20PageResult {
  final List<Kkys20VodItem> items;
  final int currentPage;
  final int totalPages;
  final List<Kkys20FilterGroup> filterGroups;

  const Kkys20PageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    this.filterGroups = const [],
  });
}

class Kkys20EpisodeLink {
  final String label;
  final String playPath;

  const Kkys20EpisodeLink({
    required this.label,
    required this.playPath,
  });
}

class Kkys20SourceGroup {
  final String name;
  final String subtitle;
  final List<Kkys20EpisodeLink> episodes;

  const Kkys20SourceGroup({
    required this.name,
    this.subtitle = '',
    required this.episodes,
  });
}

class Kkys20VodDetail {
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
  final List<Kkys20SourceGroup> sourceGroups;
  final List<Kkys20VodItem> relatedItems;

  const Kkys20VodDetail({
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
