#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_PATH="${PROJECT_PATH:-$ROOT_DIR/CodexRemote.xcodeproj}"
SCHEME="${SCHEME:-CodexRemote}"
CONFIGURATION="${CONFIGURATION:-Release}"
BUNDLE_ID="${BUNDLE_ID:-com.example.CodexRemote}"
ARCHIVE_PATH="${ARCHIVE_PATH:-/tmp/CodexRemote.xcarchive}"
DEVICE_SELECTOR="${DEVICE_SELECTOR:-}"
SKIP_LAUNCH=0
CLEAN_INSTALL=0

usage() {
  cat <<'EOF'
Usage:
  ./scripts/deploy_local.sh [options]

Options:
  --device <udid-or-name>   Target physical device (default: auto-detect first iPhone/iPad)
  --archive-path <path>     Archive output path (default: /tmp/CodexRemote.xcarchive)
  --bundle-id <id>          App bundle identifier (default: com.example.CodexRemote)
  --clean-install           Uninstall app first (clears cached icon/name state)
  --skip-launch             Install only, do not launch app
  -h, --help                Show this help

Environment overrides:
  PROJECT_PATH, SCHEME, CONFIGURATION, BUNDLE_ID, ARCHIVE_PATH, DEVICE_SELECTOR
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --device)
      DEVICE_SELECTOR="${2:-}"
      shift 2
      ;;
    --archive-path)
      ARCHIVE_PATH="${2:-}"
      shift 2
      ;;
    --bundle-id)
      BUNDLE_ID="${2:-}"
      shift 2
      ;;
    --clean-install)
      CLEAN_INSTALL=1
      shift
      ;;
    --skip-launch)
      SKIP_LAUNCH=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage
      exit 1
      ;;
  esac
done

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "Missing required command: $1" >&2
    exit 1
  fi
}

detect_device_selector() {
  local line
  line="$(
    xcrun xctrace list devices 2>/dev/null |
      awk '
        BEGIN { in_devices = 0 }
        /^== Devices ==/ { in_devices = 1; next }
        /^== Simulators ==/ { in_devices = 0; next }
        !in_devices { next }
        /Simulator/ { next }
        /Mac/ { next }
        /iPhone|iPad/ { print }
      ' |
      head -n 1
  )"

  if [[ -z "$line" ]]; then
    return 1
  fi

  echo "$line" | sed -E 's/.*\(([0-9A-F-]+)\)$/\1/'
}

require_cmd xcodebuild
require_cmd xcrun

if command -v xcodegen >/dev/null 2>&1 && [[ -f "$ROOT_DIR/project.yml" ]]; then
  echo "==> Refreshing Xcode project with xcodegen..."
  (cd "$ROOT_DIR" && xcodegen generate)
fi

if [[ -z "$DEVICE_SELECTOR" ]]; then
  if ! DEVICE_SELECTOR="$(detect_device_selector)"; then
    echo "No connected physical iPhone/iPad detected." >&2
    echo "Connect your device and trust this Mac, then rerun or pass --device <udid-or-name>." >&2
    exit 1
  fi
fi

echo "==> Using device: $DEVICE_SELECTOR"
echo "==> Building archive ($CONFIGURATION)..."

rm -rf "$ARCHIVE_PATH"

xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE_PATH" \
  -allowProvisioningUpdates \
  archive

APP_PATH="$(find "$ARCHIVE_PATH/Products/Applications" -maxdepth 1 -type d -name '*.app' | head -n 1)"

if [[ -z "$APP_PATH" || ! -d "$APP_PATH" ]]; then
  echo "Archive completed but no .app bundle was found at: $ARCHIVE_PATH/Products/Applications" >&2
  exit 1
fi

if [[ "$CLEAN_INSTALL" -eq 1 ]]; then
  echo "==> Clean install: uninstalling existing app if present"
  xcrun devicectl device uninstall app --device "$DEVICE_SELECTOR" "$BUNDLE_ID" || true
fi

echo "==> Installing app: $APP_PATH"
xcrun devicectl device install app --device "$DEVICE_SELECTOR" "$APP_PATH"

if [[ "$SKIP_LAUNCH" -eq 0 ]]; then
  echo "==> Launching app: $BUNDLE_ID"
  xcrun devicectl device process launch --terminate-existing --device "$DEVICE_SELECTOR" "$BUNDLE_ID"
fi

echo "==> Done."
