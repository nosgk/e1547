import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/translate/data/cache.dart';
import 'package:e1547/translate/data/markup.dart';
import 'package:e1547/translate/data/profile.dart';
import 'package:e1547/translate/data/translate.dart';
import 'package:flutter/foundation.dart';

/// Result of a successful translation.
typedef TranslationResult = ({String text, String providerLabel});

/// Diagnostic record of one request-configurator test run: what was sent,
/// what came back and what the parse rule produced.
class TranslationProbe {
  const TranslationProbe({
    this.status,
    this.elapsedMs = 0,
    this.parsed,
    this.rawBody,
    this.responseHeaders,
    this.error,
    this.errorDetail,
    this.requestMethod,
    this.requestUrl,
    this.requestHeaders = const {},
    this.requestBody,
  });

  final int? status;
  final int elapsedMs;
  final String? parsed;
  final String? rawBody;
  final String? responseHeaders;
  final String? error;
  final String? errorDetail;
  final String? requestMethod;
  final String? requestUrl;
  final Map<String, String> requestHeaders;
  final String? requestBody;
}

class _InflightRequest {
  _InflightRequest(this.future, this.cancelToken);

  final Future<String> future;
  final CancelToken cancelToken;
  int callers = 1;
}

class _CircuitState {
  const _CircuitState(this.until, this.error);

  final DateTime until;
  final TranslationException error;
}

/// App-wide online translation service.
///
/// Built-in and user-configured HTTP profiles run through a unified executor
/// with DText [MarkupProtector] preservation, Microsoft Edge keyless JWT auth,
/// proxy awareness, failure classification / circuit-breaking, and in-flight
/// cancellation.
class TranslationService {
  TranslationService._() {
    _dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 10),
        validateStatus: (status) => true,
      ),
    );
    _lastProxy = systemProxy.value;
    _dio.httpClientAdapter = proxyAwareAdapter(_lastProxy);
  }

  static final TranslationService instance = TranslationService._();

  static const String _edgeAuthUrl =
      'https://edge.microsoft.com/translate/auth';
  static const String _edgeTranslateUrl =
      'https://api-edge.cognitive.microsofttranslator.com/translate';
  static const String _edgeUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36 Edg/126.0.0.0';

  late final Dio _dio;
  ProxyConfig? _lastProxy;
  String? _edgeToken;
  DateTime? _edgeTokenExpiresAt;

  // --- performance & rate limiting -------------------------------------------

  int _maxConcurrency = kDefaultTranslateConcurrency;
  int _intervalMs = kDefaultTranslateIntervalMs;
  int _timeoutSeconds = kDefaultTranslateTimeoutSeconds;
  int _maxTextLength = kDefaultTranslateMaxTextLength;
  int _maxParagraphs = kDefaultTranslateMaxParagraphs;
  int _retryCount = kDefaultTranslateRetryCount;

  int _inFlight = 0;
  final List<Completer<void>> _slotWaiters = [];
  final Map<String, _InflightRequest> _inflight = {};
  final Map<String, _CircuitState> _circuits = {};
  DateTime _lastRequestStart = DateTime.fromMillisecondsSinceEpoch(0);

  int get maxConcurrency => _maxConcurrency;
  set maxConcurrency(int value) => _maxConcurrency = value < 1 ? 1 : value;

  int get requestIntervalMs => _intervalMs;
  set requestIntervalMs(int value) => _intervalMs = value < 0 ? 0 : value;

  int get requestTimeoutSeconds => _timeoutSeconds;
  set requestTimeoutSeconds(int value) =>
      _timeoutSeconds = value < 1 ? kDefaultTranslateTimeoutSeconds : value;

  int get maxTextLength => _maxTextLength;
  set maxTextLength(int value) => _maxTextLength = value < 0 ? 0 : value;

  int get maxParagraphs => _maxParagraphs;
  set maxParagraphs(int value) => _maxParagraphs = value < 0 ? 0 : value;

  int get retryCount => _retryCount;
  set retryCount(int value) => _retryCount = value < 0 ? 0 : value;

  Duration get _timeout => Duration(seconds: _timeoutSeconds);

  void _syncProxy() {
    final ProxyConfig? current = systemProxy.value;
    if (current == _lastProxy) return;
    final HttpClientAdapter old = _dio.httpClientAdapter;
    _dio.httpClientAdapter = proxyAwareAdapter(current);
    _lastProxy = current;
    old.close();
  }

  /// Clears any tripped circuit breaker state (e.g., for testing or reset).
  void resetCircuits() => _circuits.clear();

  String _circuitKey(TranslationConfig config) => switch (config.provider) {
    TranslationProvider.openai =>
      'openai|${config.baseUrl}|${config.apiKey.hashCode}',
    TranslationProvider.azure => 'azure|${config.azureApiKey.hashCode}',
    _ => config.provider.name,
  };

  void _checkCircuit(TranslationConfig config, {required bool bypass}) {
    if (bypass) return;
    final String key = _circuitKey(config);
    final _CircuitState? state = _circuits[key];
    if (state == null) return;
    if (DateTime.now().isBefore(state.until)) {
      throw state.error;
    }
    _circuits.remove(key);
  }

  void _recordCircuitFailure(
    TranslationConfig config,
    TranslationException error,
  ) {
    final Duration? cooldown = switch (error.kind) {
      TranslationFailureKind.auth => const Duration(seconds: 60),
      TranslationFailureKind.quota => const Duration(seconds: 30),
      _ => null,
    };
    if (cooldown == null) return;
    _circuits[_circuitKey(config)] = _CircuitState(
      DateTime.now().add(cooldown),
      error,
    );
  }

  void _recordCircuitSuccess(TranslationConfig config) {
    _circuits.remove(_circuitKey(config));
  }

  Future<void> _acquireSlot([CancelToken? cancelToken]) async {
    if (cancelToken?.isCancelled ?? false) {
      throw const TranslationException(
        'request cancelled',
        kind: TranslationFailureKind.cancelled,
      );
    }
    if (_inFlight < _maxConcurrency) {
      _inFlight++;
      return;
    }
    final completer = Completer<void>();
    _slotWaiters.add(completer);
    if (cancelToken != null) {
      unawaited(
        cancelToken.whenCancel.then((_) {
          if (_slotWaiters.remove(completer) && !completer.isCompleted) {
            completer.completeError(
              const TranslationException(
                'request cancelled',
                kind: TranslationFailureKind.cancelled,
              ),
            );
          }
        }),
      );
    }
    await completer.future;
  }

  void _releaseSlot() {
    while (_slotWaiters.isNotEmpty) {
      final Completer<void> next = _slotWaiters.removeAt(0);
      if (!next.isCompleted) {
        next.complete();
        return;
      }
    }
    if (_inFlight > 0) _inFlight--;
  }

  Future<void> _awaitInterval([CancelToken? cancelToken]) async {
    if (_intervalMs <= 0) {
      _lastRequestStart = DateTime.now();
      return;
    }
    final wait =
        _intervalMs -
        DateTime.now().difference(_lastRequestStart).inMilliseconds;
    if (wait > 0) {
      await Future<void>.delayed(Duration(milliseconds: wait));
      if (cancelToken?.isCancelled ?? false) {
        throw const TranslationException(
          'request cancelled',
          kind: TranslationFailureKind.cancelled,
        );
      }
    }
    _lastRequestStart = DateTime.now();
  }

  // --- public API -------------------------------------------------------------

  /// Translates [text] with the given [config].
  ///
  /// When `config.singleRequest` is false, DText markup, Textile headings/lists,
  /// and bare ID links are protected with [MarkupProtector] and restored after
  /// translation. Pass [cancelToken] to abort an in-flight request when its
  /// caller disposes.
  Future<TranslationResult> translate({
    required String text,
    required TranslationConfig config,
    CancelToken? cancelToken,
    bool bypassCircuit = false,
  }) async {
    if (text.trim().isEmpty) {
      throw const TranslationException(
        'nothing to translate',
        kind: TranslationFailureKind.structure,
      );
    }
    if (cancelToken?.isCancelled ?? false) {
      throw const TranslationException(
        'request cancelled',
        kind: TranslationFailureKind.cancelled,
      );
    }

    final cache = TranslationCache.instance;
    await cache.ready;
    final cacheKey = _cacheKey(config, text);
    final cached = cache.get(cacheKey);
    if (cached != null) {
      return (text: cached, providerLabel: _providerLabel(config));
    }

    _checkCircuit(config, bypass: bypassCircuit);

    final _InflightRequest? existing = _inflight[cacheKey];
    if (existing != null) {
      existing.callers++;
      return _awaitInflight(existing, config, cancelToken);
    }

    final CancelToken sharedToken = CancelToken();
    final Future<String> future = _executeTranslation(
      text,
      config,
      null,
      cancelToken: sharedToken,
    );
    final entry = _InflightRequest(future, sharedToken);
    _inflight[cacheKey] = entry;

    unawaited(
      future.then(
        (result) {
          cache.put(cacheKey, result);
          _recordCircuitSuccess(config);
          if (identical(_inflight[cacheKey], entry)) {
            _inflight.remove(cacheKey);
          }
        },
        onError: (Object error) {
          if (error is TranslationException) {
            _recordCircuitFailure(config, error);
          }
          if (identical(_inflight[cacheKey], entry)) {
            _inflight.remove(cacheKey);
          }
        },
      ),
    );

    return _awaitInflight(entry, config, cancelToken);
  }

  Future<TranslationResult> _awaitInflight(
    _InflightRequest entry,
    TranslationConfig config,
    CancelToken? callerToken,
  ) async {
    if (callerToken == null) {
      final String result = await entry.future;
      return (text: result, providerLabel: _providerLabel(config));
    }
    final completer = Completer<TranslationResult>();
    bool callerReleased = false;
    void releaseCaller() {
      if (callerReleased) return;
      callerReleased = true;
      entry.callers--;
      if (entry.callers <= 0 && !entry.cancelToken.isCancelled) {
        entry.cancelToken.cancel('all callers cancelled');
      }
    }

    unawaited(
      callerToken.whenCancel.then((_) {
        releaseCaller();
        if (!completer.isCompleted) {
          completer.completeError(
            const TranslationException(
              'request cancelled',
              kind: TranslationFailureKind.cancelled,
            ),
          );
        }
      }),
    );

    unawaited(
      entry.future.then(
        (value) {
          if (!completer.isCompleted) {
            completer.complete((
              text: value,
              providerLabel: _providerLabel(config),
            ));
          }
        },
        onError: (Object error, StackTrace stack) {
          if (!completer.isCompleted) {
            completer.completeError(error, stack);
          }
        },
      ),
    );

    return completer.future;
  }

  String _cacheKey(TranslationConfig config, String text) => [
    config.provider.name,
    if (config.provider == TranslationProvider.openai) config.model else '',
    config.targetLanguage,
    text,
  ].join('|');

  Future<List<String>> fetchModels(TranslationConfig config) async {
    if (config.apiKey.trim().isEmpty) {
      throw const TranslationException(
        'no API key configured',
        kind: TranslationFailureKind.auth,
      );
    }
    _syncProxy();
    final headers = {
      'Authorization': 'Bearer ${config.apiKey}',
      'Accept': 'application/json',
    };
    try {
      final response = await _dio.get(
        config.openaiModelsUrl,
        options: Options(headers: headers),
      );
      _validateStatus(response);
      final data = response.data;
      if (data is! Map || data['data'] is! List) {
        throw const TranslationException(
          'unexpected response format',
          kind: TranslationFailureKind.structure,
        );
      }
      final models = [
        for (final model in data['data'] as List)
          if (model is Map && model['id'] is String) model['id'] as String,
      ]..sort();
      if (models.isEmpty) {
        throw const TranslationException(
          'no models returned',
          kind: TranslationFailureKind.structure,
        );
      }
      return models;
    } on TranslationException {
      rethrow;
    } on DioException catch (error) {
      throw _dioError(error);
    } on Object catch (error) {
      throw TranslationException('$error');
    }
  }

  /// Runs one request without retries for diagnostic inspection.
  Future<TranslationProbe> probe(TranslationConfig config, String text) async {
    final log = _ProbeLog();
    final watch = Stopwatch()..start();
    try {
      final parsed = await _executeTranslation(text, config, log, retry: false);
      watch.stop();
      return TranslationProbe(
        status: log.status,
        elapsedMs: watch.elapsedMilliseconds,
        parsed: parsed,
        rawBody: log.rawBody,
        responseHeaders: log.responseHeaders,
        requestMethod: log.requestMethod,
        requestUrl: log.requestUrl,
        requestHeaders: log.requestHeaders ?? const {},
        requestBody: log.requestBody,
      );
    } on TranslationException catch (error) {
      watch.stop();
      return TranslationProbe(
        status: log.status ?? error.code,
        elapsedMs: watch.elapsedMilliseconds,
        rawBody: log.rawBody,
        responseHeaders: log.responseHeaders,
        error: error.message,
        errorDetail: error.detail,
        requestMethod: log.requestMethod,
        requestUrl: log.requestUrl,
        requestHeaders: log.requestHeaders ?? const {},
        requestBody: log.requestBody,
      );
    } on Object catch (error) {
      watch.stop();
      return TranslationProbe(
        status: log.status,
        elapsedMs: watch.elapsedMilliseconds,
        rawBody: log.rawBody,
        responseHeaders: log.responseHeaders,
        error: '$error',
        requestMethod: log.requestMethod,
        requestUrl: log.requestUrl,
        requestHeaders: log.requestHeaders ?? const {},
        requestBody: log.requestBody,
      );
    }
  }

  String _providerLabel(TranslationConfig config) => switch (config.provider) {
    TranslationProvider.google => TranslationProvider.google.label,
    TranslationProvider.googleChrome => TranslationProvider.googleChrome.label,
    TranslationProvider.microsoft => TranslationProvider.microsoft.label,
    TranslationProvider.azure => TranslationProvider.azure.label,
    TranslationProvider.openai => config.model,
  };

  // ---------------------------------------------------------------------------
  // Execution pipeline (MarkupProtector + Edge keyless / generic profile)
  // ---------------------------------------------------------------------------

  Future<String> _executeTranslation(
    String text,
    TranslationConfig config,
    _ProbeLog? log, {
    bool retry = true,
    CancelToken? cancelToken,
  }) async {
    _syncProxy();
    final MarkupProtector? protector = config.singleRequest
        ? null
        : MarkupProtector();
    final String prepared = protector != null ? protector.protect(text) : text;
    final String raw =
        config.provider == TranslationProvider.microsoft &&
            !config.hasCustomProfile
        ? await _runEdgeBuiltIn(
            prepared,
            config,
            log,
            retry: retry,
            cancelToken: cancelToken,
          )
        : await _runProfile(
            prepared,
            config,
            log,
            retry: retry,
            cancelToken: cancelToken,
          );
    return protector != null ? protector.restore(raw) : raw;
  }

  // ---------------------------------------------------------------------------
  // Built-in Microsoft Edge keyless JWT engine
  // ---------------------------------------------------------------------------

  Future<String> _runEdgeBuiltIn(
    String text,
    TranslationConfig config,
    _ProbeLog? log, {
    bool retry = true,
    CancelToken? cancelToken,
  }) async {
    final chunks = config.singleRequest
        ? [text]
        : splitText(
            text,
            maxChars: _maxTextLength > 0 ? _maxTextLength : 10000,
            maxParagraphs: _maxParagraphs,
          );
    final parts = <String>[];
    for (final chunk in chunks) {
      if (chunk.trim().isEmpty) {
        parts.add(chunk);
        continue;
      }
      parts.add(
        await _requestEdgeChunk(
          chunk,
          config,
          log,
          retry: retry,
          cancelToken: cancelToken,
        ),
      );
    }
    return parts.join();
  }

  Future<String> _getEdgeToken({CancelToken? cancelToken}) async {
    final DateTime now = DateTime.now();
    if (_edgeToken != null &&
        _edgeToken!.isNotEmpty &&
        _edgeTokenExpiresAt != null &&
        now.isBefore(_edgeTokenExpiresAt!)) {
      return _edgeToken!;
    }
    final Response<String> response;
    try {
      response = await _dio.get<String>(
        _edgeAuthUrl,
        cancelToken: cancelToken,
        options: Options(
          responseType: ResponseType.plain,
          headers: const {'User-Agent': _edgeUserAgent},
          connectTimeout: _timeout,
          receiveTimeout: _timeout,
        ),
      );
    } on DioException catch (error) {
      throw _dioError(error);
    }
    _validateStatus(response);
    final String? token = response.data?.trim();
    if (token == null || token.isEmpty) {
      throw const TranslationException(
        'empty translation',
        kind: TranslationFailureKind.auth,
      );
    }
    _edgeToken = token;
    _edgeTokenExpiresAt =
        _parseJwtExpiry(token) ?? now.add(const Duration(minutes: 9));
    return token;
  }

  DateTime? _parseJwtExpiry(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payload = jsonDecode(utf8.decode(base64Url.decode(normalized)));
      if (payload is Map && payload['exp'] is num) {
        final expSeconds = (payload['exp'] as num).toInt();
        return DateTime.fromMillisecondsSinceEpoch(
          expSeconds * 1000,
          isUtc: true,
        ).toLocal().subtract(const Duration(seconds: 60));
      }
    } on Object {
      return null;
    }
    return null;
  }

  Future<String> _requestEdgeChunk(
    String chunk,
    TranslationConfig config,
    _ProbeLog? log, {
    required bool retry,
    CancelToken? cancelToken,
  }) async {
    final String toLang = edgeEngineLanguage(config.targetLanguage);
    final String url = '$_edgeTranslateUrl?api-version=3.0&to=$toLang';
    final String body = jsonEncode([
      {'Text': chunk},
    ]);

    for (var attempt = 0; ; attempt++) {
      try {
        await _acquireSlot(cancelToken);
        try {
          await _awaitInterval(cancelToken);
          Future<Response<dynamic>> send(String token) {
            final headers = <String, String>{
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
              'User-Agent': _edgeUserAgent,
            };
            if (log != null) {
              log.requestMethod = 'POST';
              log.requestUrl = url;
              log.requestHeaders = {
                ...headers,
                'Authorization': 'Bearer <edge-jwt>',
              };
              log.requestBody = body;
            }
            return _dio.post<dynamic>(
              url,
              data: body,
              cancelToken: cancelToken,
              options: Options(
                headers: headers,
                connectTimeout: _timeout,
                sendTimeout: _timeout,
                receiveTimeout: _timeout,
              ),
            );
          }

          String token = await _getEdgeToken(cancelToken: cancelToken);
          Response<dynamic> response = await send(token);
          if (response.statusCode == 401 || response.statusCode == 403) {
            _edgeToken = null;
            _edgeTokenExpiresAt = null;
            token = await _getEdgeToken(cancelToken: cancelToken);
            response = await send(token);
          }
          if (log != null) {
            log.status = response.statusCode;
            log.rawBody = _responseBody(response);
            log.responseHeaders = _rawResponseHeaders(response);
          }
          _validateStatus(response);
          return _extractTranslation(
            response,
            defaultRequestProfile(TranslationProvider.microsoft),
          );
        } finally {
          _releaseSlot();
        }
      } on DioException catch (error) {
        final translated = _dioError(error);
        if (!retry || attempt >= _retryCount || !_retryable(translated)) {
          throw translated;
        }
        await _retryDelay(attempt);
      } on TranslationException catch (error) {
        if (!retry || attempt >= _retryCount || !_retryable(error)) rethrow;
        await _retryDelay(attempt);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Generic profile executor
  // ---------------------------------------------------------------------------

  void _checkProviderKey(TranslationConfig config) {
    final missing = switch (config.provider) {
      TranslationProvider.openai => config.apiKey.trim().isEmpty,
      TranslationProvider.azure => config.azureApiKey.trim().isEmpty,
      _ => false,
    };
    if (missing) {
      throw const TranslationException(
        'no API key configured',
        kind: TranslationFailureKind.auth,
      );
    }
  }

  Map<String, String> _baseVars(TranslationConfig config, String text) =>
      translationTemplateVars(config, text);

  Future<String> _runProfile(
    String text,
    TranslationConfig config,
    _ProbeLog? log, {
    bool retry = true,
    CancelToken? cancelToken,
  }) async {
    _checkProviderKey(config);
    final profile = config.profile;
    final vars = _baseVars(config, text);
    final headers = {
      for (final entry in profile.headers)
        if (entry.key.trim().isNotEmpty)
          entry.key.trim(): renderPlainTemplate(entry.value, vars),
    };
    final contentType = profile.effectiveContentType();
    if (contentType != null) headers['Content-Type'] = contentType;

    final chunks = config.singleRequest
        ? [text]
        : splitText(
            text,
            maxChars: _maxTextLength > 0 ? _maxTextLength : null,
            maxParagraphs: _maxParagraphs,
            maxEncoded: profile.isGet ? 1200 : null,
          );
    final parts = <String>[];
    try {
      for (final chunk in chunks) {
        if (chunk.trim().isEmpty) {
          parts.add(chunk);
          continue;
        }
        final chunkVars = {...vars, 'text': chunk};
        final url = buildRequestUrl(profile, chunkVars);
        final body = profile.isGet
            ? null
            : renderJsonTemplate(profile.body, chunkVars);
        if (log != null) {
          log.requestMethod = profile.isGet ? 'GET' : 'POST';
          log.requestUrl = url;
          log.requestHeaders = Map.of(headers);
          log.requestBody = body;
        }
        parts.add(
          await _requestChunk(
            url,
            body,
            headers,
            profile,
            log,
            retry: retry,
            cancelToken: cancelToken,
          ),
        );
      }
    } on TranslationException {
      rethrow;
    } on DioException catch (error) {
      throw _dioError(error);
    } on FormatException catch (error) {
      throw TranslationException(
        'unexpected response format',
        detail: error.message,
        kind: TranslationFailureKind.structure,
      );
    } on Object catch (error) {
      throw TranslationException('$error');
    }
    return parts.join();
  }

  Future<String> _requestChunk(
    String url,
    String? body,
    Map<String, String> headers,
    TranslationRequestProfile profile,
    _ProbeLog? log, {
    required bool retry,
    CancelToken? cancelToken,
  }) async {
    for (var attempt = 0; ; attempt++) {
      try {
        await _acquireSlot(cancelToken);
        try {
          await _awaitInterval(cancelToken);
          final response = await _dio.request<dynamic>(
            url,
            data: body,
            cancelToken: cancelToken,
            options: Options(
              method: profile.isGet ? 'GET' : 'POST',
              headers: headers,
              connectTimeout: _timeout,
              sendTimeout: _timeout,
              receiveTimeout: _timeout,
            ),
          );
          if (log != null) {
            log.status = response.statusCode;
            log.rawBody = _responseBody(response);
            log.responseHeaders = _rawResponseHeaders(response);
          }
          _validateStatus(response);
          return _extractTranslation(response, profile);
        } finally {
          _releaseSlot();
        }
      } on DioException catch (error) {
        final translated = _dioError(error);
        if (!retry || attempt >= _retryCount || !_retryable(translated)) {
          throw translated;
        }
        await _retryDelay(attempt);
      } on TranslationException catch (error) {
        if (!retry || attempt >= _retryCount || !_retryable(error)) rethrow;
        await _retryDelay(attempt);
      }
    }
  }

  bool _retryable(TranslationException error) =>
      error.kind.isRetryable &&
      error.message != 'no API key configured' &&
      error.message != 'invalid API key' &&
      error.message != 'request cancelled';

  Future<void> _retryDelay(int attempt) => Future<void>.delayed(
    Duration(milliseconds: min(500 * (attempt + 1), 3000)),
  );

  String _extractTranslation(
    Response response,
    TranslationRequestProfile profile,
  ) {
    final rule = profile.parsePath.trim();
    if (rule.isEmpty) {
      final body = _responseBody(response);
      final result = _postProcess(body, profile);
      if (result.trim().isEmpty) {
        throw const TranslationException(
          'empty translation',
          kind: TranslationFailureKind.structure,
        );
      }
      return result;
    }
    var data = response.data;
    if (data is String) {
      final trimmed = data.trim();
      if (trimmed.isEmpty) {
        throw const TranslationException(
          'unexpected response format',
          kind: TranslationFailureKind.structure,
        );
      }
      try {
        data = jsonDecode(trimmed);
      } on FormatException {
        throw const TranslationException(
          'unexpected response format',
          kind: TranslationFailureKind.structure,
        );
      }
    }
    final value = resolveJsonPath(data, rule);
    final result = _postProcess('$value', profile);
    if (result.trim().isEmpty) {
      throw const TranslationException(
        'empty translation',
        kind: TranslationFailureKind.structure,
      );
    }
    return result;
  }

  String _postProcess(String content, TranslationRequestProfile profile) {
    var result = content;
    if (profile.stripThink) {
      result = result
          .replaceAll(RegExp(r'<think>[\s\S]*?</think>', multiLine: true), '')
          .trim();
      final fence = RegExp(r'^```[a-zA-Z]*\n([\s\S]*)\n```$');
      final match = fence.firstMatch(result);
      if (match != null) result = match.group(1)!.trim();
    }
    return result;
  }

  String _responseBody(Response response) {
    final data = response.data;
    if (data is String) return data;
    if (data == null) return '';
    try {
      return jsonEncode(data);
    } on Object {
      return '$data';
    }
  }

  String _rawResponseHeaders(Response response) {
    final buffer = StringBuffer();
    final status = response.statusCode;
    if (status != null) {
      final message = response.statusMessage?.trim() ?? '';
      buffer.writeln(
        message.isEmpty ? 'HTTP $status' : 'HTTP $status $message',
      );
    }
    response.headers.map.forEach((key, values) {
      buffer.writeln('$key: ${values.join(', ')}');
    });
    return buffer.toString().trim();
  }

  @visibleForTesting
  static List<String> splitText(
    String text, {
    int? maxChars,
    int maxParagraphs = 0,
    int? maxEncoded,
  }) {
    if (maxChars == null && maxEncoded == null && maxParagraphs <= 0) {
      return [text];
    }
    bool rawOver(String value) => maxChars != null && value.length > maxChars;
    bool encodedOver(String value) =>
        maxEncoded != null && Uri.encodeComponent(value).length > maxEncoded;

    final chunks = <String>[];
    final pending = <String>[];
    for (final line in text.split('\n')) {
      if (pending.isNotEmpty) {
        final candidate = '${pending.join('\n')}\n$line';
        final tooMany = maxParagraphs > 0 && pending.length >= maxParagraphs;
        if (rawOver(candidate) || encodedOver(candidate) || tooMany) {
          chunks.add('${pending.join('\n')}\n');
          pending.clear();
        }
      }
      var remaining = line;
      while (rawOver(remaining) || encodedOver(remaining)) {
        var cut = remaining.length;
        if (maxChars != null && cut > maxChars) cut = maxChars;
        if (maxEncoded != null) {
          final fit = _maxEncodedPrefix(remaining, maxEncoded);
          if (fit < cut) cut = fit;
        }
        // Avoid slicing inside a MarkupProtector placeholder (\uE000...\uE001).
        final int lastOpen = remaining.lastIndexOf('\uE000', cut - 1);
        if (lastOpen > 0) {
          final int close = remaining.indexOf('\uE001', lastOpen);
          if (close >= cut) {
            cut = lastOpen;
          }
        }
        if (cut < 1) cut = 1;
        chunks.add(remaining.substring(0, cut));
        remaining = remaining.substring(cut);
      }
      pending.add(remaining);
    }
    if (pending.isNotEmpty) chunks.add(pending.join('\n'));
    return chunks.where((chunk) => chunk.isNotEmpty).toList();
  }

  static int _maxEncodedPrefix(String value, int maxEncoded) {
    var lo = 1;
    var hi = value.length;
    var best = 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (Uri.encodeComponent(value.substring(0, mid)).length <= maxEncoded) {
        best = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return best;
  }

  void _validateStatus(Response response) {
    final status = response.statusCode ?? 0;
    if (status >= 200 && status < 300) return;
    final detail = _responseDetail(response);
    if (status == 401 || status == 403) {
      throw TranslationException(
        'invalid API key',
        code: status,
        detail: detail,
        kind: TranslationFailureKind.auth,
      );
    }
    if (status == 402 || status == 429) {
      throw TranslationException(
        'rate limited',
        code: status,
        detail: detail,
        kind: TranslationFailureKind.quota,
      );
    }
    throw TranslationException(
      'server error ($status)',
      code: status,
      detail: detail,
      kind: status >= 500
          ? TranslationFailureKind.network
          : TranslationFailureKind.unknown,
    );
  }

  String? _responseDetail(Response response) {
    final body = _responseBody(response).trim();
    if (body.isEmpty) return null;
    return body.length <= 200 ? body : '${body.substring(0, 200)}…';
  }

  TranslationException _dioError(DioException error) {
    final response = error.response;
    final status = response?.statusCode;
    final detail = response == null ? null : _responseDetail(response);
    final message = _dioErrorMessage(error);
    final TranslationFailureKind kind = switch (error.type) {
      DioExceptionType.cancel => TranslationFailureKind.cancelled,
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => TranslationFailureKind.network,
      DioExceptionType.badResponse =>
        (status == 401 || status == 403)
            ? TranslationFailureKind.auth
            : (status == 402 || status == 429)
            ? TranslationFailureKind.quota
            : TranslationFailureKind.network,
      _ => TranslationFailureKind.network,
    };
    return TranslationException(
      message,
      code: status,
      detail: detail,
      kind: kind,
    );
  }

  String _dioErrorMessage(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return 'connection timed out';
      case DioExceptionType.connectionError:
        return 'connection failed';
      case DioExceptionType.badResponse:
        final status = error.response?.statusCode ?? 0;
        if (status == 401 || status == 403) return 'invalid API key';
        if (status == 402 || status == 429) return 'rate limited';
        return 'server error ($status)';
      case DioExceptionType.cancel:
        return 'request cancelled';
      default:
        return 'network error';
    }
  }
}

class _ProbeLog {
  int? status;
  String? rawBody;
  String? responseHeaders;
  String? requestMethod;
  String? requestUrl;
  Map<String, String>? requestHeaders;
  String? requestBody;
}
