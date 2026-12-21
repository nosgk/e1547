import 'dart:convert';
import 'dart:io';

import 'package:deep_pick/deep_pick.dart';
import 'package:dio/dio.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:pub_semver/pub_semver.dart';

class AppInfoClient {
  AppInfoClient({required this.queryCache, ProxyConfig? proxy}) {
    _dio.httpClientAdapter = DrainingAdapter(proxyAwareAdapter(proxy));
    _dio.interceptors.add(LoggingDioInterceptor());
    _dio.interceptors.add(AbortedCancelInterceptor());
  }

  final AppInfo info = AppInfo.instance;
  final CachedQuery queryCache;
  late final Dio _dio = Dio(
    BaseOptions(
      headers: {HttpHeaders.userAgentHeader: info.userAgent},
      connectTimeout: const Duration(seconds: 30),
      receiveTimeout: const Duration(seconds: 30),
    ),
  );

  void dispose() => _dio.close();

  Future<List<AppVersion>> getVersions() async {
    if (kDebugMode) return []; // Do not check for updates in debug mode
    return _dio
        .get('https://api.github.com/repos/${info.github}/releases')
        .then((response) {
          try {
            return pick(response.data).asListOrEmpty(
              (e) => pick(e.asMapOrThrow()).letOrThrow(
                (e) => AppVersion(
                  version: AppVersion.parseVersion(
                    e('tag_name').asStringOrThrow(),
                  ),
                  name: e('name').asStringOrNull() ?? '',
                  description: e('body').asStringOrNull() ?? '',
                  date: e('published_at').asDateTimeOrThrow(),
                  binaries: e('assets').asListOrEmpty(
                    (e) => e('name').asStringOrThrow().split('.').last,
                  ),
                ),
              ),
            );
          } on PickException catch (e) {
            throw AppUpdaterException(
              requestOptions: response.requestOptions,
              response: response,
              error: e,
            );
          } on FormatException catch (e) {
            throw AppUpdaterException(
              requestOptions: response.requestOptions,
              response: response,
              error: e,
            );
          }
        });
  }

  /// Retrieves versions which are newer than the currently installed one.
  ///
  /// If the app was installed via a store,
  /// versions newer than 7 days will be ignored.
  ///
  /// This is because we give the store a chance to automatically update the app.
  Future<List<AppVersion>> getNewVersions({bool beta = false}) async {
    List<AppVersion> versions = List.of(await getVersions());
    AppVersion current = AppVersion(
      version: AppVersion.parseVersion('${info.version}+${info.buildNumber}'),
    );

    // Remove prior versions
    versions.removeWhere(
      (e) =>
          e.version.compareTo(current.version) < 1 ||
          (!beta && Version.prioritize(e.version, current.version) < 1),
    );

    // Remove versions which do not contain our desired binary
    String? binary;
    if (Platform.isAndroid) {
      binary = 'apk';
    } else if (Platform.isIOS) {
      binary = 'ipa';
    } else if (Platform.isWindows) {
      // enable this when releasing windows
      // binary = 'exe';
    }
    if (binary != null) {
      versions.removeWhere((e) => !(e.binaries?.contains(binary) ?? false));
    }

    // Remove versions newer than 7 days if the app has been installed from a store
    if (info.source.isFromStore) {
      versions.removeWhere(
        (e) =>
            (e.date?.isAfter(
              DateTime.now().subtract(const Duration(days: 7)),
            )) ??
            false,
      );
    }

    return versions;
  }

  /// Returns the latest release URL.
  String latestReleaseUrl() =>
      'https://github.com/${AppInfo.instance.github!}/releases/latest';

  /// Returns donors bundled statically with the app.
  ///
  /// These can be used as a fallback in case the GitHub API is not available.
  Future<List<Donor>> getBundledDonors() async {
    String raw = await rootBundle.loadString('assets/static/donations.json');
    return (json.decode(raw) as List<dynamic>)
        .map((e) => Donor.fromJson(e))
        .toList();
  }

  /// Returns donors from the GitHub repository.
  Future<List<Donor>> getDonors() async {
    List<dynamic> donors = await _dio
        .get(
          'https://raw.githubusercontent.com/${AppInfo.instance.github}/master/assets/static/donations.json',
        )
        .then((e) => jsonDecode(e.data));
    return donors.map((e) => Donor.fromJson(e)).toList();
  }
}

class AppVersion {
  /// Represents an App version with name, description and version number.
  AppVersion({
    required this.version,
    this.name,
    this.description,
    this.date,
    this.binaries,
  });

  /// Parses a semantic version string, tolerating an optional leading `v`/`V`.
  static Version parseVersion(String raw) =>
      Version.parse(raw.trim().replaceFirst(RegExp(r'^[vV]'), ''));

  /// Name of this version.
  final String? name;

  /// Description of this version.
  final String? description;

  /// The version. Should follow pub.dev semver standards.
  final Version version;

  /// Date of the release.
  final DateTime? date;

  /// List of file extensions of available binaries.
  final List<String>? binaries;
}

typedef AppUpdaterException = DioException;
