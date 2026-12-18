import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'settings_manager.dart';
import '../catalog/parser.dart';
import '../catalog/show_channel.dart';
import '../duboku/duboku_models.dart';
import '../duboku/duboku_service.dart';
import '../girigiri/girigiri_models.dart';
import '../girigiri/girigiri_service.dart';
import '../huarenok/huarenok_models.dart';
import '../huarenok/huarenok_service.dart';
import '../kazumi/kazumi_models.dart';
import '../kazumi/kazumi_service.dart';
import '../kkys20/kkys20_models.dart';
import '../kkys20/kkys20_service.dart';
import '../kubb/kubb_models.dart';
import '../kubb/kubb_service.dart';
import '../nunuyy/nunuyy_models.dart';
import '../nunuyy/nunuyy_service.dart';
import '../xiaobao/xiaobao_models.dart';
import '../xiaobao/xiaobao_service.dart';
import '../xifanacg/xifanacg_models.dart';
import '../xifanacg/xifanacg_service.dart';

enum GlobalSearchSourceId {
  duboku('duboku', '獨播庫', '🎬'),
  kubb('kubb', '酷播', '🎥'),
  xiaobao('xiaobao', '小寶影院', '🍿'),
  nunuyy('nunuyy', '努努影院', '🎞️'),
  huarenok('huarenok', '華人影院', '🏮'),
  kkys20('kkys20', '可可影視', '🍫'),
  girigiri('girigiri', 'GiriGiri愛', '🌸'),
  kazumi('kazumi', 'Kazumi', '🍙'),
  xifanacg('xifanacg', '稀飯動漫', '🍜'),
  tv('tv', '台灣綜藝', '📺');

  final String id;
  final String label;
  final String emoji;

  const GlobalSearchSourceId(this.id, this.label, this.emoji);

  Map<String, String>? get imageHeaders => switch (this) {
        GlobalSearchSourceId.girigiri => const {
            'Referer': 'https://ani.girigirilove.com/',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          },
        GlobalSearchSourceId.kkys20 => const {
            'Referer': 'https://www.kkys20.com/',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          },
        GlobalSearchSourceId.kubb => const {
            'Referer': 'https://www.kubb.tv/',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          },
        GlobalSearchSourceId.nunuyy => const {
            'Referer': 'https://www.nunuyy5.com/',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          },
        GlobalSearchSourceId.xiaobao => const {
            'Referer': '${XiaobaoService.baseUrl}/',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          },
        _ => const {
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          },
      };
}

enum GlobalSearchSourceStatus { loading, done, error }

class GlobalSearchResultItem {
  final GlobalSearchSourceId source;
  final String id;
  final String title;
  final String detailUrl;
  final String posterUrl;
  final String score;
  final String status;
  final String actors;
  final CatalogEpisode? tvEpisode;
  final Object? rawItem;

  const GlobalSearchResultItem({
    required this.source,
    required this.id,
    required this.title,
    this.detailUrl = '',
    this.posterUrl = '',
    this.score = '',
    this.status = '',
    this.actors = '',
    this.tvEpisode,
    this.rawItem,
  });
}

class GlobalSearchSourceGroup {
  final GlobalSearchSourceId source;
  final GlobalSearchSourceStatus status;
  final List<GlobalSearchResultItem> items;

  const GlobalSearchSourceGroup({
    required this.source,
    required this.status,
    this.items = const [],
  });

  GlobalSearchSourceGroup copyWith({
    GlobalSearchSourceStatus? status,
    List<GlobalSearchResultItem>? items,
  }) {
    return GlobalSearchSourceGroup(
      source: source,
      status: status ?? this.status,
      items: items ?? this.items,
    );
  }
}

typedef GlobalSourceSearchHandler = Future<List<GlobalSearchResultItem>> Function(
  GlobalSearchSourceId source,
  String query,
);

class GlobalSearchService {
  final DubokuService? dubokuService;
  final KubbService? kubbService;
  final XiaobaoService? xiaobaoService;
  final NunuyyService? nunuyyService;
  final HuarenokService? huarenokService;
  final Kkys20Service? kkys20Service;
  final GirigiriService? girigiriService;
  final KazumiService? kazumiService;
  final XifanacgService? xifanacgService;
  final http.Client? httpClient;

  /// Optional test hook to override source searching in unit/widget tests.
  @visibleForTesting
  static GlobalSourceSearchHandler? testSearchOverride;

  const GlobalSearchService({
    this.dubokuService,
    this.kubbService,
    this.xiaobaoService,
    this.nunuyyService,
    this.huarenokService,
    this.kkys20Service,
    this.girigiriService,
    this.kazumiService,
    this.xifanacgService,
    this.httpClient,
  });

  static List<GlobalSearchSourceId> buildOrderedOtherSources(
    GlobalSearchSourceId activeSource,
  ) {
    return GlobalSearchSourceId.values
        .where((s) => s != activeSource)
        .toList(growable: false);
  }

  static List<GlobalSearchSourceGroup> createInitialGroups(
    List<GlobalSearchSourceId> sources,
  ) {
    return sources
        .map(
          (s) => GlobalSearchSourceGroup(
            source: s,
            status: GlobalSearchSourceStatus.loading,
          ),
        )
        .toList(growable: false);
  }

  static List<GlobalSearchResultItem> matchTvEpisodes(
    List<CatalogEpisode> episodes,
    String query,
  ) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];
    final out = <GlobalSearchResultItem>[];
    final seen = <String>{};
    for (final ep in episodes) {
      if (ep.id.isEmpty || seen.contains(ep.id)) continue;
      final hay = '${ep.title} ${ep.date} ${ep.showName}'.toLowerCase();
      if (!hay.contains(q)) continue;
      seen.add(ep.id);
      out.add(
        GlobalSearchResultItem(
          source: GlobalSearchSourceId.tv,
          id: ep.id,
          title: ep.title,
          detailUrl: ep.url,
          posterUrl: ep.poster.isNotEmpty ? ep.poster : ep.backdrop,
          status: ep.date.isNotEmpty ? ep.date : ep.duration,
          actors: ep.showName,
          tvEpisode: ep,
        ),
      );
    }
    return out;
  }

  Future<List<GlobalSearchResultItem>> searchSource(
    GlobalSearchSourceId source,
    String query, {
    List<CatalogEpisode> loadedTvEpisodes = const [],
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];
    if (testSearchOverride != null) {
      return testSearchOverride!(source, clean);
    }

    switch (source) {
      case GlobalSearchSourceId.duboku:
        final res = await (dubokuService ?? DubokuService()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.duboku,
                id: item.id,
                title: item.title,
                detailUrl: item.detailUrl,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status,
                actors: item.actors,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.kubb:
        final res = await (kubbService ?? KubbService()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.kubb,
                id: item.key,
                title: item.title,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status,
                actors: item.actors,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.xiaobao:
        final res = await (xiaobaoService ?? XiaobaoService()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.xiaobao,
                id: item.id,
                title: item.title,
                detailUrl: item.detailUrl,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status,
                actors: item.actors,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.nunuyy:
        final res = await (nunuyyService ?? NunuyyService()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.nunuyy,
                id: item.id,
                title: item.title,
                detailUrl: item.detailUrl,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status.isNotEmpty ? item.status : item.remarks,
                actors: item.year.isNotEmpty ? '${item.year} ${item.region}'.trim() : item.region,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.huarenok:
        final res = await (huarenokService ?? HuarenokService()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.huarenok,
                id: item.id,
                title: item.title,
                detailUrl: item.detailUrl,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status.isNotEmpty ? item.status : item.remarks,
                actors: item.year.isNotEmpty ? '${item.year} ${item.region}'.trim() : item.region,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.kkys20:
        final res = await (kkys20Service ?? Kkys20Service()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.kkys20,
                id: item.id,
                title: item.title,
                detailUrl: item.detailUrl,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status.isNotEmpty ? item.status : item.remarks,
                actors: item.year.isNotEmpty ? '${item.year} ${item.region}'.trim() : item.region,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.girigiri:
        final res = await (girigiriService ?? GirigiriService()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.girigiri,
                id: item.id,
                title: item.title,
                detailUrl: item.detailUrl,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status.isNotEmpty ? item.status : item.remarks,
                actors: item.actors,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.kazumi:
        final res = await (kazumiService ?? KazumiService()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.kazumi,
                id: item.id,
                title: item.title,
                detailUrl: item.detailUrl,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status,
                actors: item.categoryName,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.xifanacg:
        final res = await (xifanacgService ?? XifanacgService()).search(clean, page: 1);
        return res.items
            .map(
              (item) => GlobalSearchResultItem(
                source: GlobalSearchSourceId.xifanacg,
                id: item.id,
                title: item.title,
                detailUrl: item.detailUrl,
                posterUrl: item.posterUrl,
                score: item.score,
                status: item.status,
                actors: item.actors,
                rawItem: item,
              ),
            )
            .toList(growable: false);
      case GlobalSearchSourceId.tv:
        return _searchTvSource(clean, loadedTvEpisodes);
    }
  }

  Future<List<GlobalSearchResultItem>> _searchTvSource(
    String query,
    List<CatalogEpisode> loadedTvEpisodes,
  ) async {
    final collected = <CatalogEpisode>[...loadedTvEpisodes];
    final client = httpClient;
    final ownsClient = client == null;
    final activeClient = client ?? http.Client();
    try {
      final fetchedLists = await Future.wait(
        ShowChannels.all.map((ch) async {
          try {
            final res = await activeClient
                .get(
                  Uri.parse(ch.pageUrl(1)),
                  headers: const {
                    'User-Agent':
                        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
                    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
                  },
                )
                .timeout(const Duration(seconds: 6));
            if (res.statusCode == 200) {
              final parsed = CatalogParser.parseList(
                res.body,
                showId: ch.id,
                defaultShowName: ch.name,
              );
              if (parsed.isNotEmpty) return parsed;
            }
          } catch (_) {}
          return ch.fallbackEpisodes;
        }),
      );
      for (final list in fetchedLists) {
        collected.addAll(list);
      }
    } finally {
      if (ownsClient) {
        activeClient.close();
      }
    }
    return matchTvEpisodes(collected, query);
  }

  Future<List<GlobalSearchSourceGroup>> runAcrossSources({
    required String query,
    required List<GlobalSearchSourceId> sources,
    List<CatalogEpisode> loadedTvEpisodes = const [],
    bool Function()? isCancelled,
    void Function(GlobalSearchSourceGroup group)? onSourceResolved,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) return const [];

    return Future.wait(
      sources.map((source) async {
        try {
          final items = await searchSource(
            source,
            clean,
            loadedTvEpisodes: loadedTvEpisodes,
          ).timeout(const Duration(seconds: 12));
          final group = GlobalSearchSourceGroup(
            source: source,
            status: GlobalSearchSourceStatus.done,
            items: items,
          );
          if (!(isCancelled?.call() ?? false)) {
            onSourceResolved?.call(group);
          }
          return group;
        } catch (_) {
          final group = GlobalSearchSourceGroup(
            source: source,
            status: GlobalSearchSourceStatus.error,
          );
          if (!(isCancelled?.call() ?? false)) {
            onSourceResolved?.call(group);
          }
          return group;
        }
      }),
    );
  }
}

DubokuVodItem toDubokuVodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is DubokuVodItem) return raw;
  return DubokuVodItem(
    id: item.id,
    title: item.title,
    detailUrl: item.detailUrl.isNotEmpty ? item.detailUrl : DubokuService.detailUrl(item.id),
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
    actors: item.actors,
  );
}

KubbVodItem toKubbVodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is KubbVodItem) return raw;
  return KubbVodItem(
    key: item.id,
    title: item.title,
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
    actors: item.actors,
  );
}

XiaobaoVodItem toXiaobaoVodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is XiaobaoVodItem) return raw;
  return XiaobaoVodItem(
    id: item.id,
    title: item.title,
    detailUrl: item.detailUrl.isNotEmpty ? item.detailUrl : XiaobaoService.detailUrl(item.id),
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
    actors: item.actors,
  );
}

NunuyyVodItem toNunuyyVodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is NunuyyVodItem) return raw;
  return NunuyyVodItem(
    id: item.id,
    title: item.title,
    detailUrl: item.detailUrl.isNotEmpty ? item.detailUrl : NunuyyService.detailUrl(item.id),
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
  );
}

HuarenokVodItem toHuarenokVodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is HuarenokVodItem) return raw;
  return HuarenokVodItem(
    id: item.id,
    title: item.title,
    detailUrl: item.detailUrl.isNotEmpty ? item.detailUrl : HuarenokService.detailUrl(item.id),
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
  );
}

Kkys20VodItem toKkys20VodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is Kkys20VodItem) return raw;
  return Kkys20VodItem(
    id: item.id,
    title: item.title,
    detailUrl: item.detailUrl.isNotEmpty ? item.detailUrl : Kkys20Service.detailUrl(item.id),
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
  );
}

GirigiriVodItem toGirigiriVodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is GirigiriVodItem) return raw;
  return GirigiriVodItem(
    id: item.id,
    title: item.title,
    detailUrl: item.detailUrl.isNotEmpty ? item.detailUrl : GirigiriService.detailUrl(item.id),
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
    actors: item.actors,
  );
}

KazumiVodItem toKazumiVodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is KazumiVodItem) return raw;
  return KazumiVodItem(
    id: item.id,
    title: item.title,
    detailUrl: item.detailUrl.isNotEmpty ? item.detailUrl : KazumiService.detailUrl(item.id),
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
  );
}

XifanacgVodItem toXifanacgVodItem(GlobalSearchResultItem item) {
  final raw = item.rawItem;
  if (raw is XifanacgVodItem) return raw;
  return XifanacgVodItem(
    id: item.id,
    title: item.title,
    detailUrl: item.detailUrl.isNotEmpty ? item.detailUrl : XifanacgService.detailUrl(item.id),
    posterUrl: item.posterUrl,
    score: item.score,
    status: item.status,
    actors: item.actors,
  );
}

class GlobalSearchController extends ChangeNotifier {
  final GlobalSearchSourceId activeSource;
  final GlobalSearchService service;
  final SettingsManager _settings = SettingsManager();

  String _activeQuery = '';
  List<GlobalSearchSourceGroup> _groups = const [];
  int _generation = 0;
  bool _disposed = false;

  GlobalSearchController({
    required this.activeSource,
    GlobalSearchService? service,
  }) : service = service ?? const GlobalSearchService() {
    _settings.addListener(_onSettingsChanged);
  }

  bool get enabled => _settings.globalSearchEnabled;
  String get activeQuery => _activeQuery;
  List<GlobalSearchSourceGroup> get groups => _groups;
  bool get hasPendingOrItems => _groups.any(
        (g) => g.status == GlobalSearchSourceStatus.loading || g.items.isNotEmpty,
      );

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  void _onSettingsChanged() {
    if (!enabled) {
      cancelAndClear(clearQuery: false);
    } else {
      _safeNotify();
    }
  }

  Future<void> toggleEnabled(
    bool next, {
    String? fallbackQuery,
    List<CatalogEpisode> loadedTvEpisodes = const [],
  }) async {
    await _settings.setGlobalSearchEnabled(next);
    if (_disposed) return;
    if (!next) {
      cancelAndClear(clearQuery: false);
      return;
    }
    final q = (_activeQuery.isNotEmpty ? _activeQuery : (fallbackQuery ?? '')).trim();
    if (q.isNotEmpty) {
      await run(q, loadedTvEpisodes: loadedTvEpisodes);
    }
  }

  Future<void> run(
    String query, {
    List<CatalogEpisode> loadedTvEpisodes = const [],
  }) async {
    final clean = query.trim();
    _generation++;
    final token = _generation;
    _activeQuery = clean;
    if (clean.isEmpty || !enabled) {
      _groups = const [];
      _safeNotify();
      return;
    }
    final sources = GlobalSearchService.buildOrderedOtherSources(activeSource);
    _groups = GlobalSearchService.createInitialGroups(sources);
    _safeNotify();

    await service.runAcrossSources(
      query: clean,
      sources: sources,
      loadedTvEpisodes: loadedTvEpisodes,
      isCancelled: () => _disposed || token != _generation || !enabled,
      onSourceResolved: (resolved) {
        if (_disposed || token != _generation || !enabled) return;
        _groups = _groups
            .map((g) => g.source == resolved.source ? resolved : g)
            .toList(growable: false);
        _safeNotify();
      },
    );
  }

  void cancelAndClear({bool clearQuery = true}) {
    _generation++;
    if (clearQuery) {
      _activeQuery = '';
    }
    _groups = const [];
    _safeNotify();
  }

  @override
  void dispose() {
    _disposed = true;
    _settings.removeListener(_onSettingsChanged);
    _generation++;
    super.dispose();
  }
}
