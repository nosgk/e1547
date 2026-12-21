import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';

/// Create a default [Dio] instance for the given [Identity].
Dio createDefaultDio(
  Identity identity, {
  CachedQuery? queryCache,
  Duration? connectTimeout,
  ProxyConfig? proxy,
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: normalizeHostUrl(identity.host),
      headers: {
        HttpHeaders.userAgentHeader: AppInfo.instance.userAgent,
        ...?identity.headers,
      },
      sendTimeout: const Duration(seconds: 30),
      connectTimeout: connectTimeout ?? const Duration(seconds: 30),
      receiveTimeout: connectTimeout == Duration.zero
          ? Duration.zero
          : const Duration(seconds: 30),
    ),
  );
  dio.httpClientAdapter = DrainingAdapter(proxyAwareAdapter(proxy));
  dio.interceptors.add(NewlineReplaceInterceptor());
  dio.interceptors.add(LoggingDioInterceptor());
  dio.interceptors.add(E621RetryInterceptor(dio));
  dio.interceptors.add(AbortedCancelInterceptor());
  if (queryCache != null) {
    dio.queryCache = queryCache;
  }
  dio.queryIdentity = identity.id;
  return dio;
}

/// Create a credential-free [Dio] instance for downloading media files.
///
/// Media URLs come from API responses and may point at third-party CDN hosts,
/// so account credentials and cookies must never be attached. Uses the Dart
/// HTTP stack with bundled modern CA roots and system proxy support.
Dio createMediaDio({ProxyConfig? proxy}) {
  final dio = Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: AppInfo.instance.userAgent},
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );
  dio.httpClientAdapter = DrainingAdapter(
    mediaAdapter(proxy ?? systemProxy.value),
  );
  dio.interceptors.add(LoggingDioInterceptor());
  dio.interceptors.add(AbortedCancelInterceptor());
  return dio;
}
