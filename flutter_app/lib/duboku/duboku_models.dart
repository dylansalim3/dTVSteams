import 'package:flutter/material.dart';

class DubokuCategory {
  final int id;
  final String name;
  final String englishName;
  final IconData icon;

  const DubokuCategory({
    required this.id,
    required this.name,
    required this.englishName,
    required this.icon,
  });
}

abstract final class DubokuCategories {
  static const List<DubokuCategory> all = [
    DubokuCategory(id: 20, name: '港劇', englishName: 'HK Drama', icon: Icons.live_tv_rounded),
    DubokuCategory(id: 3, name: '綜藝', englishName: 'Variety', icon: Icons.mic_external_on_rounded),
    DubokuCategory(id: 2, name: '連續劇', englishName: 'Series', icon: Icons.tv_rounded),
    DubokuCategory(id: 13, name: '陸劇', englishName: 'C-Drama', icon: Icons.theaters_rounded),
    DubokuCategory(id: 15, name: '日韓劇', englishName: 'J/K-Drama', icon: Icons.subtitles_rounded),
    DubokuCategory(id: 14, name: '台泰劇', englishName: 'TW/TH', icon: Icons.public_rounded),
    DubokuCategory(id: 1, name: '電影', englishName: 'Movies', icon: Icons.movie_rounded),
    DubokuCategory(id: 4, name: '動漫', englishName: 'Anime', icon: Icons.animation_rounded),
    DubokuCategory(id: 21, name: '短劇', englishName: 'Shorts', icon: Icons.bolt_rounded),
  ];

  static const DubokuCategory defaultCategory = DubokuCategory(
    id: 3,
    name: '綜藝',
    englishName: 'Variety',
    icon: Icons.mic_external_on_rounded,
  );
}

class DubokuFilterOption {
  final String label;
  final String value;

  const DubokuFilterOption({required this.label, required this.value});
}

class DubokuFilterGroup {
  final String title;
  final String key; // 'type', 'class', 'area', 'year', 'lang', 'letter', 'by'
  final List<DubokuFilterOption> options;

  const DubokuFilterGroup({
    required this.title,
    required this.key,
    required this.options,
  });
}

class DubokuFilterState {
  final String sortBy; // '' (时间), '人气', '评分'
  final String area;
  final String subClass;
  final String year;
  final String lang;
  final String letter;

  const DubokuFilterState({
    this.sortBy = '',
    this.area = '',
    this.subClass = '',
    this.year = '',
    this.lang = '',
    this.letter = '',
  });

  bool get hasActiveFilters =>
      area.isNotEmpty ||
      subClass.isNotEmpty ||
      year.isNotEmpty ||
      lang.isNotEmpty ||
      letter.isNotEmpty;

  String get cacheSignature => '$sortBy|$area|$subClass|$year|$lang|$letter';

  DubokuFilterState copyWith({
    String? sortBy,
    String? area,
    String? subClass,
    String? year,
    String? lang,
    String? letter,
  }) {
    return DubokuFilterState(
      sortBy: sortBy ?? this.sortBy,
      area: area ?? this.area,
      subClass: subClass ?? this.subClass,
      year: year ?? this.year,
      lang: lang ?? this.lang,
      letter: letter ?? this.letter,
    );
  }
}

class DubokuVodItem {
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

  const DubokuVodItem({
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

class DubokuHomeSection {
  final String title;
  final int? typeId;
  final List<DubokuVodItem> items;

  const DubokuHomeSection({
    required this.title,
    this.typeId,
    required this.items,
  });
}

class DubokuPageResult {
  final List<DubokuVodItem> items;
  final int currentPage;
  final int totalPages;
  final List<DubokuFilterGroup> filterGroups;

  const DubokuPageResult({
    required this.items,
    required this.currentPage,
    required this.totalPages,
    this.filterGroups = const [],
  });
}

class DubokuEpisodeLink {
  final String label;
  final String playPath;
  final String sid;
  final String nid;

  const DubokuEpisodeLink({
    required this.label,
    required this.playPath,
    this.sid = '1',
    this.nid = '1',
  });
}

class DubokuSourceGroup {
  final String name;
  final List<DubokuEpisodeLink> episodes;

  const DubokuSourceGroup({
    required this.name,
    required this.episodes,
  });
}

class DubokuVodDetail {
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
  final List<DubokuSourceGroup> sourceGroups;
  final String relatedTitle;
  final List<DubokuVodItem> relatedItems;

  const DubokuVodDetail({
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

class DubokuPlayData {
  final String url;
  final String urlNext;
  final String from;
  final int encrypt;
  final int trysee;
  final String linkNext;
  final String linkPre;

  const DubokuPlayData({
    required this.url,
    this.urlNext = '',
    this.from = '',
    this.encrypt = 0,
    this.trysee = 0,
    this.linkNext = '',
    this.linkPre = '',
  });
}

class HlsVariant {
  final String url;
  final int bandwidth;

  const HlsVariant({required this.url, required this.bandwidth});
}

class HlsPlaylistInfo {
  final bool isMaster;
  final List<HlsVariant> variants;
  final List<String> segmentUrls;
  final bool hasUnsupportedEncryption;

  const HlsPlaylistInfo({
    required this.isMaster,
    this.variants = const [],
    this.segmentUrls = const [],
    this.hasUnsupportedEncryption = false,
  });
}
