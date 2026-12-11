import 'dart:typed_data';

import 'package:dio/dio.dart';

/// One canned HTTP response used by the scraper tests.
class MockResponse {
  const MockResponse({
    required this.body,
    this.statusCode = 200,
    this.headers = const <String, List<String>>{},
  });

  final String body;
  final int statusCode;
  final Map<String, List<String>> headers;
}

/// [HttpClientAdapter] that answers from a map of URL prefix -> response
/// without ever touching the network. Unknown URLs raise a connection error,
/// which is exactly what a DNS failure looks like to Dio.
class CannedHttpAdapter implements HttpClientAdapter {
  CannedHttpAdapter(this.routes);

  final Map<String, MockResponse> routes;
  final List<String> requests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options.uri.toString());
    final route = _match(options.uri.toString());
    if (route == null) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: StateError('no canned response for ${options.uri}'),
      );
    }
    return ResponseBody.fromString(
      route.body,
      route.statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['text/html; charset=utf-8'],
        ...route.headers,
      },
    );
  }

  MockResponse? _match(String url) {
    MockResponse? best;
    var bestLength = -1;
    routes.forEach((prefix, response) {
      if (url.startsWith(prefix) && prefix.length > bestLength) {
        best = response;
        bestLength = prefix.length;
      }
    });
    return best;
  }

  @override
  void close({bool force = false}) {}
}

/// Builds a [Dio] instance wired to [CannedHttpAdapter].
Dio dioWith(Map<String, MockResponse> routes, {CannedHttpAdapter? adapter}) {
  final client = Dio(BaseOptions(
    validateStatus: (status) => status != null,
    responseType: ResponseType.plain,
    followRedirects: true,
  ));
  client.httpClientAdapter = adapter ?? CannedHttpAdapter(routes);
  return client;
}
