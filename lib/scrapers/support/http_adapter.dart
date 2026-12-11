import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// The real HTTP client used on Android and Windows.
///
/// It exists as a named class (instead of passing `IOHttpClientAdapter()`
/// around) so the transport layer can be swapped or wrapped in one place —
/// e.g. to add proxy support, certificate pinning or request logging without
/// touching [BaseScraper]. It intentionally forwards to the stock `dio`
/// implementation, which already handles redirects, gzip and keep-alive.
class ResilientHttpClientAdapter extends IOHttpClientAdapter {
  ResilientHttpClientAdapter();

  /// Convenience factory used by the app and tests.
  static Dio createClient({
    Duration connectTimeout = const Duration(seconds: 20),
    Duration receiveTimeout = const Duration(seconds: 22),
  }) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: connectTimeout,
        receiveTimeout: receiveTimeout,
        sendTimeout: connectTimeout,
      ),
    );
    dio.httpClientAdapter = ResilientHttpClientAdapter();
    return dio;
  }
}

