#!/bin/bash
# Bump version/build number, run Shorebird release builds (Android & iOS), and upload to Google Play & App Store Connect (TestFlight)
#
# Usage:
#   ./scripts/bump-and-build.sh [major|minor|patch|build-only] [soccer|basketball|all] [shorebird-release|flutter-release]
#   ./scripts/bump-and-build.sh [soccer|basketball|all] [shorebird-release|flutter-release]   # Shorthand for: patch <flavor>
#   ./scripts/bump-and-build.sh shorebird-patch [soccer|basketball|all] [android|ios|mobile]

set -e

# Ensure Shorebird CLI is in PATH
export PATH="$HOME/.shorebird/bin:$PATH"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PUBSPEC_FILE="$PROJECT_ROOT/pubspec.yaml"
PID_FILE="$PROJECT_ROOT/build/.build_in_progress.pid"

# Parse arguments (allow passing flavor as $1 shorthand: `./scripts/bump-and-build.sh basketball`)
ARG1=${1:-patch}
ARG2=${2:-soccer}
ARG3=${3:-shorebird-release}

case "$ARG1" in
  shorebird-patch|sb-patch)
    FLAVOR="${2:-all}"
    PATCH_PLATFORM="${3:-mobile}"
    echo -e "${BLUE}🐦🩹 TeamSync Shorebird OTA Patch (Flavor: $FLAVOR | Platform: $PATCH_PLATFORM)${NC}"
    echo "================================================"
    exec "$SCRIPT_DIR/build.sh" "$PATCH_PLATFORM" "$FLAVOR" shorebird-patch
    ;;
  soccer|basketball|all)
    BUMP_TYPE="patch"
    FLAVOR="$ARG1"
    BUILD_ENGINE="${2:-shorebird-release}"
    ;;
  major|minor|patch|build-only)
    BUMP_TYPE="$ARG1"
    FLAVOR="$ARG2"
    BUILD_ENGINE="$ARG3"
    ;;
  -h|--help|help)
    echo "Usage: $0 [major|minor|patch|build-only] [soccer|basketball|all] [shorebird-release|flutter-release]"
    echo "       $0 [soccer|basketball|all] [shorebird-release|flutter-release]   (shorthand for: patch <flavor>)"
    echo "       $0 shorebird-patch [soccer|basketball|all] [android|ios|mobile]"
    exit 0
    ;;
  *)
    echo -e "${RED}❌ Invalid bump type or flavor: $ARG1${NC}"
    echo "Usage: $0 [major|minor|patch|build-only] [soccer|basketball|all] [shorebird-release|flutter-release]"
    echo "  major             - Bump major version (e.g., 1.7.9 -> 2.0.0)"
    echo "  minor             - Bump minor version (e.g., 1.7.9 -> 1.8.0)"
    echo "  patch             - Bump patch version (e.g., 1.7.9 -> 1.7.10) [DEFAULT]"
    echo "  build-only        - Only increment build number (e.g., +76 -> +77)"
    echo "  shorebird-patch   - Push an OTA Shorebird patch without bumping store version"
    exit 1
    ;;
esac

case "$BUILD_ENGINE" in
  release|shorebird|--shorebird|shorebird-release|sb-release|"")
    BUILD_ENGINE="shorebird-release"
    ;;
  flutter|--flutter|flutter-release|standard)
    BUILD_ENGINE="flutter-release"
    ;;
  *)
    echo -e "${RED}❌ Invalid build mode: $BUILD_ENGINE (expected 'shorebird-release' or 'flutter-release')${NC}"
    exit 1
    ;;
esac

case "$FLAVOR" in
  soccer|basketball|all)
    ;;
  *)
    echo -e "${RED}❌ Invalid flavor: $FLAVOR${NC}"
    echo "Usage: $0 [major|minor|patch|build-only] [soccer|basketball|all]"
    exit 1
    ;;
esac

echo -e "${BLUE}🚀 TeamSync Version Bump & Build (Flavor: $FLAVOR | Bump: $BUMP_TYPE)${NC}"
echo "================================================"

# Check for ongoing builds
if [ -f "$PID_FILE" ]; then
  OLD_PID=$(cat "$PID_FILE")
  if ps -p "$OLD_PID" > /dev/null 2>&1; then
    echo -e "${YELLOW}⚠️  Found ongoing build (PID: $OLD_PID)${NC}"
    read -p "$(echo -e ${YELLOW}Cancel the ongoing build and start a new one? [y/N]: ${NC})" -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
      echo -e "${BLUE}🛑 Cancelling ongoing build...${NC}"
      pkill -TERM -P "$OLD_PID" 2>/dev/null || true
      kill -TERM "$OLD_PID" 2>/dev/null || true
      sleep 2
      if ps -p "$OLD_PID" > /dev/null 2>&1; then
        pkill -KILL -P "$OLD_PID" 2>/dev/null || true
        kill -KILL "$OLD_PID" 2>/dev/null || true
      fi
      rm -f "$PID_FILE"
      echo -e "${GREEN}✅ Previous build cancelled${NC}"
    else
      echo -e "${RED}❌ Cannot start new build while another is in progress${NC}"
      echo "   Wait for the current build to finish or manually kill PID $OLD_PID"
      exit 1
    fi
  else
    echo -e "${BLUE}ℹ️  Cleaning up stale build lock file${NC}"
    rm -f "$PID_FILE"
  fi
fi

# Create PID file for this build
mkdir -p "$PROJECT_ROOT/build"
echo $$ > "$PID_FILE"

cleanup() {
  rm -f "$PID_FILE"
}
trap cleanup EXIT INT TERM

if [ ! -f "$PUBSPEC_FILE" ]; then
  echo -e "${RED}❌ Error: pubspec.yaml not found at $PUBSPEC_FILE${NC}"
  exit 1
fi

# Extract current version and build number
CURRENT_VERSION=$(grep "^version:" "$PUBSPEC_FILE" | sed 's/version: //' | sed 's/+.*//')
CURRENT_BUILD=$(grep "^version:" "$PUBSPEC_FILE" | sed 's/.*+//')

echo -e "${YELLOW}Current version: $CURRENT_VERSION+$CURRENT_BUILD${NC}"

# Parse version components
IFS='.' read -r MAJOR MINOR PATCH <<< "$CURRENT_VERSION"

case $BUMP_TYPE in
  major)
    MAJOR=$((MAJOR + 1))
    MINOR=0
    PATCH=0
    ;;
  minor)
    MINOR=$((MINOR + 1))
    PATCH=0
    ;;
  patch)
    PATCH=$((PATCH + 1))
    ;;
  build-only)
    ;;
esac

# Always increment build number
NEW_BUILD=$((CURRENT_BUILD + 1))

# Construct new version
NEW_VERSION="${MAJOR}.${MINOR}.${PATCH}"
NEW_VERSION_FULL="${NEW_VERSION}+${NEW_BUILD}"

echo -e "${GREEN}Auto-bumping version: $CURRENT_VERSION+$CURRENT_BUILD → $NEW_VERSION_FULL (Flavor: $FLAVOR)${NC}"

# Update pubspec.yaml automatically
echo -e "${BLUE}📝 Updating pubspec.yaml...${NC}"
if [[ "$OSTYPE" == "darwin"* ]]; then
  sed -i '' "s/^version: .*/version: $NEW_VERSION_FULL/" "$PUBSPEC_FILE"
else
  sed -i "s/^version: .*/version: $NEW_VERSION_FULL/" "$PUBSPEC_FILE"
fi

APP_VERSION_FILE="$PROJECT_ROOT/lib/core/config/app_version.dart"
if [ -f "$APP_VERSION_FILE" ]; then
  echo -e "${BLUE}📝 Syncing lib/core/config/app_version.dart...${NC}"
  if [[ "$OSTYPE" == "darwin"* ]]; then
    sed -i '' "s/String\.fromEnvironment('APP_VERSION', defaultValue: '[^']*')/String.fromEnvironment('APP_VERSION', defaultValue: '${NEW_VERSION}')/" "$APP_VERSION_FILE"
    sed -i '' "s/String\.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '[^']*')/String.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '${NEW_BUILD}')/" "$APP_VERSION_FILE"
  else
    sed -i "s/String\.fromEnvironment('APP_VERSION', defaultValue: '[^']*')/String.fromEnvironment('APP_VERSION', defaultValue: '${NEW_VERSION}')/" "$APP_VERSION_FILE"
    sed -i "s/String\.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '[^']*')/String.fromEnvironment('APP_BUILD_NUMBER', defaultValue: '${NEW_BUILD}')/" "$APP_VERSION_FILE"
  fi
fi

echo -e "${GREEN}✅ Version updated to $NEW_VERSION_FULL${NC}"

# Prevent child build.sh invocations from bumping a second time
export SKIP_VERSION_BUMP=1

if [ "$BUILD_ENGINE" == "shorebird-release" ]; then
  # Wait for any IDE-triggered background flutter/dart pub get to finish after pubspec.yaml changes
  while pgrep -f "(flutter|dart).*pub" >/dev/null 2>&1; do
    sleep 1
  done
  SB_FLUTTER_ROOT=$(ls -dt "$HOME/.shorebird/bin/cache/flutter/"* 2>/dev/null | head -n 1)
  if [ -n "$SB_FLUTTER_ROOT" ] && [ -x "$SB_FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart" ]; then
    echo -e "${BLUE}📦 Syncing dependencies with Shorebird's bundled Flutter SDK for $NEW_VERSION_FULL...${NC}"
    (cd "$PROJECT_ROOT" && FLUTTER_ROOT="$SB_FLUTTER_ROOT" "$SB_FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart" pub get --offline --no-precompile >/dev/null 2>&1 || FLUTTER_ROOT="$SB_FLUTTER_ROOT" "$SB_FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart" pub get --no-precompile >/dev/null)
  else
    rm -f "$PROJECT_ROOT/.dart_tool/package_config.json"
  fi
else
  echo -e "${BLUE}📦 Syncing Flutter dependencies for $NEW_VERSION_FULL...${NC}"
  (cd "$PROJECT_ROOT" && flutter pub get > /dev/null)
fi

# Create build log directory
BUILD_LOG_DIR="$PROJECT_ROOT/build/logs"
mkdir -p "$BUILD_LOG_DIR"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")

build_and_deploy_flavor() {
  local target_flavor=$1
  local android_log="$BUILD_LOG_DIR/android_${target_flavor}_${TIMESTAMP}.log"
  local ios_log="$BUILD_LOG_DIR/ios_${target_flavor}_${TIMESTAMP}.log"

  echo ""
  echo -e "${BLUE}🏗️  Starting Shorebird builds & store uploads for flavor: $target_flavor ($BUILD_ENGINE)...${NC}"
  echo "================================================"

  local android_build_ok=0
  local android_upload_ok=0
  local ios_build_ok=0
  local ios_upload_ok=0
  local android_upload_pid=""

  # 1. Build Android (Shorebird release)
  echo -e "${BLUE}🤖🐦 Building Android ($target_flavor) with $BUILD_ENGINE...${NC}" | tee "$android_log"
  cd "$PROJECT_ROOT"
  if SKIP_STORE_UPLOAD=1 "$SCRIPT_DIR/build.sh" android "$target_flavor" "$BUILD_ENGINE" >> "$android_log" 2>&1; then
    android_build_ok=1
    echo -e "${GREEN}✅ Android ($target_flavor) Shorebird build completed successfully${NC}"
    echo -e "   Log: $android_log"

    # Start Google Play upload in background while iOS builds
    echo -e "${BLUE}🚀 Uploading Android ($target_flavor) to Google Play Internal Test Track...${NC}" | tee -a "$android_log"
    (
      if "$SCRIPT_DIR/deploy-mobile.sh" android "$target_flavor" >> "$android_log" 2>&1; then
        echo -e "${GREEN}✅ Android ($target_flavor) uploaded to Google Play successfully${NC}"
        exit 0
      else
        echo -e "${YELLOW}⚠️  Android ($target_flavor) Google Play upload failed (check log: $android_log)${NC}"
        exit 1
      fi
    ) &
    android_upload_pid=$!
  else
    echo -e "${RED}❌ Android ($target_flavor) build failed${NC}"
    echo -e "   Check log: $android_log"
  fi

  echo ""

  # 2. Build iOS (Shorebird release) and upload to TestFlight
  echo -e "${BLUE}📱🐦 Building iOS ($target_flavor) with $BUILD_ENGINE...${NC}" | tee "$ios_log"
  cd "$PROJECT_ROOT"
  if SKIP_STORE_UPLOAD=1 "$SCRIPT_DIR/build.sh" ios "$target_flavor" "$BUILD_ENGINE" >> "$ios_log" 2>&1; then
    ios_build_ok=1
    echo -e "${GREEN}✅ iOS ($target_flavor) Shorebird build completed successfully${NC}"
    echo -e "   Log: $ios_log"

    echo -e "${BLUE}🚀 Uploading iOS ($target_flavor) to App Store Connect (TestFlight)...${NC}" | tee -a "$ios_log"
    if "$SCRIPT_DIR/deploy-mobile.sh" ios "$target_flavor" >> "$ios_log" 2>&1; then
      ios_upload_ok=1
      echo -e "${GREEN}✅ iOS ($target_flavor) uploaded to TestFlight successfully${NC}"
    else
      echo -e "${YELLOW}⚠️  iOS ($target_flavor) TestFlight upload failed (check log: $ios_log)${NC}"
    fi
  else
    echo -e "${RED}❌ iOS ($target_flavor) build failed${NC}"
    echo -e "   Check log: $ios_log"
  fi

  # Wait for Android store upload if it was started
  if [ -n "$android_upload_pid" ]; then
    set +e
    wait "$android_upload_pid"
    if [ $? -eq 0 ]; then
      android_upload_ok=1
    fi
    set -e
  fi

  echo ""
  echo "================================================"
  echo -e "${BLUE}📊 Build & Store Upload Summary — $target_flavor ($NEW_VERSION_FULL)${NC}"
  echo "================================================"

  if [ $android_build_ok -eq 1 ]; then
    echo -e "Android Build ($target_flavor):  ${GREEN}✅ SUCCESS${NC} (build/app/outputs/bundle/${target_flavor}Release/app-${target_flavor}-release.aab)"
  else
    echo -e "Android Build ($target_flavor):  ${RED}❌ FAILED${NC} (Log: $android_log)"
  fi

  if [ $android_upload_ok -eq 1 ]; then
    echo -e "Google Play Upload:       ${GREEN}✅ SUCCESS${NC}"
  else
    echo -e "Google Play Upload:       ${RED}❌ FAILED${NC} (Log: $android_log)"
  fi

  if [ $ios_build_ok -eq 1 ]; then
    echo -e "iOS Build ($target_flavor):      ${GREEN}✅ SUCCESS${NC} (build/ios/ipa/team_sync_${target_flavor}.ipa)"
  else
    echo -e "iOS Build ($target_flavor):      ${RED}❌ FAILED${NC} (Log: $ios_log)"
  fi

  if [ $ios_upload_ok -eq 1 ]; then
    echo -e "TestFlight Upload:        ${GREEN}✅ SUCCESS${NC}"
  else
    echo -e "TestFlight Upload:        ${RED}❌ FAILED${NC} (Log: $ios_log)"
  fi

  if [ $android_build_ok -eq 1 ] && [ $android_upload_ok -eq 1 ] && [ $ios_build_ok -eq 1 ] && [ $ios_upload_ok -eq 1 ]; then
    return 0
  else
    return 1
  fi
}

OVERALL_EXIT=0

if [ "$FLAVOR" == "all" ]; then
  for f in soccer basketball; do
    if ! build_and_deploy_flavor "$f"; then
      OVERALL_EXIT=1
    fi
  done
else
  if ! build_and_deploy_flavor "$FLAVOR"; then
    OVERALL_EXIT=1
  fi
fi

echo ""
if [ $OVERALL_EXIT -eq 0 ]; then
  echo -e "${GREEN}🎉 All builds and deployments completed successfully!${NC}"
  exit 0
else
  echo -e "${YELLOW}⚠️  One or more builds failed — see logs above.${NC}"
  exit 1
fi
