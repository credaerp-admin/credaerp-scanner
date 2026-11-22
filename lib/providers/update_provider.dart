// lib/providers/update_provider.dart
// State management for in-app OTA updates, background downloads, and seamless restart.

import 'dart:io' as io;
import 'package:flutter/foundation.dart';
import '../services/update_service.dart';

enum UpdateStatus {
  idle,
  checking,
  available,
  downloading,
  readyToInstall,
  installing,
  upToDate,
  error,
}

class UpdateProvider extends ChangeNotifier {
  final UpdateService _service = UpdateService();

  UpdateStatus _status = UpdateStatus.idle;
  UpdateStatus get status => _status;

  String _currentVersion = '1.0.0';
  String get currentVersion => _currentVersion;

  int _currentCode = 1;
  int get currentCode => _currentCode;

  AppReleaseInfo? _latestRelease;
  AppReleaseInfo? get latestRelease => _latestRelease;

  double _downloadProgress = 0.0;
  double get downloadProgress => _downloadProgress;

  int _downloadedBytes = 0;
  int get downloadedBytes => _downloadedBytes;

  int _totalBytes = 0;
  int get totalBytes => _totalBytes;

  io.File? _downloadedApk;
  io.File? get downloadedApk => _downloadedApk;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  bool _dismissedPrompt = false;
  bool get dismissedPrompt => _dismissedPrompt;

  UpdateProvider() {
    _initVersion();
  }

  Future<void> _initVersion() async {
    final info = await _service.getInstalledVersion();
    _currentVersion = info['versionName'] ?? '1.0.0';
    _currentCode = info['versionCode'] ?? 1;
    notifyListeners();
  }

  /// Checks GitHub Releases for a new version.
  Future<void> checkForUpdates({bool userInitiated = false}) async {
    if (_status == UpdateStatus.downloading || _status == UpdateStatus.readyToInstall) {
      return;
    }

    _status = UpdateStatus.checking;
    _errorMessage = null;
    notifyListeners();

    try {
      await _initVersion();
      final release = await _service.fetchLatestRelease();

      if (release != null) {
        final isNewer = _service.isNewerVersion(
          _currentVersion,
          release.versionName,
          currentCode: _currentCode,
          latestCode: release.versionCode,
        );

        if (isNewer) {
          _latestRelease = release;
          _status = UpdateStatus.available;
          _dismissedPrompt = false;
          notifyListeners();
          return;
        }
      }

      _status = UpdateStatus.upToDate;
      notifyListeners();
    } catch (e) {
      _errorMessage = e.toString();
      _status = UpdateStatus.error;
      notifyListeners();
    }
  }

  /// Starts downloading the APK in the background.
  /// The app remains fully functional while downloading proceeds!
  Future<void> startBackgroundDownload() async {
    if (_latestRelease == null) return;

    _status = UpdateStatus.downloading;
    _downloadProgress = 0.0;
    _downloadedBytes = 0;
    _totalBytes = 0;
    _errorMessage = null;
    notifyListeners();

    try {
      final file = await _service.downloadApk(
        _latestRelease!.downloadUrl,
        onProgress: (received, total, progress) {
          _downloadedBytes = received;
          _totalBytes = total;
          _downloadProgress = progress;
          notifyListeners();
        },
      );

      _downloadedApk = file;
      _status = UpdateStatus.readyToInstall;
      notifyListeners();
    } catch (e) {
      _errorMessage = 'Download error: $e';
      _status = UpdateStatus.error;
      notifyListeners();
    }
  }

  /// Launches the native Android package installer to install and restart.
  Future<bool> installNow() async {
    if (_downloadedApk == null || !await _downloadedApk!.exists()) {
      _errorMessage = 'Downloaded update file not found.';
      _status = UpdateStatus.error;
      notifyListeners();
      return false;
    }

    _status = UpdateStatus.installing;
    notifyListeners();

    // Check Android 8+ install permission
    final canInstall = await _service.canInstallPackages();
    if (!canInstall) {
      await _service.openInstallPermissionSetting();
      _status = UpdateStatus.readyToInstall;
      notifyListeners();
      return false;
    }

    final success = await _service.installApk(_downloadedApk!.path);
    if (!success) {
      _errorMessage = 'Could not launch package installer.';
      _status = UpdateStatus.readyToInstall;
      notifyListeners();
      return false;
    }

    return true;
  }

  /// User can dismiss the initial prompt bottom sheet and update later.
  void dismissPrompt() {
    _dismissedPrompt = true;
    notifyListeners();
  }

  void resetError() {
    _errorMessage = null;
    if (_status == UpdateStatus.error) {
      _status = UpdateStatus.idle;
      notifyListeners();
    }
  }
}
