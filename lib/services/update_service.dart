// lib/services/update_service.dart
// Checks GitHub Releases for updates, downloads APKs in background, and triggers native in-place install.

import 'dart:async';
import 'dart:convert';
import 'dart:io' as io;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class AppReleaseInfo {
  final String tag;
  final String versionName;
  final int versionCode;
  final String title;
  final String notes;
  final String downloadUrl;
  final int apkSizeBytes;
  final String publishedAt;

  const AppReleaseInfo({
    required this.tag,
    required this.versionName,
    required this.versionCode,
    required this.title,
    required this.notes,
    required this.downloadUrl,
    required this.apkSizeBytes,
    required this.publishedAt,
  });

  String get formattedSize {
    if (apkSizeBytes <= 0) return 'Approx. 25 MB';
    final mb = apkSizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

class UpdateService {
  static const MethodChannel _updaterChannel = MethodChannel('com.credaerp.pos/updater');
  static const String repoOwner = 'credaerp-admin';
  static const String repoName = 'credaerp-mobile-releases';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';
  static const String fallbackDownloadUrl =
      'https://github.com/$repoOwner/$repoName/releases/latest/download/credaerp-mobile.apk';

  /// Returns installed app version info from the Android PackageManager.
  Future<Map<String, dynamic>> getInstalledVersion() async {
    try {
      final res = await _updaterChannel.invokeMapMethod<String, dynamic>('getAppVersion');
      if (res != null) {
        return {
          'versionName': res['versionName']?.toString() ?? '1.0.0',
          'versionCode': int.tryParse(res['versionCode']?.toString() ?? '1') ?? 1,
        };
      }
    } catch (e) {
      debugPrint('Error getting installed version via MethodChannel: $e');
    }
    return {'versionName': '1.0.0', 'versionCode': 1};
  }

  /// Checks GitHub Releases API for the latest published release.
  Future<AppReleaseInfo?> fetchLatestRelease() async {
    final client = io.HttpClient();
    client.connectionTimeout = const Duration(seconds: 8);

    try {
      final uri = Uri.parse(latestReleaseApiUrl);
      final request = await client.getUrl(uri);
      request.headers.set(io.HttpHeaders.userAgentHeader, 'CredaERP-Mobile-Scanner');
      request.headers.set(io.HttpHeaders.acceptHeader, 'application/vnd.github.v3+json');

      final response = await request.close();
      if (response.statusCode != 200) {
        debugPrint('GitHub API returned status ${response.statusCode}');
        return null;
      }

      final bodyStr = await response.transform(utf8.decoder).join();
      final json = jsonDecode(bodyStr) as Map<String, dynamic>;

      final tagName = json['tag_name']?.toString() ?? '';
      final title = json['name']?.toString() ?? tagName;
      final notes = json['body']?.toString() ?? '';
      final publishedAt = json['published_at']?.toString() ?? '';

      // Normalize tag: 'v1.0.2' -> '1.0.2' or '1.0.2+3'
      String cleanVersion = tagName.replaceFirst(RegExp(r'^mobile-v', caseSensitive: false), '');
      cleanVersion = cleanVersion.startsWith('v') ? cleanVersion.substring(1) : cleanVersion;
      int versionCode = 1;
      if (cleanVersion.contains('+')) {
        final parts = cleanVersion.split('+');
        cleanVersion = parts[0];
        versionCode = int.tryParse(parts[1]) ?? 1;
      }

      // Find APK in assets
      String downloadUrl = fallbackDownloadUrl;
      int apkSize = 0;
      final assets = json['assets'] as List<dynamic>?;
      if (assets != null && assets.isNotEmpty) {
        for (final item in assets) {
          if (item is Map<String, dynamic>) {
            final name = item['name']?.toString().toLowerCase() ?? '';
            if (name.endsWith('.apk')) {
              downloadUrl = item['browser_download_url']?.toString() ?? downloadUrl;
              apkSize = (item['size'] as num?)?.toInt() ?? 0;
              break;
            }
          }
        }
      }

      return AppReleaseInfo(
        tag: tagName,
        versionName: cleanVersion,
        versionCode: versionCode,
        title: title,
        notes: notes,
        downloadUrl: downloadUrl,
        apkSizeBytes: apkSize,
        publishedAt: publishedAt,
      );
    } catch (e) {
      debugPrint('UpdateService: Error fetching GitHub release: $e');
      return null;
    } finally {
      client.close();
    }
  }

  /// Compares semantic versions (e.g. '1.0.1' > '1.0.0').
  bool isNewerVersion(
    String currentVersion,
    String latestVersion, {
    int? currentCode,
    int? latestCode,
  }) {
    try {
      final currentParts = _parseSemVer(currentVersion);
      final latestParts = _parseSemVer(latestVersion);

      for (int i = 0; i < 3; i++) {
        if (latestParts[i] > currentParts[i]) return true;
        if (latestParts[i] < currentParts[i]) return false;
      }

      // If semantic versions match, compare build numbers if present
      if (latestCode != null && currentCode != null) {
        return latestCode > currentCode;
      }
    } catch (e) {
      debugPrint('Error parsing semver: $e');
    }
    return false;
  }

  List<int> _parseSemVer(String ver) {
    final clean = ver.replaceAll(RegExp(r'[^0-9.]'), '');
    final segments = clean.split('.');
    return [
      segments.isNotEmpty ? (int.tryParse(segments[0]) ?? 0) : 0,
      segments.length > 1 ? (int.tryParse(segments[1]) ?? 0) : 0,
      segments.length > 2 ? (int.tryParse(segments[2]) ?? 0) : 0,
    ];
  }

  /// Downloads the APK in the background and reports streamed progress.
  Future<io.File> downloadApk(
    String downloadUrl, {
    required void Function(int received, int total, double progress) onProgress,
    void Function(String error)? onError,
  }) async {
    final client = io.HttpClient();
    // Allow redirects from GitHub Releases to AWS S3 assets
    client.autoUncompress = false;
    client.connectionTimeout = const Duration(seconds: 15);

    try {
      final tempDir = await getTemporaryDirectory();
      final targetFile = io.File('${tempDir.path}/credaerp-update.apk');
      if (await targetFile.exists()) {
        await targetFile.delete();
      }

      var request = await client.getUrl(Uri.parse(downloadUrl));
      request.headers.set(io.HttpHeaders.userAgentHeader, 'CredaERP-Mobile-Scanner');
      var response = await request.close();

      // Handle HTTP redirects (GitHub Releases redirect 302 to github-production-release-asset-*)
      while (response.isRedirect) {
        final redirectUrl = response.headers.value(io.HttpHeaders.locationHeader);
        if (redirectUrl == null) break;
        request = await client.getUrl(Uri.parse(redirectUrl));
        request.headers.set(io.HttpHeaders.userAgentHeader, 'CredaERP-Mobile-Scanner');
        response = await request.close();
      }

      if (response.statusCode != 200) {
        throw io.HttpException('Download failed with status: ${response.statusCode}');
      }

      final contentLength = response.contentLength;
      final sink = targetFile.openWrite();
      int receivedBytes = 0;

      await for (final chunk in response) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        final progress = contentLength > 0 ? (receivedBytes / contentLength) : 0.0;
        onProgress(receivedBytes, contentLength, progress);
      }

      await sink.flush();
      await sink.close();

      return targetFile;
    } catch (e) {
      onError?.call(e.toString());
      rethrow;
    } finally {
      client.close();
    }
  }

  /// Checks if the app has permission to install unknown apps (Android 8.0+).
  Future<bool> canInstallPackages() async {
    if (!io.Platform.isAndroid) return false;
    try {
      final res = await _updaterChannel.invokeMethod<bool>('canRequestPackageInstalls');
      return res ?? false;
    } catch (e) {
      debugPrint('Error checking package install permission: $e');
      return false;
    }
  }

  /// Opens the system Settings screen to grant install permission.
  Future<void> openInstallPermissionSetting() async {
    if (!io.Platform.isAndroid) return;
    try {
      await _updaterChannel.invokeMethod('openInstallPermissionSetting');
    } catch (e) {
      debugPrint('Error opening install settings: $e');
    }
  }

  /// Invokes the native Android Package Installer to perform in-place app replacement.
  Future<bool> installApk(String filePath) async {
    if (!io.Platform.isAndroid) return false;
    try {
      final res = await _updaterChannel.invokeMethod<bool>('installApk', {'filePath': filePath});
      return res ?? false;
    } catch (e) {
      debugPrint('Error invoking installApk MethodChannel: $e');
      return false;
    }
  }
}
