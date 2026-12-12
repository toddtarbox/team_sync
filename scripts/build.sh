#!/bin/bash
# Build TeamSync app (Soccer, Basketball, or both)
#
# Usage:
#   ./scripts/build.sh [web|ios|android|mobile|all] [soccer|basketball|all] [shorebird-release|shorebird-patch|flutter-release|profile|debug] [--no-upload]
#   ./scripts/build.sh [shorebird-release|shorebird-patch|patch] [ios|android|mobile|all] [soccer|basketball|all] [--no-upload]
#   ./scripts/build.sh [soccer|basketball] [shorebird-release|shorebird-patch|flutter-release|profile|debug] [--no-upload]

set -e

# Ensure Shorebird CLI is in PATH
export PATH="$HOME/.shorebird/bin:$PATH"

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Load environment variables from .env file for web/mobile builds
ENV_FILE="$PROJECT_ROOT/.env"
if [ -f "$ENV_FILE" ]; then
  set -a
  source "$ENV_FILE"
  set +a
fi

SKIP_STORE_UPLOAD="${SKIP_STORE_UPLOAD:-0}"
SKIP_VERSION_BUMP="${SKIP_VERSION_BUMP:-0}"
BUMP_TYPE="${BUMP_TYPE:-patch}"
POSITIONAL_ARGS=()
for arg in "$@"; do
  case "$arg" in
    --no-upload|--no-deploy|--skip-upload|--skip-deploy)
      SKIP_STORE_UPLOAD=1
      ;;
    --no-bump|--skip-bump)
      SKIP_VERSION_BUMP=1
      ;;
    --major)
      BUMP_TYPE="major"
      ;;
    --minor)
      BUMP_TYPE="minor"
      ;;
    --patch)
      BUMP_TYPE="patch"
      ;;
    --build-only)
      BUMP_TYPE="build-only"
      ;;
    *)
      POSITIONAL_ARGS+=("$arg")
      ;;
  esac
done
set -- "${POSITIONAL_ARGS[@]}"

normalize_build_mode() {
  case "$1" in
    release|shorebird-release|sb-release|release-shorebird|shorebird)
      echo "shorebird-release"
      ;;
    flutter-release|flutter|standard-release)
      echo "flutter-release"
      ;;
    shorebird-patch|sb-patch|patch-shorebird|patch)
      echo "shorebird-patch"
      ;;
    *)
      echo "$1"
      ;;
  esac
}

# Parse arguments
ARG1=${1:-"mobile"}
ARG2=${2:-"soccer"}
ARG3=${3:-"shorebird-release"}

case "$ARG1" in
  shorebird-release|sb-release|release-shorebird|shorebird-patch|sb-patch|patch-shorebird|patch)
    BUILD_MODE=$(normalize_build_mode "$ARG1")
    case "${2:-mobile}" in
      soccer|basketball|all)
        PLATFORM="mobile"
        FLAVOR="$2"
        ;;
      ios|android|mobile|all)
        PLATFORM="$2"
        FLAVOR="${3:-all}"
        ;;
      *)
        echo "❌ Unknown platform or flavor for $BUILD_MODE: $2"
        echo "Usage: $0 $ARG1 [ios|android|mobile|all] [soccer|basketball|all]"
        exit 1
        ;;
    esac
    ;;
  soccer|basketball)
    FLAVOR="$ARG1"
    BUILD_MODE=$(normalize_build_mode "${2:-shorebird-release}")
    if [[ "$BUILD_MODE" == "shorebird-release" || "$BUILD_MODE" == "shorebird-patch" ]]; then
      PLATFORM="mobile"
    else
      PLATFORM="all"
    fi
    ;;
  web|ios|android|mobile|all)
    PLATFORM="$ARG1"
    FLAVOR="$ARG2"
    BUILD_MODE=$(normalize_build_mode "$ARG3")
    ;;
  -h|--help|help)
    echo "Usage: $0 [web|ios|android|mobile|all] [soccer|basketball|all] [shorebird-release|shorebird-patch|flutter-release|profile|debug] [--no-upload]"
    echo "       $0 [shorebird-release|shorebird-patch|patch] [ios|android|mobile|all] [soccer|basketball|all] [--no-upload]"
    echo "       $0 [soccer|basketball] [shorebird-release|shorebird-patch|flutter-release|profile|debug] [--no-upload]"
    exit 0
    ;;
  *)
    echo "❌ Unknown platform, flavor, or action: $ARG1"
    echo "Usage: $0 [web|ios|android|mobile|all] [soccer|basketball|all] [shorebird-release|shorebird-patch|flutter-release|profile|debug] [--no-upload]"
    exit 1
    ;;
esac

export SKIP_STORE_UPLOAD
export BUMP_TYPE

sync_shorebird_package_config() {
  local pkg_cfg="$PROJECT_ROOT/.dart_tool/package_config.json"
  # Wait for any IDE-triggered background flutter/dart pub get to finish after pubspec.yaml changes
  while pgrep -f "(flutter|dart).*pub" >/dev/null 2>&1; do
    sleep 1
  done
  local requested_flutter_ver=""
  if [[ "${SHOREBIRD_ARGS:-}" =~ --flutter-version[=\ ]([^[:space:]]+) ]]; then
    requested_flutter_ver="${BASH_REMATCH[1]}"
  fi
  local sb_flutter_root=""
  if [ -d "$HOME/.shorebird/bin/cache/flutter" ]; then
    if [ -n "$requested_flutter_ver" ]; then
      for d in "$HOME/.shorebird/bin/cache/flutter/"*; do
        [ -d "$d" ] || continue
        local d_base
        d_base=$(basename "$d")
        if [ "$d_base" == "$requested_flutter_ver" ] || [[ "$d_base" == "$requested_flutter_ver"* ]] || \
           ([ -f "$d/version" ] && [ "$(cat "$d/version" 2>/dev/null)" == "$requested_flutter_ver" ]) || \
           ([ -f "$d/bin/cache/flutter.version.json" ] && grep -q "\"frameworkVersion\": \"$requested_flutter_ver\"" "$d/bin/cache/flutter.version.json" 2>/dev/null); then
          sb_flutter_root="$d"
          break
        fi
      done
      if [ -z "$sb_flutter_root" ]; then
        echo "🔄 Resetting .dart_tool/package_config.json for Shorebird Flutter $requested_flutter_ver..."
        rm -f "$pkg_cfg"
        return 0
      fi
    else
      sb_flutter_root=$(ls -dt "$HOME/.shorebird/bin/cache/flutter/"* 2>/dev/null | head -n 1)
    fi
  fi
  if [ -n "$sb_flutter_root" ] && [ -x "$sb_flutter_root/bin/cache/dart-sdk/bin/dart" ]; then
    if [ ! -f "$pkg_cfg" ] || [ "$PROJECT_ROOT/pubspec.yaml" -nt "$pkg_cfg" ] || ! grep -q "\"flutterRoot\": \"file://$sb_flutter_root\"" "$pkg_cfg" 2>/dev/null; then
      echo "🔄 Syncing .dart_tool/package_config.json with Shorebird's bundled Flutter SDK..."
      (cd "$PROJECT_ROOT" && FLUTTER_ROOT="$sb_flutter_root" "$sb_flutter_root/bin/cache/dart-sdk/bin/dart" pub get --offline --no-precompile >/dev/null 2>&1 || FLUTTER_ROOT="$sb_flutter_root" "$sb_flutter_root/bin/cache/dart-sdk/bin/dart" pub get --no-precompile >/dev/null)
    fi
  elif [ -f "$pkg_cfg" ] && ! grep -q "\.shorebird/bin/cache/flutter" "$pkg_cfg" 2>/dev/null; then
    echo "🔄 Resetting .dart_tool/package_config.json for Shorebird's bundled Flutter SDK..."
    rm -f "$pkg_cfg"
  fi
}

sync_app_version_dart() {
  local pubspec_file="$PROJECT_ROOT/pubspec.yaml"
  local version_file="$PROJECT_ROOT/lib/core/config/app_version.dart"
  if [ ! -f "$pubspec_file" ] || [ ! -f "$version_file" ]; then
    return 0
  fi

  local ver_line ver_name ver_build
  ver_line=$(grep "^version:" "$pubspec_file" | head -n 1 | sed 's/^version:[[:space:]]*//')
  ver_name="${ver_line%%+*}"
  ver_build="${ver_line##*+}"
  if [ "$ver_build" == "$ver_line" ]; then
    ver_build="1"
  fi

  if grep -q "defaultValue: '$ver_name'" "$version_file" && grep -q "defaultValue: '$ver_build'" "$version_file"; then
    return 0
  fi

  echo "🔄 Syncing lib/core/config/app_version.dart to ${ver_name}+${ver_build}..."
  if [[ "$OSTYPE" == "darwin"* ]]; then
    sed -i '' "s/String\.fromEnvironment('APP_VERSION', defaultValue: '[^']*')/String.fromEnvironment('APP_VERSION', defaultValue: '${ver_name}')/" "$version_file"
    sed -i '' "s/String\.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '[^']*')/String.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '${ver_build}')/" "$version_file"
  else
    sed -i "s/String\.fromEnvironment('APP_VERSION', defaultValue: '[^']*')/String.fromEnvironment('APP_VERSION', defaultValue: '${ver_name}')/" "$version_file"
    sed -i "s/String\.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '[^']*')/String.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '${ver_build}')/" "$version_file"
  fi
}

# When patching an explicit --release-version=X.Y.Z+B (which may differ from
# pubspec.yaml), compute --dart-define overrides so AppVersion fallback constants
# match the installed binary version instead of a newer pubspec.yaml version
# (for older store builds that don't yet include package_info_plus).
PATCH_RELEASE_VERSION_ARGS=()
resolve_patch_version_defines() {
  PATCH_RELEASE_VERSION_ARGS=()
  local raw_args="${SHOREBIRD_ARGS:-}"
  local target_ver="${PATCH_TARGET_RELEASE_VERSION:-}"
  local has_release_version_flag="0"
  local has_allow_build_flag_diffs="0"
  local prev_was_flag="0"
  local tok

  for tok in $raw_args; do
    if [ "$prev_was_flag" == "1" ]; then
      target_ver="$tok"
      has_release_version_flag="1"
      prev_was_flag="0"
      continue
    fi
    case "$tok" in
      --release-version=*)
        target_ver="${tok#--release-version=}"
        has_release_version_flag="1"
        ;;
      --release-version)
        prev_was_flag="1"
        ;;
      --allow-build-flag-diffs)
        has_allow_build_flag_diffs="1"
        ;;
    esac
  done

  local pubspec_ver=""
  if [ -f "$PROJECT_ROOT/pubspec.yaml" ]; then
    pubspec_ver=$(grep "^version:" "$PROJECT_ROOT/pubspec.yaml" | head -n 1 | sed 's/^version:[[:space:]]*//')
  fi

  # If no --release-version was passed and we're in an interactive terminal,
  # ask once so we can pass matching APP_VERSION / APP_BUILD_NUMBER defines
  # (important when patching an older installed store release like 1.14.13+159).
  if [ -z "$target_ver" ] && [ -t 0 ]; then
    echo ""
    read -r -p "Target release version to patch (e.g. 1.14.13+159, or press Enter for ${pubspec_ver:-latest}): " target_ver
    if [ -n "$target_ver" ]; then
      export PATCH_TARGET_RELEASE_VERSION="$target_ver"
    fi
  fi

  if [ -z "$target_ver" ] || [ "$target_ver" == "latest" ]; then
    return 0
  fi

  if [ "$has_release_version_flag" != "1" ]; then
    PATCH_RELEASE_VERSION_ARGS+=("--release-version=$target_ver")
  fi

  local rel_name="${target_ver%%+*}"
  local rel_build="${target_ver##*+}"
  if [ "$rel_build" == "$target_ver" ]; then
    rel_build=""
  fi

  if [ -n "$pubspec_ver" ] && [ "$target_ver" != "$pubspec_ver" ]; then
    echo "ℹ️  Setting APP_VERSION=$rel_name APP_BUILD_NUMBER=${rel_build:-unknown} to match target release $target_ver"
    PATCH_RELEASE_VERSION_ARGS+=("--dart-define=APP_VERSION=$rel_name")
    if [ -n "$rel_build" ]; then
      PATCH_RELEASE_VERSION_ARGS+=("--dart-define=APP_BUILD_NUMBER=$rel_build")
    fi
    if [ "$has_allow_build_flag_diffs" != "1" ]; then
      PATCH_RELEASE_VERSION_ARGS+=("--allow-build-flag-diffs")
    fi
  fi
}

auto_bump_version() {
  local pubspec_file="$PROJECT_ROOT/pubspec.yaml"
  if [ ! -f "$pubspec_file" ]; then
    echo "❌ Error: pubspec.yaml not found at $pubspec_file"
    exit 1
  fi

  local current_version
  local current_build
  current_version=$(grep "^version:" "$pubspec_file" | sed 's/version: //' | sed 's/+.*//')
  current_build=$(grep "^version:" "$pubspec_file" | sed 's/.*+//')

  local major minor patch
  IFS='.' read -r major minor patch <<< "$current_version"

  case "$BUMP_TYPE" in
    major)
      major=$((major + 1))
      minor=0
      patch=0
      ;;
    minor)
      minor=$((minor + 1))
      patch=0
      ;;
    patch)
      patch=$((patch + 1))
      ;;
    build-only)
      ;;
  esac

  local new_build=$((current_build + 1))
  local new_version_full="${major}.${minor}.${patch}+${new_build}"

  echo "📝 Auto-bumping version ($BUMP_TYPE): ${current_version}+${current_build} → ${new_version_full}"
  if [[ "$OSTYPE" == "darwin"* ]]; then
    sed -i '' "s/^version: .*/version: $new_version_full/" "$pubspec_file"
  else
    sed -i "s/^version: .*/version: $new_version_full/" "$pubspec_file"
  fi
  if [ "$BUILD_MODE" == "shorebird-release" ] || [ "$BUILD_MODE" == "shorebird-patch" ]; then
    sync_shorebird_package_config
  else
    (cd "$PROJECT_ROOT" && flutter pub get > /dev/null)
  fi
  echo "✅ Version updated to $new_version_full"
}

if [ "$SKIP_VERSION_BUMP" != "1" ] && [[ "$PLATFORM" != "web" ]] && [[ "$BUILD_MODE" == "shorebird-release" || "$BUILD_MODE" == "flutter-release" ]]; then
  auto_bump_version
  export SKIP_VERSION_BUMP=1
fi

sync_app_version_dart

export SKIP_VERSION_BUMP

case "$FLAVOR" in
  soccer|basketball)
    ;;
  all)
    echo "🏆 Building both Soccer and Basketball flavors for platform: $PLATFORM..."
    "$0" "$PLATFORM" "soccer" "$BUILD_MODE"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    "$0" "$PLATFORM" "basketball" "$BUILD_MODE"
    exit 0
    ;;
  *)
    echo "❌ Unknown flavor: $FLAVOR"
    echo "Usage: $0 [web|ios|android|mobile|all] [soccer|basketball|all] [shorebird-release|shorebird-patch|flutter-release|profile|debug] [--no-upload]"
    exit 1
    ;;
esac

# Determine configuration based on flavor
if [ "$FLAVOR" == "basketball" ]; then
  TARGET="lib/main_basketball.dart"
  BUNDLE_ID="com.tsquared.teamsync.basketball"
  ANDROID_PACKAGE="com.tsquared.team_sync.basketball"
  APP_DISPLAY_NAME="TeamSync Basketball"
  WEB_APP_ID="${WEB_APP_ID_BASKETBALL:-$WEB_APP_ID}"
  WEB_MEASUREMENT_ID="${WEB_MEASUREMENT_ID_BASKETBALL:-$WEB_MEASUREMENT_ID}"
  IOS_FLAVOR="basketball"
else
  # Default to soccer
  TARGET="lib/main_soccer.dart"
  BUNDLE_ID="com.tsquared.teamsync.soccer"
  ANDROID_PACKAGE="com.tsquared.team_sync.soccer"
  APP_DISPLAY_NAME="TeamSync Soccer"
  WEB_APP_ID="${WEB_APP_ID_SOCCER:-$WEB_APP_ID}"
  WEB_MEASUREMENT_ID="${WEB_MEASUREMENT_ID_SOCCER:-$WEB_MEASUREMENT_ID}"
  IOS_FLAVOR="soccer"
fi

apply_web_branding() {
  if [ "$FLAVOR" == "basketball" ]; then
    echo "🏀 Applying Basketball web branding and icons to build/web/..."
    if [ -d "$PROJECT_ROOT/web/icons-basketball" ]; then
      cp "$PROJECT_ROOT/web/icons-basketball/favicon.png" "$PROJECT_ROOT/build/web/favicon.png"
      cp "$PROJECT_ROOT/web/icons-basketball/Icon-192.png" "$PROJECT_ROOT/build/web/icons/Icon-192.png"
      cp "$PROJECT_ROOT/web/icons-basketball/Icon-512.png" "$PROJECT_ROOT/build/web/icons/Icon-512.png"
      cp "$PROJECT_ROOT/web/icons-basketball/Icon-maskable-192.png" "$PROJECT_ROOT/build/web/icons/Icon-maskable-192.png"
      cp "$PROJECT_ROOT/web/icons-basketball/Icon-maskable-512.png" "$PROJECT_ROOT/build/web/icons/Icon-maskable-512.png"
    fi
    if [ -f "$PROJECT_ROOT/build/web/index.html" ]; then
      sed -i '' \
        -e 's/TeamSync - Soccer Stats & Analytics/TeamSync - Basketball Stats \& Analytics/g' \
        -e 's/Soccer stat tracking and analytics\./Basketball stat tracking and analytics./g' \
        -e 's/Professional soccer stat tracking and analytics/Professional basketball stat tracking and analytics/g' \
        -e 's|https://teamsync.app/|https://team-sync-basketball.web.app/|g' \
        -e 's/#4CAF50/#FF9800/g' \
        "$PROJECT_ROOT/build/web/index.html"
    fi
    if [ -f "$PROJECT_ROOT/build/web/manifest.json" ]; then
      sed -i '' \
        -e 's/TeamSync: Soccer Analytics/TeamSync: Basketball Analytics/g' \
        -e 's/Soccer stat tracking and analytics\./Basketball stat tracking and analytics./g' \
        -e 's/#0175C2/#FF9800/g' \
        "$PROJECT_ROOT/build/web/manifest.json"
    fi
  fi
}

tag_flavor_ipa() {
  # Copy flavor-tagged IPA to build/ios/ (outside build/ios/ipa/) so build/ios/ipa/
  # never contains multiple .ipa files (which causes Shorebird's .singleOrNull check to fail).
  if [ -f "$PROJECT_ROOT/build/ios/ipa/team_sync.ipa" ]; then
    cp "$PROJECT_ROOT/build/ios/ipa/team_sync.ipa" "$PROJECT_ROOT/build/ios/team_sync_${FLAVOR}.ipa"
  elif [ -f "$PROJECT_ROOT/build/ios/ipa/TeamSync.ipa" ]; then
    cp "$PROJECT_ROOT/build/ios/ipa/TeamSync.ipa" "$PROJECT_ROOT/build/ios/team_sync_${FLAVOR}.ipa"
  fi
  rm -f "$PROJECT_ROOT/build/ios/ipa/team_sync_${FLAVOR}.ipa" 2>/dev/null || true
}

require_shorebird() {
  if ! command -v shorebird &> /dev/null; then
    echo "❌ Error: shorebird CLI not found in PATH (checked $HOME/.shorebird/bin)"
    echo "   Install with: curl -fsSL https://shorebird.dev/install.sh | bash"
    exit 1
  fi
  # Ensure .dart_tool/package_config.json was generated by Shorebird's bundled Flutter SDK
  # rather than a different local Flutter version on PATH (prevents dart:ui / package:flutter mismatch)
  sync_shorebird_package_config
}

build_android_target() {
  cd "$PROJECT_ROOT"
  case "$BUILD_MODE" in
    shorebird-release)
      require_shorebird
      echo "🐦🚀 Creating Shorebird Android release for $APP_DISPLAY_NAME ($FLAVOR)..."
      shorebird release android \
        --target=$TARGET \
        --flavor $FLAVOR \
        ${SHOREBIRD_ARGS:-}
      echo "✅ Shorebird Android release complete: build/app/outputs/bundle/${FLAVOR}Release/app-${FLAVOR}-release.aab"
      if [ "$SKIP_STORE_UPLOAD" != "1" ]; then
        echo ""
        echo "🚀 Uploading $APP_DISPLAY_NAME ($FLAVOR) Android release to Google Play..."
        "$SCRIPT_DIR/deploy-mobile.sh" android "$FLAVOR"
      fi
      ;;
    shorebird-patch)
      require_shorebird
      resolve_patch_version_defines
      echo "🐦🩹 Creating Shorebird Android patch for $APP_DISPLAY_NAME ($FLAVOR)..."
      shorebird patch android \
        --target=$TARGET \
        --flavor $FLAVOR \
        ${SHOREBIRD_ARGS:-} \
        ${PATCH_RELEASE_VERSION_ARGS[@]+"${PATCH_RELEASE_VERSION_ARGS[@]}"}
      echo "✅ Shorebird Android patch published for $APP_DISPLAY_NAME ($FLAVOR)"
      ;;
    *)
      echo "🤖 Building $APP_DISPLAY_NAME ($ANDROID_PACKAGE) for Android..."
      flutter build appbundle \
        --target=$TARGET \
        --release \
        --flavor $FLAVOR
      echo "✅ Android build complete: build/app/outputs/bundle/${FLAVOR}Release/app-${FLAVOR}-release.aab"
      if [ "$SKIP_STORE_UPLOAD" != "1" ] && [ "$BUILD_MODE" == "flutter-release" ]; then
        echo ""
        echo "🚀 Uploading $APP_DISPLAY_NAME ($FLAVOR) Android release to Google Play..."
        "$SCRIPT_DIR/deploy-mobile.sh" android "$FLAVOR"
      fi
      ;;
  esac
}

patch_ios_revenuecat_spm() {
  local spm_paywall="$PROJECT_ROOT/build/ios/SourcePackages/checkouts/purchases-ios-spm/Sources/Paywalls/PaywallColor.swift"
  if [ ! -f "$spm_paywall" ]; then
    xcodebuild -resolvePackageDependencies \
      -workspace "$PROJECT_ROOT/ios/Runner.xcworkspace" \
      -scheme "$IOS_FLAVOR" \
      -clonedSourcePackagesDirPath "$PROJECT_ROOT/build/ios/SourcePackages" >/dev/null 2>&1 || true
  fi
  for f in \
    "$spm_paywall" \
    "$PROJECT_ROOT/ios/Pods/RevenueCat/Sources/Paywalls/PaywallColor.swift"; do
    if [ -f "$f" ]; then
      chmod u+w "$f" 2>/dev/null || true
      sed -i '' 's/fileprivate var _underlyingColor: (any Sendable)?/fileprivate let _underlyingColor: (any Sendable)?/g' "$f" 2>/dev/null || true
    fi
  done
}

build_ios_archive_and_ipa() {
  cd "$PROJECT_ROOT"
  patch_ios_revenuecat_spm
  # Remove any previous .ipa files in build/ios/ipa/ before building.
  # Shorebird checks for a single .ipa in build/ios/ipa/ (.singleOrNull) and fails if multiple .ipa files exist.
  rm -f "$PROJECT_ROOT/build/ios/ipa/"*.ipa 2>/dev/null || true
  case "$BUILD_MODE" in
    shorebird-release)
      require_shorebird
      echo "🐦📱 Creating Shorebird iOS release for $APP_DISPLAY_NAME ($IOS_FLAVOR)..."
      shorebird release ios \
        --target=$TARGET \
        --flavor $IOS_FLAVOR \
        --export-options-plist=ios/ExportOptions.plist \
        ${SHOREBIRD_ARGS:-}
      tag_flavor_ipa
      echo "✅ Shorebird iOS release complete: build/ios/ipa/team_sync_${FLAVOR}.ipa"
      if [ "$SKIP_STORE_UPLOAD" != "1" ]; then
        echo ""
        echo "🚀 Uploading $APP_DISPLAY_NAME ($FLAVOR) iOS release to App Store Connect (TestFlight)..."
        "$SCRIPT_DIR/deploy-mobile.sh" ios "$FLAVOR"
      fi
      return 0
      ;;
    shorebird-patch)
      require_shorebird
      resolve_patch_version_defines
      echo "🐦🩹 Creating Shorebird iOS patch for $APP_DISPLAY_NAME ($IOS_FLAVOR)..."
      shorebird patch ios \
        --target=$TARGET \
        --flavor $IOS_FLAVOR \
        --export-options-plist=ios/ExportOptions.plist \
        ${SHOREBIRD_ARGS:-} \
        ${PATCH_RELEASE_VERSION_ARGS[@]+"${PATCH_RELEASE_VERSION_ARGS[@]}"}
      echo "✅ Shorebird iOS patch published for $APP_DISPLAY_NAME ($IOS_FLAVOR)"
      return 0
      ;;
  esac

  echo "📱 Building iOS Archive for $APP_DISPLAY_NAME ($IOS_FLAVOR)..."
  echo "   Note: IPA export may fail due to Flutter/Xcode codesigning conflict"
  echo "   If it fails, you'll distribute via Xcode Organizer instead"
  echo ""

  set +e
  flutter build ipa \
    --target=$TARGET \
    --release \
    --flavor $IOS_FLAVOR \
    --export-options-plist=ios/ExportOptions.plist
  BUILD_EXIT_CODE=$?
  set -e

  if [ $BUILD_EXIT_CODE -eq 0 ]; then
    # Tag flavor-specific IPA so soccer & basketball IPAs don't overwrite each other
    tag_flavor_ipa
    echo ""
    echo "✅ iOS IPA build complete: build/ios/ipa/team_sync_${FLAVOR}.ipa"
    if [ "$SKIP_STORE_UPLOAD" != "1" ]; then
      echo ""
      echo "🚀 Uploading $APP_DISPLAY_NAME ($FLAVOR) iOS release to App Store Connect (TestFlight)..."
      "$SCRIPT_DIR/deploy-mobile.sh" ios "$FLAVOR"
    else
      echo "   Ready to upload to App Store Connect!"
    fi
  else
    ARCHIVE_PATH="$PROJECT_ROOT/build/ios/archive/Runner.xcarchive"
    if [ ! -d "$ARCHIVE_PATH" ]; then
      ARCHIVE_PATH="$PROJECT_ROOT/build/ios/archive/TeamSync.xcarchive"
    fi
    if [ -d "$ARCHIVE_PATH" ]; then
      echo ""
      echo "✅ Archive created successfully!"
      echo "❌ IPA export failed (codesigning issue)"
      echo ""
      echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
      echo "📱 Distribute via Xcode (RECOMMENDED):"
      echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
      echo ""
      echo "1. Opening archive in Xcode..."
      open "$ARCHIVE_PATH"
      echo ""
      echo "2. In Xcode Organizer window that just opened:"
      echo "   • Click 'Distribute App' button"
      echo "   • Select 'App Store Connect'"
      echo "   • Follow prompts to upload"
      echo ""
      echo "See IOS_IPA_EXPORT_FIX.md for details"
      echo ""
    else
      echo ""
      echo "❌ iOS build failed completely"
      echo ""
      echo "Common issues:"
      echo "  • Wrong certificate (run: ./scripts/check-ios-certs.sh $FLAVOR)"
      echo "  • Wrong team selected in Xcode"
      echo "  • Provisioning profile issues"
      echo ""
      echo "Quick fix:"
      echo "  1. Open: open ios/Runner.xcworkspace"
      echo "  2. Runner → Signing & Capabilities → Select team YW585V7K76"
      echo ""
      exit 1
    fi
  fi
}

echo "🏗️  Building $APP_DISPLAY_NAME ($FLAVOR) for [$PLATFORM] in $BUILD_MODE mode..."

# Set build flags based on mode
if [ "$BUILD_MODE" == "debug" ]; then
  BUILD_FLAGS="--profile --source-maps"
elif [ "$BUILD_MODE" == "profile" ]; then
  BUILD_FLAGS="--profile --source-maps"
else
  BUILD_FLAGS="--release"
fi

case $PLATFORM in
  web)
    if [ "$BUILD_MODE" == "shorebird-patch" ]; then
      echo "⚠️  Shorebird patch only targets mobile platforms (android/ios). Skipping web for $BUILD_MODE."
      exit 0
    fi
    echo "📦 Building $APP_DISPLAY_NAME for Web..."
    cd "$PROJECT_ROOT"
    echo "🔨 Building web $BUILD_MODE..."
    flutter build web \
      --target=$TARGET \
      $BUILD_FLAGS \
      --base-href=/ \
      --dart-define=WEB_API_KEY="$WEB_API_KEY" \
      --dart-define=WEB_APP_ID="$WEB_APP_ID" \
      --dart-define=MESSAGING_SENDER_ID="$MESSAGING_SENDER_ID" \
      --dart-define=FIREBASE_PROJECT_ID="$FIREBASE_PROJECT_ID" \
      --dart-define=FIREBASE_DATABASE_URL="$FIREBASE_DATABASE_URL" \
      --dart-define=FIREBASE_STORAGE_BUCKET="$FIREBASE_STORAGE_BUCKET" \
      --dart-define=WEB_AUTH_DOMAIN="$WEB_AUTH_DOMAIN" \
      --dart-define=WEB_MEASUREMENT_ID="$WEB_MEASUREMENT_ID"
    apply_web_branding
    echo "✅ Web build complete ($FLAVOR): build/web/"
    ;;

  ios)
    build_ios_archive_and_ipa
    ;;

  android)
    build_android_target
    ;;

  mobile)
    echo "📱🤖 Building $APP_DISPLAY_NAME ($FLAVOR) for Android & iOS ($BUILD_MODE)..."
    build_android_target
    echo ""
    build_ios_archive_and_ipa
    ;;

  all)
    if [ "$BUILD_MODE" == "shorebird-patch" ]; then
      echo "🐦🩹 Patching $APP_DISPLAY_NAME ($FLAVOR) on Android & iOS via Shorebird..."
      build_android_target
      echo ""
      build_ios_archive_and_ipa
    else
      echo "📦 Building $APP_DISPLAY_NAME ($FLAVOR) for all platforms (Web, Android, iOS) in $BUILD_MODE mode..."
      echo "🧹 Cleaning previous builds..."
      cd "$PROJECT_ROOT"
      flutter clean
      flutter pub get

      # Web
      echo "🔨 Building web release ($FLAVOR)..."
      flutter build web \
        --target=$TARGET \
        --release \
        --base-href=/ \
        --dart-define=WEB_API_KEY="$WEB_API_KEY" \
        --dart-define=WEB_APP_ID="$WEB_APP_ID" \
        --dart-define=MESSAGING_SENDER_ID="$MESSAGING_SENDER_ID" \
        --dart-define=FIREBASE_PROJECT_ID="$FIREBASE_PROJECT_ID" \
        --dart-define=FIREBASE_DATABASE_URL="$FIREBASE_DATABASE_URL" \
        --dart-define=FIREBASE_STORAGE_BUCKET="$FIREBASE_STORAGE_BUCKET" \
        --dart-define=WEB_AUTH_DOMAIN="$WEB_AUTH_DOMAIN" \
        --dart-define=WEB_MEASUREMENT_ID="$WEB_MEASUREMENT_ID"
      apply_web_branding

      # Android
      echo "🔨 Building Android ($FLAVOR)..."
      build_android_target

      # iOS
      echo "🔨 Building iOS ($FLAVOR)..."
      build_ios_archive_and_ipa

      echo "✅ All builds complete for $APP_DISPLAY_NAME ($FLAVOR)"
      echo "   Web:     build/web/"
      echo "   Android: build/app/outputs/bundle/${FLAVOR}Release/app-${FLAVOR}-release.aab"
      echo "   iOS:     build/ios/ipa/team_sync_${FLAVOR}.ipa"
    fi
    ;;

  *)
    echo "❌ Unknown platform: $PLATFORM"
    echo "Usage: $0 [web|ios|android|mobile|all] [soccer|basketball|all] [release|profile|debug|shorebird-release|shorebird-patch]"
    exit 1
    ;;
esac

echo ""
echo "🎉 $APP_DISPLAY_NAME ($FLAVOR) build completed successfully!"
