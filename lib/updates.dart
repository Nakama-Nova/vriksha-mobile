import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';

/// A newer version of this app that the server knows about.
class AppUpdate {
  AppUpdate(this.version, this.notes, this.sizeBytes, [this.sha256 = '']);
  final String version;
  final String notes;
  final int sizeBytes;
  final String sha256;

  String get sizeLabel => '${(sizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

enum InstallResult { started, needsPermission, openedBrowser }

class UpdateException implements Exception {
  UpdateException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Platform bridge to Android's FileProvider + package installer.
abstract class NativeUpdater {
  Future<String> cacheDir();
  Future<String> sha256File(String path);
  Future<bool> canRequestPackageInstalls();
  Future<void> openInstallPermissionSettings();
  Future<void> installApk(String path);
}

class MethodChannelUpdater implements NativeUpdater {
  static const _channel = MethodChannel('studio.vriksha.vriksha_capture/updater');

  @override
  Future<String> cacheDir() async => (await _channel.invokeMethod<String>('getCacheDir'))!;

  @override
  Future<String> sha256File(String path) async =>
      (await _channel.invokeMethod<String>('sha256File', {'path': path}))!;

  @override
  Future<bool> canRequestPackageInstalls() async =>
      (await _channel.invokeMethod<bool>('canRequestPackageInstalls')) ?? true;

  @override
  Future<void> openInstallPermissionSettings() async {
    await _channel.invokeMethod<void>('openInstallPermissionSettings');
  }

  @override
  Future<void> installApk(String path) async {
    await _channel.invokeMethod<void>('installApk', {'path': path});
  }
}

/// "1.10.0" is newer than "1.9.3"; anything that is not x.y.z counts as not newer.
bool isNewer(String candidate, String installed) {
  List<int>? parse(String v) {
    final m = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)').firstMatch(v.trim());
    return m == null ? null : [for (var i = 1; i <= 3; i++) int.parse(m.group(i)!)];
  }

  final a = parse(candidate), b = parse(installed);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}

class UpdateChecker {
  UpdateChecker(
    this.api, {
    Future<String> Function()? installedVersion,
    NativeUpdater? native,
    http.Client? httpClient,
  })  : _installed = installedVersion ?? (() async => (await PackageInfo.fromPlatform()).version),
        _native = native ?? MethodChannelUpdater(),
        _http = httpClient;

  final ApiClient api;
  final Future<String> Function() _installed;
  final NativeUpdater _native;
  final http.Client? _http;

  /// The newer version, or null (up to date, nothing published yet, or the server could not be asked).
  Future<AppUpdate?> check() async {
    try {
      final latest = await api.latestApp();
      if (latest == null || !isNewer(latest.version, await _installed())) return null;
      return AppUpdate(latest.version, latest.notes, latest.size, latest.sha256);
    } on ApiException {
      return null;
    }
  }

  /// Open the download in the browser (fallback on non-Android platforms).
  Future<bool> open(AppUpdate update) async {
    final url = await api.appDownloadUrl(update.version);
    return launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  }

  /// Download the APK inside the app, verify its SHA-256 checksum, and launch Android's
  /// system package installer so the user can confirm installation (FOTA-style).
  Future<InstallResult> downloadAndInstall(
    AppUpdate update, {
    void Function(double? progress)? onProgress,
    bool isAndroidOverride = false,
  }) async {
    if (!Platform.isAndroid && !isAndroidOverride) {
      await open(update);
      return InstallResult.openedBrowser;
    }

    final baseCache = await _native.cacheDir();
    final updatesDir = Directory('$baseCache/updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final target = File('${updatesDir.path}/vriksha-desk-${update.version}.apk');

    // Reuse an already-downloaded & verified APK (e.g. after returning from permission settings).
    var ready = false;
    if (await target.exists() && update.sha256.isNotEmpty) {
      final existingHash = await _native.sha256File(target.path);
      if (existingHash.toLowerCase() == update.sha256.toLowerCase()) {
        ready = true;
      } else {
        await target.delete();
      }
    }

    if (!ready) {
      // Remove older cached APKs to keep storage tidy.
      await for (final entity in updatesDir.list()) {
        if (entity is File && entity.path != target.path && entity.path.endsWith('.apk')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }

      final url = await api.appDownloadUrl(update.version);
      final client = _http ?? http.Client();
      final ownClient = _http == null;
      final tmp = File('${target.path}.part');
      try {
        final req = http.Request('GET', Uri.parse(url));
        final res = await client.send(req);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw UpdateException('Download failed (HTTP ${res.statusCode}).');
        }
        final total = res.contentLength ?? (update.sizeBytes > 0 ? update.sizeBytes : null);
        var received = 0;
        final sink = tmp.openWrite();
        try {
          await for (final chunk in res.stream) {
            sink.add(chunk);
            received += chunk.length;
            if (total != null && total > 0) {
              onProgress?.call((received / total).clamp(0.0, 1.0));
            } else {
              onProgress?.call(null);
            }
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        if (await target.exists()) await target.delete();
        await tmp.rename(target.path);
      } catch (e) {
        if (await tmp.exists()) {
          try {
            await tmp.delete();
          } catch (_) {}
        }
        if (e is UpdateException) rethrow;
        throw UpdateException('Could not download the update. Check your connection and try again.');
      } finally {
        if (ownClient) client.close();
      }

      if (update.sha256.isNotEmpty) {
        final actual = await _native.sha256File(target.path);
        if (actual.toLowerCase() != update.sha256.toLowerCase()) {
          await target.delete();
          throw UpdateException('The downloaded update did not pass verification. Please try again.');
        }
      }
    }

    if (!await _native.canRequestPackageInstalls()) {
      return InstallResult.needsPermission;
    }

    await _native.installApk(target.path);
    return InstallResult.started;
  }

  Future<void> openInstallSettings() => _native.openInstallPermissionSettings();

  // "Later" is remembered per version, so the banner comes back for the next release.
  static const _dismissedKey = 'update_dismissed';

  static Future<bool> dismissed(String version) async =>
      (await SharedPreferences.getInstance()).getString(_dismissedKey) == version;

  static Future<void> dismiss(String version) async =>
      (await SharedPreferences.getInstance()).setString(_dismissedKey, version);

  // The system notification for an update is shown once per version.
  static const _announcedKey = 'update_announced';

  static Future<bool> announcedBefore(String version) async =>
      (await SharedPreferences.getInstance()).getString(_announcedKey) == version;

  static Future<void> markAnnounced(String version) async =>
      (await SharedPreferences.getInstance()).setString(_announcedKey, version);
}
