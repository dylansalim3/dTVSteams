import 'package:flutter/material.dart';

class KubbCategory {
  final String id;
  final String cid;
  final String name;
  final String englishName;
  final IconData icon;
  final String region;

  const KubbCategory({
    required this.id,
    required this.cid,
    required this.name,
    required this.englishName,
    required this.icon,
    this.region = '',
  });
}

abstract final class KubbCategories {
  static const List<KubbCategory> all = [
    KubbCategory(
      id: 'hk_drama',
      cid: '0,1,4',
      name: '港劇',
      englishName: 'HK Drama',
      icon: Icons.live_tv_rounded,
      region: '香港',
    ),
    KubbCategory(
      id: 'drama',
      cid: '0,1,4',
      name: '電視劇',
      englishName: 'Drama',
      icon: Icons.tv_rounded,
    ),
    KubbCategory(
      id: 'movie',
      cid: '0,1,3',
      name: '電影',
      englishName: 'Movies',
      icon: Icons.movie_rounded,
    ),
    KubbCategory(
      id: 'variety',
      cid: '0,1,5',
      name: '綜藝',
      englishName: 'Variety',
      icon: Icons.mic_external_on_rounded,
    ),
    KubbCategory(
      id: 'anime',
      cid: '0,1,6',
      name: '動漫',
      englishName: 'Anime',
      icon: Icons.animation_rounded,
    ),
    KubbCategory(
      id: 'short',
      cid: '0,1,8',
      name: '短劇',
      englishName: 'Shorts',
      icon: Icons.bolt_rounded,
    ),
    KubbCategory(
      id: 'documentary',
      cid: '0,1,7',
      name: '紀錄片',
      englishName: 'Docs',
      icon: Icons.public_rounded,
    ),
  ];

  static const KubbCategory defaultCategory = KubbCategory(
    id: 'hk_drama',
    cid: '0,1,4',
    name: '港劇',
    englishName: 'HK Drama',
    icon: Icons.live_tv_rounded,
    region: '香港',
  );
}

class KubbFilterOption {
  final String label;
  final String value;

  const KubbFilterOption({required this.label, required this.value});
}

class KubbFilterGroup {
  final String title;
  final String key; // 'region', 'language', 'year'
  final List<KubbFilterOption> options;

  const KubbFilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class KubbFilterState {
  final int sortBy; // 0: 最新, 1: 人氣, 2: 評分
  final String region;
  final String language;
  final String year;

  const KubbFilterState({
    this.sortBy = 0,
    this.region = '',
    this.language = '',
    this.year = '',
  });

  bool get hasActiveFilters =>
      region.isNotEmpty || language.isNotEmpty || year.isNotEmpty;

  String get cacheSignature => '$sortBy|$region|$language|$year';

  KubbFilterState copyWith({
    int? sortBy,
    String? region,
    String? language,
    String? year,
  }) {
    return KubbFilterState(
      sortBy: sortBy ?? this.sortBy,
      region: region ?? this.region,
      language: language ?? this.language,
      year: year ?? this.year,
    );
  }
}

class KubbVodItem {
  final String key;
  final String title;
  final String posterUrl;
  final String score;
  final String status;
  final String actors;
  final String director;
  final String categoryName;
  final String region;
  final String year;
  final String lang;
  final String cid;
  final String overview;

  const KubbVodItem({
    required this.key,
    required this.title,
    this.posterUrl = '',
    this.score = '',
    this.status = '',
    this.actors = '',
    this.director = '',
    this.categoryName = '',
    this.region = '',
    this.year = '',
    this.lang = '',
    this.cid = '',
    this.overview = '',
  });
}

class KubbHomeSection {
  final String title;
  final String categoryId;
  final List<KubbVodItem> items;

  const KubbHomeSection({
    required this.title,
    required this.categoryId,
    required this.items,
  });
}

class KubbPageResult {
  final List<KubbVodItem> items;
  final int currentPage;
  final int totalPages;
  final int totalCount;

  const KubbPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    required this.totalCount,
  });
}

class KubbEpisodeLink {
  final String key;
  final String name;
  final String updateDate;

  const KubbEpisodeLink({
    required this.key,
    required this.name,
    this.updateDate = '',
  });
}

class KubbLanguageGroup {
  final String name;
  final String videoKey;
  final List<KubbEpisodeLink> episodes;

  const KubbLanguageGroup({
    required this.name,
    required this.videoKey,
    required this.episodes,
  });
}

class KubbVodDetail {
  final int id;
  final String key;
  final String title;
  final String posterUrl;
  final String score;
  final String categoryName;
  final String region;
  final String year;
  final String updatedAt;
  final String actors;
  final String director;
  final String overview;
  final String cid;
  final String lang;
  final List<KubbLanguageGroup> languageGroups;
  final List<KubbVodItem> relatedItems;

  const KubbVodDetail({
    required this.id,
    required this.key,
    required this.title,
    this.posterUrl = '',
    this.score = '',
    this.categoryName = '',
    this.region = '',
    this.year = '',
    this.updatedAt = '',
    this.actors = '',
    this.director = '',
    this.overview = '',
    this.cid = '',
    this.lang = '',
    this.languageGroups = const [],
    this.relatedItems = const [],
  });
}
