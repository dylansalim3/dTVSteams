import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../catalog/show_channel.dart';
import 'global_search_service.dart';
import 'tv_cast_service.dart';

enum DeepLinkKind {
  payload,
  tvChannel,
  portal,
  library,
}

class DeepLinkRoute {
  final DeepLinkKind kind;
  final TvCastPayload? payload;
  final String? channelId;
  final GlobalSearchSourceId? portalSource;
  final String? searchQuery;
  final String? libraryTab;

  const DeepLinkRoute._({
    required this.kind,
    this.payload,
    this.channelId,
    this.portalSource,
    this.searchQuery,
    this.libraryTab,
  });

  factory DeepLinkRoute.payload(TvCastPayload payload) =>
      DeepLinkRoute._(kind: DeepLinkKind.payload, payload: payload);

  factory DeepLinkRoute.tvChannel(String channelId, {String? searchQuery}) =>
      DeepLinkRoute._(
        kind: DeepLinkKind.tvChannel,
        channelId: channelId,
        searchQuery: searchQuery,
      );

  factory DeepLinkRoute.portal(
    GlobalSearchSourceId source, {
    String? searchQuery,
  }) =>
      DeepLinkRoute._(
        kind: DeepLinkKind.portal,
        portalSource: source,
        searchQuery: searchQuery,
      );

  factory DeepLinkRoute.library(String tab) =>
      DeepLinkRoute._(kind: DeepLinkKind.library, libraryTab: tab);

  static DeepLinkRoute? parseUrl(String rawInput) {
    final raw = rawInput.trim();
    if (raw.isEmpty) return null;
    final uri = TvCastParser.normalizeAppUri(raw);
    if (uri == null) return null;

    final payload = TvCastParser.parseCastLink(raw);
    if (payload != null) {
      return DeepLinkRoute.payload(payload);
    }

    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty) return null;

    final first = segments.first.toLowerCase();
    final query = uri.queryParameters['q']?.trim();

    if (first == 'shows') {
      final rawChannel = segments.length >= 2 ? Uri.decodeComponent(segments[1]) : '';
      final resolvedChannel = ShowChannels.all.any((c) => c.id == rawChannel)
          ? rawChannel
          : ShowChannels.defaultChannel.id;
      return DeepLinkRoute.tvChannel(
        resolvedChannel,
        searchQuery: (query != null && query.isNotEmpty) ? query : null,
      );
    }

    if (first == 'library') {
      final tab = segments.length >= 2 ? segments[1].toLowerCase() : 'favorites';
      return DeepLinkRoute.library(tab);
    }

    for (final src in GlobalSearchSourceId.values) {
      if (src == GlobalSearchSourceId.tv) continue;
      if (src.id == first || (first == 'dbku' && src == GlobalSearchSourceId.duboku)) {
        return DeepLinkRoute.portal(
          src,
          searchQuery: (query != null && query.isNotEmpty) ? query : null,
        );
      }
    }

    return null;
  }
}

class DeepLinkService {
  static const MethodChannel _channel = MethodChannel('com.dtvsteams.dtvsteams/deeplink');
  static final DeepLinkService _instance = DeepLinkService._internal();
  factory DeepLinkService() => _instance;
  DeepLinkService._internal();

  bool _listening = false;
  void Function(String url)? _onLink;

  Future<void> init(void Function(String url) onLink) async {
    _onLink = onLink;
    if (!_listening) {
      _listening = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'onDeepLink') {
          final raw = call.arguments?.toString().trim() ?? '';
          if (raw.isNotEmpty) {
            _onLink?.call(raw);
          }
        }
      });
    }
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      final trimmed = initial?.trim() ?? '';
      if (trimmed.isNotEmpty) {
        _onLink?.call(trimmed);
      }
    } on MissingPluginException {
      // Safe no-op in widget tests or platforms without native handler.
    } catch (e) {
      debugPrint('[DeepLinkService] Error reading initial link: $e');
    }
  }

  void dispose() {
    _onLink = null;
  }
}
