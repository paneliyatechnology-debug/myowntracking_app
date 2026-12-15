import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../constants/app_constants.dart';
import 'local_storage_service.dart';

class RestApiException implements Exception {
  RestApiException(this.statusCode, this.message);

  final int statusCode;
  final String message;

  @override
  String toString() => message;
}

/// Converts HTTP failures into safe copy for UI. Backend stack traces and ORM
/// diagnostics must never reach a customer-facing screen.
String apiErrorMessage(
  Object error, {
  String fallback = 'Something went wrong. Please try again.',
}) {
  if (error is! RestApiException) return fallback;
  return error.message;
}

class RestApiClient {
  RestApiClient(this._storage, {http.Client? httpClient, this.onSessionExpired})
    : _client = httpClient ?? http.Client(),
      _hasCustomClient = httpClient != null;

  final LocalStorageService _storage;
  final http.Client _client;
  final bool _hasCustomClient;
  final Future<void> Function()? onSessionExpired;

  Future<bool>? _refreshInFlight;
  Future<String>? _discoveryInFlight;
  String? _cachedAutoBaseUrl;

  String get baseUrl {
    if (!ApiConfig.shouldAutoDiscover(_storage)) {
      return ApiConfig.resolveBaseUrl(_storage);
    }
    return _cachedAutoBaseUrl ?? ApiConfig.resolveBaseUrl(_storage);
  }

  String? get accessToken =>
      _storage.readMap(AppConstants.prefAccessToken)?['token']?.toString();

  String? get refreshToken =>
      _storage.readMap(AppConstants.prefRefreshToken)?['token']?.toString();

  Future<void> saveTokens({
    required String access,
    required String refresh,
  }) async {
    await _storage.writeMap(AppConstants.prefAccessToken, {'token': access});
    await _storage.writeMap(AppConstants.prefRefreshToken, {'token': refresh});
  }

  Future<void> clearTokens() async {
    await _storage.writeMap(AppConstants.prefAccessToken, null);
    await _storage.writeMap(AppConstants.prefRefreshToken, null);
  }

  Uri _uri(String path, [Map<String, String>? queryParams]) {
    final normalized = path.startsWith('/') ? path : '/$path';
    final uri = Uri.parse('$baseUrl$normalized');
    if (queryParams == null || queryParams.isEmpty) return uri;
    return uri.replace(queryParameters: queryParams);
  }

  Future<dynamic> get(
    String path, {
    Map<String, String>? query,
    bool authenticated = true,
  }) => _requestJson('GET', path, query: query, authenticated: authenticated);

  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) => _requestJson(
    'POST',
    path,
    body: body,
    query: query,
    authenticated: authenticated,
  );

  Future<dynamic> patch(
    String path, {
    Object? body,
    bool authenticated = true,
  }) => _requestJson('PATCH', path, body: body, authenticated: authenticated);

  Future<dynamic> delete(String path, {bool authenticated = true}) =>
      _requestJson('DELETE', path, authenticated: authenticated);

  Future<Uint8List?> getBytes(String path) async {
    final res = await _sendWithRefresh(
      () async => _client.get(_uri(path), headers: _headers(true)),
      authenticated: true,
    );
    if (res.statusCode >= 200 && res.statusCode < 300) {
      return res.bodyBytes;
    }
    return null;
  }

  Future<Map<String, dynamic>> uploadMultipart(
    String path, {
    required String fileField,
    required Uint8List bytes,
    required String fileName,
    String? mimeType,
    required Map<String, String> fields,
  }) async {
    Future<http.Response> sendOnce() async {
      final req = http.MultipartRequest('POST', _uri(path));
      final token = accessToken;
      if (token != null && token.isNotEmpty) {
        req.headers['Authorization'] = 'Bearer $token';
      }
      req.fields.addAll(fields);
      req.files.add(
        http.MultipartFile.fromBytes(
          fileField,
          bytes,
          filename: fileName,
          contentType: mimeType != null
              ? http.MediaType.parse(mimeType)
              : http.MediaType('image', 'jpeg'),
        ),
      );
      final streamed = await req.send().timeout(const Duration(seconds: 30));
      return http.Response.fromStream(streamed);
    }

    final res = await _sendWithRefresh(sendOnce, authenticated: true);
    final decoded = _unwrapResponse(res);
    if (decoded is Map<String, dynamic>) return decoded;
    return {'data': decoded};
  }

  Map<String, String> _headers(bool authenticated) {
    final token = accessToken;
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (authenticated && token != null && token.isNotEmpty)
        'Authorization': 'Bearer $token',
    };
  }

  Future<dynamic> _requestJson(
    String method,
    String path, {
    Object? body,
    Map<String, String>? query,
    required bool authenticated,
  }) async {
    Future<http.Response> sendOnce() {
      final uri = _uri(path, query);
      final headers = _headers(authenticated);
      final encoded = body != null ? jsonEncode(body) : null;
      switch (method) {
        case 'GET':
          return _client
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 20));
        case 'POST':
          return _client
              .post(uri, headers: headers, body: encoded)
              .timeout(const Duration(seconds: 30));
        case 'PATCH':
          return _client
              .patch(uri, headers: headers, body: encoded)
              .timeout(const Duration(seconds: 30));
        case 'DELETE':
          return _client
              .delete(uri, headers: headers)
              .timeout(const Duration(seconds: 20));
        default:
          throw UnsupportedError('Unsupported HTTP method: $method');
      }
    }

    final res = await _sendWithRefresh(sendOnce, authenticated: authenticated);
    return _unwrapResponse(res);
  }

  Future<String> _ensureResolvedBaseUrl() async {
    if (_hasCustomClient || !ApiConfig.shouldAutoDiscover(_storage)) {
      return baseUrl;
    }
    if (_cachedAutoBaseUrl != null) {
      return _cachedAutoBaseUrl!;
    }
    if (_discoveryInFlight != null) {
      return _discoveryInFlight!;
    }

    final completer = Completer<String>();
    _discoveryInFlight = completer.future;
    try {
      final candidates = ApiConfig.androidAutoCandidates;
      final winner = Completer<(String url, bool verified)>();
      var pending = candidates.length;

      for (final candidate in candidates) {
        unawaited(() async {
          try {
            final res = await _client
                .get(Uri.parse('$candidate/health'))
                .timeout(const Duration(seconds: 5));
            if (res.statusCode >= 200 &&
                res.statusCode < 300 &&
                !winner.isCompleted) {
              winner.complete((candidate, true));
              return;
            }
          } catch (_) {
            // Try remaining candidates.
          }
          pending -= 1;
          if (pending == 0 && !winner.isCompleted) {
            winner.complete((ApiConfig.resolveBaseUrl(_storage), false));
          }
        }());
      }

      final (resolved, verified) = await winner.future;
      if (verified && resolved.isNotEmpty) {
        _cachedAutoBaseUrl = resolved;
      }
      completer.complete(resolved);
      return resolved;
    } catch (_) {
      final fallback = ApiConfig.resolveBaseUrl(_storage);
      completer.complete(fallback);
      return fallback;
    } finally {
      _discoveryInFlight = null;
    }
  }

  Future<http.Response> _sendWithRefresh(
    Future<http.Response> Function() execute, {
    required bool authenticated,
  }) async {
    await _ensureResolvedBaseUrl();

    Future<http.Response> runSafely({bool allowRediscovery = true}) async {
      try {
        return await execute();
      } on TimeoutException {
        _cachedAutoBaseUrl = null;
        if (allowRediscovery &&
            !_hasCustomClient &&
            ApiConfig.shouldAutoDiscover(_storage)) {
          await _ensureResolvedBaseUrl();
          return runSafely(allowRediscovery: false);
        }
        throw RestApiException(
          408,
          'Request to $baseUrl timed out. Ensure SmartMeet Backend is running and both phone & PC are on the same Wi-Fi network.',
        );
      } on http.ClientException catch (e) {
        _cachedAutoBaseUrl = null;
        if (allowRediscovery &&
            !_hasCustomClient &&
            ApiConfig.shouldAutoDiscover(_storage)) {
          await _ensureResolvedBaseUrl();
          return runSafely(allowRediscovery: false);
        }
        throw RestApiException(
          503,
          'Cannot reach $baseUrl (${e.message}). Check that the backend is running and the configured API URL is reachable.',
        );
      }
    }

    final first = await runSafely();
    if (!authenticated || first.statusCode != 401) {
      return first;
    }
    final refreshed = await _tryRefresh();
    if (!refreshed) {
      return first;
    }
    return runSafely();
  }

  Future<bool> _tryRefresh() async {
    if (_refreshInFlight != null) {
      return _refreshInFlight!;
    }
    final completer = Completer<bool>();
    _refreshInFlight = completer.future;

    try {
      final currentRefresh = refreshToken;
      if (currentRefresh == null || currentRefresh.isEmpty) {
        await clearTokens();
        await onSessionExpired?.call();
        completer.complete(false);
        return false;
      }

      final res = await _client
          .post(
            _uri('/auth/refresh'),
            headers: {
              'Accept': 'application/json',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'refreshToken': currentRefresh}),
          )
          .timeout(const Duration(seconds: 20));

      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = _unwrapResponse(res);
        if (decoded is Map &&
            decoded['accessToken'] != null &&
            decoded['refreshToken'] != null) {
          await saveTokens(
            access: decoded['accessToken'].toString(),
            refresh: decoded['refreshToken'].toString(),
          );
          completer.complete(true);
          return true;
        }
      }

      await clearTokens();
      await onSessionExpired?.call();
      completer.complete(false);
      return false;
    } catch (_) {
      completer.complete(false);
      return false;
    } finally {
      _refreshInFlight = null;
    }
  }

  dynamic _unwrapResponse(http.Response res) {
    dynamic decoded;
    try {
      decoded = res.body.isNotEmpty ? jsonDecode(res.body) : null;
    } catch (_) {
      decoded = res.body;
    }

    if (res.statusCode >= 200 && res.statusCode < 300) {
      if (decoded is Map<String, dynamic> && decoded.containsKey('data')) {
        return decoded['data'];
      }
      return decoded;
    }

    var message = 'Request failed (${res.statusCode})';
    if (decoded is Map) {
      final rawMsg = decoded['message'];
      if (rawMsg is List && rawMsg.isNotEmpty) {
        message = rawMsg.join('; ');
      } else if (rawMsg != null && rawMsg.toString().isNotEmpty) {
        message = rawMsg.toString();
      } else if (decoded['error'] != null) {
        message = decoded['error'].toString();
      }
    }
    throw RestApiException(
      res.statusCode,
      _safeErrorMessage(message, res.statusCode),
    );
  }

  String _safeErrorMessage(String message, int statusCode) {
    final normalized = message.toLowerCase();
    final exposesServerInternals =
        normalized.contains('prisma') ||
        normalized.contains('findfirst') ||
        normalized.contains('invocation') ||
        normalized.contains('stack trace') ||
        normalized.contains('/src/') ||
        normalized.contains('exception:');

    if (exposesServerInternals || statusCode >= 500) {
      return 'The request could not be completed right now. Please try again shortly.';
    }
    return message;
  }
}
