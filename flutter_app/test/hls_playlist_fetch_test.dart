import 'dart:async';
import 'dart:convert';

import 'package:dtvsteams/services/download_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A response that sends [body] and then, when [cut], drops the connection
/// the way kkys20's CDN does (no terminating chunk).
http.StreamedResponse _response(String body, {bool cut = false}) {
  final controller = StreamController<List<int>>();
  controller.add(utf8.encode(body));
  if (cut) controller.addError(http.ClientException('Connection closed while receiving data'));
  controller.close();
  return http.StreamedResponse(controller.stream, 200);
}

class _RedirectedResponse extends http.StreamedResponse implements http.BaseResponseWithUrl {
  @override
  final Uri url;
  _RedirectedResponse(String body, this.url) : super(Stream.value(utf8.encode(body)), 200);
}

class _RedirectingClient extends http.BaseClient {
  final Uri finalUri;
  final String body;
  _RedirectingClient(this.finalUri, this.body);
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async => _RedirectedResponse(body, finalUri);
}

void main() {
  final uri = Uri.parse('https://cdn.example/index.m3u8');
  const full = '#EXTM3U\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n#EXT-X-ENDLIST\n';
  const cutBody = '#EXTM3U\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb';

  test('retries a truncated playlist until the complete one arrives', () async {
    var calls = 0;
    final client = MockClient.streaming((req, _) async {
      calls++;
      return calls < 3 ? _response(cutBody, cut: true) : _response(full);
    });
    final res = await DownloadManager.fetchCompletePlaylist(client, uri, const {});
    expect(res.body, full);
    expect(res.uri, uri);
    expect(calls, 3);
  });

  test('accepts a cut-off body that already holds the end marker', () async {
    final client = MockClient.streaming((req, _) async => _response(full, cut: true));
    expect((await DownloadManager.fetchCompletePlaylist(client, uri, const {})).body, full);
  });

  test('never returns a truncated playlist', () async {
    var calls = 0;
    final client = MockClient.streaming((req, _) async {
      calls++;
      return _response(cutBody, cut: true);
    });
    await expectLater(
      DownloadManager.fetchCompletePlaylist(client, uri, const {}, maxAttempts: 4),
      throwsA(isA<Exception>()),
    );
    expect(calls, 4);
  });

  test('reports the redirected URL so relative segments resolve on the final host', () async {
    final finalUri = Uri.parse('https://svip20.cdn.example/ep/index.m3u8');
    final client = _RedirectingClient(finalUri, full);
    final res = await DownloadManager.fetchCompletePlaylist(client, uri, const {});
    expect(res.uri, finalUri);
  });
}
