#!/usr/bin/env bash
set -euo pipefail

# Teamora Local MacBook Pro Installer — No Apple Developer Account Required!
# Builds a release binary, assembles Teamora.app, applies a local self-signed or ad-hoc
# signature, strips quarantine attributes, and installs cleanly into /Applications.

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

LATEST_TAG="$(git describe --tags --abbrev=0 --match 'v*.*.*' 2>/dev/null || echo 'v1.0.0')"
VERSION="${LATEST_TAG#v}"
INSTALL_DIR="/Applications"
LAUNCH_AFTER="true"
GITHUB_REPO="kobenguyent/Teamora"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      VERSION="${2#v}"
      shift 2
      ;;
    --install-dir)
      INSTALL_DIR="$2"
      shift 2
      ;;
    --github-repo)
      GITHUB_REPO="$2"
      shift 2
      ;;
    --no-launch)
      LAUNCH_AFTER="false"
      shift
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--version 1.0.0] [--install-dir /Applications] [--github-repo owner/repo] [--no-launch]" >&2
      exit 1
      ;;
  esac
done

echo "=================================================================="
echo "  Teamora Local Installer (No Apple Developer Account Needed)"
echo "=================================================================="

chmod +x "$ROOT_DIR/scripts/package-app.sh"
"$ROOT_DIR/scripts/package-app.sh" \
  --version "$VERSION" \
  --github-repo "$GITHUB_REPO" \
  --arch native

SRC_APP="$ROOT_DIR/build/Teamora.app"
DEST_APP="${INSTALL_DIR}/Teamora.app"

# Close any currently running Teamora instance cleanly before replacing
if pgrep -x "Teamora" >/dev/null 2>&1; then
  echo "==> Closing running Teamora instance..."
  osascript -e 'tell application "Teamora" to quit' 2>/dev/null || killall Teamora 2>/dev/null || true
  sleep 1
fi

mkdir -p "$INSTALL_DIR"
echo "==> Installing to ${DEST_APP}..."
if [[ -w "$INSTALL_DIR" && ( ! -e "$DEST_APP" || -w "$DEST_APP" ) ]]; then
  rm -rf "$DEST_APP"
  ditto "$SRC_APP" "$DEST_APP"
  xattr -cr "$DEST_APP" 2>/dev/null || true
else
  echo "==> Requesting administrator permission to install into ${INSTALL_DIR}..."
  sudo rm -rf "$DEST_APP"
  sudo ditto "$SRC_APP" "$DEST_APP"
  sudo xattr -cr "$DEST_APP" 2>/dev/null || true
fi

# Register app bundle with LaunchServices so Spotlight, Finder & msteams:// links pick it up
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST_APP" 2>/dev/null || true

echo ""
echo "✅ Installed Teamora v${VERSION} at: ${DEST_APP}"
echo "   Tip: Run 'make cert' once so macOS remembers Camera, Mic & Screen Recording grants across rebuilds."

if [[ "$LAUNCH_AFTER" == "true" ]]; then
  echo "==> Launching Teamora..."
  open "$DEST_APP"
fi
