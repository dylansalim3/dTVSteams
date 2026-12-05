class NunuyyCategory {
  final String typeSlug;
  final String label;

  const NunuyyCategory(this.typeSlug, this.label);
}

class NunuyyCategories {
  static const NunuyyCategory home = NunuyyCategory('home', '精選');
  static const NunuyyCategory movie = NunuyyCategory('movie', '電影');
  static const NunuyyCategory tv = NunuyyCategory('tv', '電視劇');
  static const NunuyyCategory show = NunuyyCategory('show', '綜藝');
  static const NunuyyCategory anime = NunuyyCategory('anime', '動漫');

  static const List<NunuyyCategory> all = [
    home,
    movie,
    tv,
    show,
    anime,
  ];

  static const NunuyyCategory defaultCategory = home;
}

class NunuyySortOption {
  final String label;
  final String value;

  const NunuyySortOption(this.label, this.value);
}

class NunuyyFilterOption {
  final String label;
  final String value;

  const NunuyyFilterOption({required this.label, required this.value});
}

class NunuyyFilterGroup {
  final String title;
  final String key;
  final List<NunuyyFilterOption> options;

  const NunuyyFilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class NunuyyFilterState {
  final String genre;
  final String country;
  final String year;
  final String sortBy; // '', 'click', 'rating'

  const NunuyyFilterState({
    this.genre = '',
    this.country = '',
    this.year = '',
    this.sortBy = '',
  });

  static const List<NunuyySortOption> sortOptions = [
    NunuyySortOption('最新', ''),
    NunuyySortOption('人氣', 'click'),
    NunuyySortOption('評分', 'rating'),
  ];

  bool get hasActiveFilters =>
      genre.isNotEmpty || country.isNotEmpty || year.isNotEmpty;

  int get activeFilterCount =>
      (genre.isNotEmpty ? 1 : 0) +
      (country.isNotEmpty ? 1 : 0) +
      (year.isNotEmpty ? 1 : 0);

  NunuyyFilterState copyWith({
    String? genre,
    String? country,
    String? year,
    String? sortBy,
  }) {
    return NunuyyFilterState(
      genre: genre ?? this.genre,
      country: country ?? this.country,
      year: year ?? this.year,
      sortBy: sortBy ?? this.sortBy,
    );
  }

  NunuyyFilterState clearFacets() => NunuyyFilterState(sortBy: sortBy);
}

class NunuyyVodItem {
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String score;
  final String status;
  final String year;
  final String region;
  final String remarks;

  const NunuyyVodItem({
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

  String get vodKey => 'nnvod_$id';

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

  factory NunuyyVodItem.fromJson(Map<String, dynamic> json) {
    return NunuyyVodItem(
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

class NunuyyHomeSection {
  final String title;
  final String? typeSlug;
  final List<NunuyyVodItem> items;

  const NunuyyHomeSection({
    required this.title,
    this.typeSlug,
    required this.items,
  });
}

class NunuyyPageResult {
  final List<NunuyyVodItem> items;
  final int currentPage;
  final int totalPages;
  final List<NunuyyFilterGroup> filterGroups;

  const NunuyyPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    this.filterGroups = const [],
  });
}

class NunuyyEpisodeLink {
  final String label;
  final String playPath;
  final String sid;
  final String nid;

  const NunuyyEpisodeLink({
    required this.label,
    required this.playPath,
    this.sid = '1',
    this.nid = '',
  });
}

class NunuyySourceGroup {
  final String name;
  final List<NunuyyEpisodeLink> episodes;

  const NunuyySourceGroup({
    required this.name,
    required this.episodes,
  });
}

class NunuyyVodDetail {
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
  final String updatedAt;
  final List<NunuyySourceGroup> sourceGroups;
  final List<NunuyyVodItem> relatedItems;

  const NunuyyVodDetail({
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
    this.updatedAt = '',
    this.sourceGroups = const [],
    this.relatedItems = const [],
  });
}
