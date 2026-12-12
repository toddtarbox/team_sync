/// Application version metadata synced from `pubspec.yaml`.
///
/// Stored as pure Dart constants so version updates work in Shorebird OTA
/// patches without requiring native plugin changes.
class AppVersion {
  AppVersion._();

  /// Semantic version (e.g. `1.14.14`), synced from `pubspec.yaml`.
  static const String version =
      String.fromEnvironment('APP_VERSION', defaultValue: '1.14.15');

  /// Build number (e.g. `160`), synced from `pubspec.yaml`.
  static const String buildNumber =
      String.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '161');

  /// Full version string matching `pubspec.yaml` (`version+buildNumber`).
  static const String fullVersion = '$version+$buildNumber';
}
