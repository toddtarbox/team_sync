#!/bin/bash
# Deploy mobile builds to TestFlight (iOS) and Google Play Internal Test Track (Android)
#
# Usage:
#   ./scripts/deploy-mobile.sh [ios|android|all] [soccer|basketball|all]
#   ./scripts/deploy-mobile.sh [soccer|basketball]   # Shorthand for: all <flavor>

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Get the directory where this script is located
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# Load environment variables from .env file if present
ENV_FILE="$PROJECT_ROOT/.env"
if [ -f "$ENV_FILE" ]; then
  set -a
  source "$ENV_FILE"
  set +a
fi

# Parse arguments (allow passing flavor as $1 shorthand, e.g. `./scripts/deploy-mobile.sh basketball`)
ARG1=${1:-"all"}
ARG2=${2:-"soccer"}

case "$ARG1" in
  soccer|basketball)
    DEPLOY_TARGET="all"
    FLAVOR="$ARG1"
    ;;
  ios|android|all)
    DEPLOY_TARGET="$ARG1"
    FLAVOR="$ARG2"
    ;;
  -h|--help|help)
    echo "Usage: $0 [ios|android|all] [soccer|basketball|all]"
    echo "       $0 [soccer|basketball]   (shorthand for: all <flavor>)"
    exit 0
    ;;
  *)
    echo -e "${RED}❌ Invalid deployment target or flavor: $ARG1${NC}"
    echo "Usage: $0 [ios|android|all] [soccer|basketball|all]"
    exit 1
    ;;
esac

case "$FLAVOR" in
  soccer|basketball|all)
    ;;
  *)
    echo -e "${RED}❌ Invalid flavor: $FLAVOR${NC}"
    echo "Usage: $0 [ios|android|all] [soccer|basketball|all]"
    exit 1
    ;;
esac

echo -e "${BLUE}🚀 TeamSync Mobile Deployment (Target: $DEPLOY_TARGET | Flavor: $FLAVOR)${NC}"
echo "================================================"

# Resolve flavor-specific metadata
get_app_display_name() {
  local flavor=$1
  if [ "$flavor" == "basketball" ]; then
    echo "TeamSync Basketball"
  else
    echo "TeamSync Soccer"
  fi
}

get_android_package_name() {
  local flavor=$1
  if [ "$flavor" == "basketball" ]; then
    echo "${ANDROID_PACKAGE_NAME_BASKETBALL:-com.tsquared.team_sync.basketball}"
  else
    echo "${ANDROID_PACKAGE_NAME_SOCCER:-${ANDROID_PACKAGE_NAME:-com.tsquared.team_sync.soccer}}"
  fi
}

get_ios_bundle_id() {
  local flavor=$1
  if [ "$flavor" == "basketball" ]; then
    echo "${IOS_BUNDLE_ID_BASKETBALL:-com.tsquared.teamsync.basketball}"
  else
    echo "${IOS_BUNDLE_ID_SOCCER:-${IOS_BUNDLE_ID:-com.tsquared.teamsync.soccer}}"
  fi
}

# Function to deploy a specific flavor to TestFlight
deploy_testflight() {
  local flavor=$1
  local app_name
  app_name=$(get_app_display_name "$flavor")
  local bundle_id
  bundle_id=$(get_ios_bundle_id "$flavor")

  echo -e "${BLUE}📱 Deploying $app_name ($bundle_id) to TestFlight...${NC}"

  # Prefer flavor-tagged IPA in build/ios/, or a newer team_sync.ipa in build/ios/ipa/ built for this bundle ID
  local ipa_path="$PROJECT_ROOT/build/ios/team_sync_${flavor}.ipa"
  local legacy_flavor_ipa="$PROJECT_ROOT/build/ios/ipa/team_sync_${flavor}.ipa"
  local default_ipa="$PROJECT_ROOT/build/ios/ipa/team_sync.ipa"
  local dist_summary="$PROJECT_ROOT/build/ios/ipa/DistributionSummary.plist"

  if [ ! -f "$ipa_path" ] && [ -f "$legacy_flavor_ipa" ]; then
    mv "$legacy_flavor_ipa" "$ipa_path"
  fi

  if [ -f "$default_ipa" ] && { [ ! -f "$ipa_path" ] || [ "$default_ipa" -nt "$ipa_path" ]; }; then
    if [ ! -f "$dist_summary" ] || grep -q "$bundle_id" "$dist_summary" 2>/dev/null; then
      cp "$default_ipa" "$ipa_path"
    fi
  fi
  if [ ! -f "$ipa_path" ]; then
    ipa_path="$default_ipa"
  fi
  if [ ! -f "$ipa_path" ]; then
    ipa_path="$PROJECT_ROOT/build/ios/ipa/TeamSync.ipa"
  fi

  if [ ! -f "$ipa_path" ]; then
    echo -e "${RED}❌ Error: IPA file not found for $flavor (checked build/ios/ipa/team_sync_${flavor}.ipa and team_sync.ipa)${NC}"
    echo "   Run a build first with: ./scripts/build.sh ios $flavor"
    return 1
  fi

  echo -e "${YELLOW}ℹ️  Uploading $(basename "$ipa_path") ($app_name) to TestFlight...${NC}"
  echo "   This may take several minutes..."

  if [ -z "$APPLE_ID" ] || [ -z "$APPLE_APP_SPECIFIC_PASSWORD" ]; then
    echo -e "${YELLOW}⚠️  Apple credentials not found in environment${NC}"
    echo "   Set APPLE_ID and APPLE_APP_SPECIFIC_PASSWORD environment variables"
    echo "   Or use: export APPLE_ID='your@email.com'"
    echo "          export APPLE_APP_SPECIFIC_PASSWORD='xxxx-xxxx-xxxx-xxxx'"
    echo ""
    read -p "$(echo -e ${YELLOW}Enter Apple ID email: ${NC})" APPLE_ID
    read -p "$(echo -e ${YELLOW}Enter app-specific password: ${NC})" -s APPLE_APP_SPECIFIC_PASSWORD
    echo ""
  fi

  # Upload using xcrun altool
  if xcrun altool --upload-app \
    --type ios \
    --file "$ipa_path" \
    --username "$APPLE_ID" \
    --password "$APPLE_APP_SPECIFIC_PASSWORD" \
    --verbose; then
    echo -e "${GREEN}✅ Successfully uploaded $app_name to TestFlight${NC}"
    echo "   Build will be available for testing once it's processed by Apple"
    echo "   Check status at: https://appstoreconnect.apple.com"
    return 0
  else
    echo -e "${RED}❌ TestFlight upload failed for $app_name${NC}"
    return 1
  fi
}

# Function to deploy a specific flavor to Google Play Internal Test Track
deploy_google_play() {
  local flavor=$1
  local app_name
  app_name=$(get_app_display_name "$flavor")
  local package_name
  package_name=$(get_android_package_name "$flavor")

  echo -e "${BLUE}🤖 Deploying $app_name ($package_name) to Google Play Internal Test Track...${NC}"

  # Check if AAB exists
  local aab_path="$PROJECT_ROOT/build/app/outputs/bundle/${flavor}Release/app-${flavor}-release.aab"
  if [ ! -f "$aab_path" ]; then
    echo -e "${RED}❌ Error: AAB file not found at $aab_path${NC}"
    echo "   Run a build first with: ./scripts/build.sh android $flavor"
    return 1
  fi

  # Check if service account JSON exists
  SERVICE_ACCOUNT_JSON="${GOOGLE_PLAY_SERVICE_ACCOUNT_JSON:-$PROJECT_ROOT/android/play-service-account.json}"

  if [ ! -f "$SERVICE_ACCOUNT_JSON" ]; then
    echo -e "${YELLOW}⚠️  Google Play service account JSON not found${NC}"
    echo "   Expected location: $SERVICE_ACCOUNT_JSON"
    echo ""
    echo "   To set up automated deployment:"
    echo "   1. Go to Google Cloud Console"
    echo "   2. Create a service account (no specific IAM role needed in GCP)"
    echo "   3. Download the JSON key"
    echo "   4. Go to Google Play Console → Settings (gear icon) → API access"
    echo "   5. Link your Google Cloud project"
    echo "   6. Grant the service account 'Release Manager' permission"
    echo "   7. Save the JSON key as android/play-service-account.json"
    echo "   8. Add android/play-service-account.json to .gitignore"
    echo ""
    echo "   For manual upload, visit:"
    echo "   https://play.google.com/console"
    return 1
  fi

  # Check if bundletool is available
  if ! command -v bundletool &> /dev/null; then
    echo -e "${YELLOW}⚠️  bundletool not found, installing...${NC}"
    brew install bundletool || {
      echo -e "${RED}❌ Failed to install bundletool${NC}"
      echo "   Install manually: brew install bundletool"
      return 1
    }
  fi

  UPLOAD_SCRIPT="$SCRIPT_DIR/google-play-upload.py"

  if [ ! -f "$UPLOAD_SCRIPT" ]; then
    echo -e "${YELLOW}⚠️  Creating Google Play upload script...${NC}"
    create_google_play_upload_script "$UPLOAD_SCRIPT"
  fi

  if ! command -v python3 &> /dev/null; then
    echo -e "${RED}❌ Python 3 is required but not found${NC}"
    return 1
  fi

  if ! python3 -c "import googleapiclient" &> /dev/null; then
    echo -e "${YELLOW}⚠️  Installing Google API Python client...${NC}"
    pip3 install --upgrade google-api-python-client google-auth-httplib2 google-auth-oauthlib || {
      echo -e "${RED}❌ Failed to install required Python packages${NC}"
      return 1
    }
  fi

  echo -e "${YELLOW}ℹ️  Uploading AAB ($package_name) to Google Play Internal Test Track...${NC}"

  if python3 "$UPLOAD_SCRIPT" \
    --package_name "$package_name" \
    --aab_file "$aab_path" \
    --service_account_json "$SERVICE_ACCOUNT_JSON" \
    --track "internal"; then
    echo -e "${GREEN}✅ Successfully uploaded $app_name to Google Play Internal Test Track${NC}"
    echo "   Build will be available for internal testers shortly"
    echo "   Check status at: https://play.google.com/console"
    return 0
  else
    echo -e "${RED}❌ Google Play upload failed for $app_name${NC}"
    echo ""
    echo "   You can upload manually:"
    echo "   1. Go to https://play.google.com/console"
    echo "   2. Select $app_name ($package_name)"
    echo "   3. Go to 'Release' > 'Testing' > 'Internal testing'"
    echo "   4. Create a new release and upload: $aab_path"
    return 1
  fi
}

# Function to create the Google Play upload Python script
create_google_play_upload_script() {
  local script_path=$1
  cat > "$script_path" << 'PYTHON_SCRIPT'
#!/usr/bin/env python3
"""Upload Android App Bundle to Google Play Console"""

import argparse
import sys
from googleapiclient.discovery import build
from google.oauth2 import service_account
from googleapiclient.http import MediaFileUpload

def upload_to_play_store(package_name, aab_file, service_account_json, track):
    """Upload AAB to Google Play Store"""

    SCOPES = ['https://www.googleapis.com/auth/androidpublisher']

    try:
        credentials = service_account.Credentials.from_service_account_file(
            service_account_json, scopes=SCOPES)

        service = build('androidpublisher', 'v3', credentials=credentials)

        edit_request = service.edits().insert(packageName=package_name)
        edit_response = edit_request.execute()
        edit_id = edit_response['id']

        print(f"Created edit with ID: {edit_id}")

        print(f"Uploading {aab_file}...")
        media = MediaFileUpload(aab_file, mimetype='application/octet-stream')
        upload_request = service.edits().bundles().upload(
            packageName=package_name,
            editId=edit_id,
            media_body=media
        )
        upload_response = upload_request.execute()
        version_code = upload_response['versionCode']

        print(f"Uploaded version code: {version_code}")

        print(f"Assigning to {track} track...")
        track_request = service.edits().tracks().update(
            packageName=package_name,
            editId=edit_id,
            track=track,
            body={
                'track': track,
                'releases': [{
                    'versionCodes': [version_code],
                    'status': 'completed'
                }]
            }
        )
        track_response = track_request.execute()

        print(f"Assigned to track: {track_response['track']}")

        commit_request = service.edits().commit(
            packageName=package_name,
            editId=edit_id
        )
        commit_response = commit_request.execute()

        print(f"✅ Successfully published to {track} track!")
        print(f"Edit ID: {commit_response['id']}")
        return True

    except Exception as e:
        print(f"❌ Error: {e}", file=sys.stderr)
        return False

def main():
    parser = argparse.ArgumentParser(description='Upload AAB to Google Play Store')
    parser.add_argument('--package_name', required=True, help='Package name (e.g., com.example.app)')
    parser.add_argument('--aab_file', required=True, help='Path to AAB file')
    parser.add_argument('--service_account_json', required=True, help='Path to service account JSON')
    parser.add_argument('--track', default='internal', help='Track (internal, alpha, beta, production)')

    args = parser.parse_args()

    success = upload_to_play_store(
        args.package_name,
        args.aab_file,
        args.service_account_json,
        args.track
    )

    sys.exit(0 if success else 1)

if __name__ == '__main__':
    main()
PYTHON_SCRIPT

  chmod +x "$script_path"
  echo -e "${GREEN}✅ Created Google Play upload script${NC}"
}

deploy_single_flavor() {
  local flavor=$1
  local app_name
  app_name=$(get_app_display_name "$flavor")

  case $DEPLOY_TARGET in
    ios)
      deploy_testflight "$flavor"
      return $?
      ;;

    android)
      deploy_google_play "$flavor"
      return $?
      ;;

    all)
      echo -e "${YELLOW}Deploying $app_name ($flavor) to both TestFlight and Google Play...${NC}"
      echo ""

      local ios_ok=0
      local android_ok=0

      if deploy_testflight "$flavor"; then
        ios_ok=1
      fi

      echo ""

      if deploy_google_play "$flavor"; then
        android_ok=1
      fi

      echo ""
      echo "================================================"
      echo -e "${BLUE}📊 Deployment Summary — $app_name ($flavor)${NC}"
      echo "================================================"

      if [ $ios_ok -eq 1 ]; then
        echo -e "TestFlight (iOS):      ${GREEN}✅ SUCCESS${NC}"
      else
        echo -e "TestFlight (iOS):      ${RED}❌ FAILED${NC}"
      fi

      if [ $android_ok -eq 1 ]; then
        echo -e "Google Play (Android): ${GREEN}✅ SUCCESS${NC}"
      else
        echo -e "Google Play (Android): ${RED}❌ FAILED${NC}"
      fi

      echo ""

      if [ $ios_ok -eq 1 ] && [ $android_ok -eq 1 ]; then
        echo -e "${GREEN}🎉 All $app_name deployments completed successfully!${NC}"
        return 0
      else
        echo -e "${YELLOW}⚠️  Some $app_name deployments failed${NC}"
        return 1
      fi
      ;;
  esac
}

EXIT_CODE=0

if [ "$FLAVOR" == "all" ]; then
  for f in soccer basketball; do
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    if ! deploy_single_flavor "$f"; then
      EXIT_CODE=1
    fi
  done
else
  if ! deploy_single_flavor "$FLAVOR"; then
    EXIT_CODE=1
  fi
fi

exit $EXIT_CODE
