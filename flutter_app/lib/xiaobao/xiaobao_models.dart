import 'package:flutter/material.dart';

class XiaobaoCategory {
  final int typeId;
  final String name;
  final String englishName;
  final IconData icon;

  const XiaobaoCategory({
    required this.typeId,
    required this.name,
    required this.englishName,
    required this.icon,
  });
}

abstract final class XiaobaoCategories {
  static const List<XiaobaoCategory> all = [
    XiaobaoCategory(
      typeId: 202,
      name: '港劇',
      englishName: 'HK Drama',
      icon: Icons.live_tv_rounded,
    ),
    XiaobaoCategory(
      typeId: 2,
      name: '電視劇',
      englishName: 'Drama',
      icon: Icons.tv_rounded,
    ),
    XiaobaoCategory(
      typeId: 1,
      name: '電影',
      englishName: 'Movies',
      icon: Icons.movie_rounded,
    ),
    XiaobaoCategory(
      typeId: 3,
      name: '綜藝',
      englishName: 'Variety',
      icon: Icons.mic_external_on_rounded,
    ),
    XiaobaoCategory(
      typeId: 4,
      name: '動漫',
      englishName: 'Anime',
      icon: Icons.animation_rounded,
    ),
    XiaobaoCategory(
      typeId: 5,
      name: '短劇',
      englishName: 'Shorts',
      icon: Icons.bolt_rounded,
    ),
  ];

  static const XiaobaoCategory defaultCategory = XiaobaoCategory(
    typeId: 202,
    name: '港劇',
    englishName: 'HK Drama',
    icon: Icons.live_tv_rounded,
  );
}

class XiaobaoFilterOption {
  final String label;
  final String value;

  const XiaobaoFilterOption({required this.label, required this.value});
}

class XiaobaoFilterGroup {
  final String title;
  final String key; // 'type', 'area', 'year', 'letter', 'by'
  final List<XiaobaoFilterOption> options;

  const XiaobaoFilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class XiaobaoFilterState {
  final int sortBy; // 0: 時間(time), 1: 人氣(hits), 2: 評分(score)
  final String subType;
  final String area;
  final String year;
  final String letter;

  const XiaobaoFilterState({
    this.sortBy = 0,
    this.subType = '',
    this.area = '',
    this.year = '',
    this.letter = '',
  });

  String get bySlug => switch (sortBy) {
        1 => 'hits',
        2 => 'score',
        _ => 'time',
      };

  bool get hasActiveFilters =>
      subType.isNotEmpty ||
      area.isNotEmpty ||
      year.isNotEmpty ||
      letter.isNotEmpty;

  String get cacheSignature => '$sortBy|$subType|$area|$year|$letter';

  XiaobaoFilterState copyWith({
    int? sortBy,
    String? subType,
    String? area,
    String? year,
    String? letter,
  }) {
    return XiaobaoFilterState(
      sortBy: sortBy ?? this.sortBy,
      subType: subType ?? this.subType,
      area: area ?? this.area,
      year: year ?? this.year,
      letter: letter ?? this.letter,
    );
  }
}

class XiaobaoVodItem {
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String score;
  final String status;
  final String actors;
  final String director;
  final String categoryName;
  final String region;
  final String year;
  final String overview;

  const XiaobaoVodItem({
    required this.id,
    required this.title,
    required this.detailUrl,
    this.posterUrl = '',
    this.score = '',
    this.status = '',
    this.actors = '',
    this.director = '',
    this.categoryName = '',
    this.region = '',
    this.year = '',
    this.overview = '',
  });
}

class XiaobaoHomeSection {
  final String title;
  final int? typeId;
  final List<XiaobaoVodItem> items;

  const XiaobaoHomeSection({
    required this.title,
    this.typeId,
    required this.items,
  });
}

class XiaobaoPageResult {
  final List<XiaobaoVodItem> items;
  final int currentPage;
  final int totalPages;
  final List<XiaobaoFilterGroup> filterGroups;

  const XiaobaoPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    this.filterGroups = const [],
  });
}

class XiaobaoEpisodeLink {
  final String label;
  final String playPath;
  final String sid;
  final String nid;

  const XiaobaoEpisodeLink({
    required this.label,
    required this.playPath,
    this.sid = '1',
    this.nid = '1',
  });
}

class XiaobaoSourceGroup {
  final String name;
  final List<XiaobaoEpisodeLink> episodes;

  const XiaobaoSourceGroup({
    required this.name,
    required this.episodes,
  });
}

class XiaobaoVodDetail {
  final String id;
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
  final List<XiaobaoSourceGroup> sourceGroups;
  final String relatedTitle;
  final List<XiaobaoVodItem> relatedItems;

  const XiaobaoVodDetail({
    required this.id,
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
    this.sourceGroups = const [],
    this.relatedTitle = '',
    this.relatedItems = const [],
  });
}
