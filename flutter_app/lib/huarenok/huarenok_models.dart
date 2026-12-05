class HuarenokCategory {
  final String typeId;
  final String label;

  const HuarenokCategory(this.typeId, this.label);
}

class HuarenokCategories {
  static const HuarenokCategory home = HuarenokCategory('home', '精選');
  static const HuarenokCategory movie = HuarenokCategory('1', '電影');
  static const HuarenokCategory tv = HuarenokCategory('2', '電視劇');
  static const HuarenokCategory show = HuarenokCategory('3', '綜藝');
  static const HuarenokCategory anime = HuarenokCategory('4', '動漫');
  static const HuarenokCategory short = HuarenokCategory('5', '短劇');
  static const HuarenokCategory documentary = HuarenokCategory('42', '紀錄片');

  static const List<HuarenokCategory> all = [
    home,
    movie,
    tv,
    show,
    anime,
    short,
    documentary,
  ];

  static const HuarenokCategory defaultCategory = home;
}

class HuarenokSortOption {
  final String label;
  final String value;

  const HuarenokSortOption(this.label, this.value);
}

class HuarenokFilterOption {
  final String label;
  final String value;

  const HuarenokFilterOption({required this.label, required this.value});
}

class HuarenokFilterGroup {
  final String title;
  final String key;
  final List<HuarenokFilterOption> options;

  const HuarenokFilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class HuarenokFilterState {
  final String subtype;
  final String area;
  final String year;
  final String lang;
  final String sortBy; // 'time', 'hits', 'score'

  const HuarenokFilterState({
    this.subtype = '',
    this.area = '',
    this.year = '',
    this.lang = '',
    this.sortBy = 'time',
  });

  static const List<HuarenokSortOption> sortOptions = [
    HuarenokSortOption('最新', 'time'),
    HuarenokSortOption('最熱', 'hits'),
    HuarenokSortOption('評分', 'score'),
  ];

  bool get hasActiveFilters =>
      subtype.isNotEmpty || area.isNotEmpty || year.isNotEmpty || lang.isNotEmpty;

  int get activeFilterCount =>
      (subtype.isNotEmpty ? 1 : 0) +
      (area.isNotEmpty ? 1 : 0) +
      (year.isNotEmpty ? 1 : 0) +
      (lang.isNotEmpty ? 1 : 0);

  HuarenokFilterState copyWith({
    String? subtype,
    String? area,
    String? year,
    String? lang,
    String? sortBy,
  }) {
    return HuarenokFilterState(
      subtype: subtype ?? this.subtype,
      area: area ?? this.area,
      year: year ?? this.year,
      lang: lang ?? this.lang,
      sortBy: sortBy ?? this.sortBy,
    );
  }

  HuarenokFilterState clearFacets() => HuarenokFilterState(sortBy: sortBy);
}

class HuarenokVodItem {
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String score;
  final String status;
  final String year;
  final String region;
  final String remarks;

  const HuarenokVodItem({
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

  String get vodKey => 'hrok_$id';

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

  factory HuarenokVodItem.fromJson(Map<String, dynamic> json) {
    return HuarenokVodItem(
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

class HuarenokHomeSection {
  final String title;
  final String? typeId;
  final List<HuarenokVodItem> items;

  const HuarenokHomeSection({
    required this.title,
    this.typeId,
    required this.items,
  });
}

class HuarenokPageResult {
  final List<HuarenokVodItem> items;
  final int currentPage;
  final int totalPages;
  final List<HuarenokFilterGroup> filterGroups;

  const HuarenokPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    this.filterGroups = const [],
  });
}

class HuarenokEpisodeLink {
  final String label;
  final String playPath;
  final String sid;
  final String nid;

  const HuarenokEpisodeLink({
    required this.label,
    required this.playPath,
    this.sid = '1',
    this.nid = '',
  });
}

class HuarenokSourceGroup {
  final String name;
  final List<HuarenokEpisodeLink> episodes;

  const HuarenokSourceGroup({
    required this.name,
    required this.episodes,
  });
}

class HuarenokVodDetail {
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
  final List<HuarenokSourceGroup> sourceGroups;
  final List<HuarenokVodItem> relatedItems;

  const HuarenokVodDetail({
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

class HuarenokPlayerConfig {
  final String inlineUrl;
  final String mt;
  final int adDurationMs;
  final List<({String site, String label, String playPath})> lines;

  const HuarenokPlayerConfig({
    this.inlineUrl = '',
    this.mt = '',
    this.adDurationMs = 0,
    this.lines = const [],
  });
}
