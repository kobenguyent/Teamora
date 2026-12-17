#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

VERSION="1.0.0"
BUILD_NUMBER="1"
GITHUB_REPO="kobenguyent/Teamora"
ARCH_MODE="native" # native | universal
OUTPUT_DIR="$ROOT_DIR/build"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version)
      VERSION="${2#v}"
      shift 2
      ;;
    --build-number)
      BUILD_NUMBER="$2"
      shift 2
      ;;
    --github-repo)
      GITHUB_REPO="$2"
      shift 2
      ;;
    --arch)
      ARCH_MODE="$2"
      shift 2
      ;;
    --output-dir)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

APP_NAME="Teamora"
BUNDLE_ID="com.kobenguyent.Teamora"
LOCAL_CERT_NAME="Teamora Local Dev"
APP_BUNDLE="$OUTPUT_DIR/${APP_NAME}.app"
DMG_STAGING="$OUTPUT_DIR/dmg-staging"

echo "==> Packaging ${APP_NAME} v${VERSION} (build ${BUILD_NUMBER}, mode: ${ARCH_MODE}, repo: ${GITHUB_REPO})"
rm -rf "$OUTPUT_DIR"
mkdir -p "$OUTPUT_DIR"

# 1. Build Release Binary
if [[ "$ARCH_MODE" == "universal" ]]; then
  echo "==> Building universal binary (arm64 + x86_64)..."
  swift build -c release --arch arm64 --arch x86_64
  BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
  ARCH_LABEL="universal"
else
  HOST_ARCH="$(uname -m)"
  echo "==> Building native release binary (${HOST_ARCH})..."
  swift build -c release
  BIN_DIR="$(swift build -c release --show-bin-path)"
  ARCH_LABEL="${HOST_ARCH}"
fi

BINARY_PATH="$BIN_DIR/${APP_NAME}"
if [[ ! -x "$BINARY_PATH" ]]; then
  echo "❌ Compiled binary not found at: $BINARY_PATH" >&2
  exit 1
fi

# 2. Generate App Icon (.icns)
ICON_PATH="$OUTPUT_DIR/${APP_NAME}.icns"
echo "==> Generating native macOS App Icon..."
swift "$ROOT_DIR/scripts/generate-icon.swift" --output-icns "$ICON_PATH"

# 3. Assemble .app Bundle
echo "==> Assembling ${APP_BUNDLE}..."
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BINARY_PATH" "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
chmod +x "$APP_BUNDLE/Contents/MacOS/${APP_NAME}"
cp "$ICON_PATH" "$APP_BUNDLE/Contents/Resources/${APP_NAME}.icns"

echo "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"

cat > "$APP_BUNDLE/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.business</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppSleepDisabled</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT License. Teamora is an independent open-source project and is not affiliated with, endorsed by, or sponsored by Microsoft Corporation.</string>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>NSCameraUsageDescription</key>
    <string>Teamora needs camera access for Microsoft Teams video calls and meetings.</string>
    <key>NSMicrophoneUsageDescription</key>
    <string>Teamora needs microphone access for Microsoft Teams voice and video meetings.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>Teamora needs screen recording access to share your display or windows in Microsoft Teams meetings.</string>
    <key>NSLocalNetworkUsageDescription</key>
    <string>Teamora uses local network discovery for optimal WebRTC audio and video calling performance.</string>
    <key>TeamoraGitHubRepo</key>
    <string>${GITHUB_REPO}</string>
    <key>CFBundleURLTypes</key>
    <array>
        <dict>
            <key>CFBundleURLName</key>
            <string>Microsoft Teams Deep Link</string>
            <key>CFBundleURLSchemes</key>
            <array>
                <string>msteams</string>
                <string>teamora</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

# 4. Code Signing (Developer ID -> Optional Local Self-Signed Cert -> Ad-Hoc Sign)
# Zero Apple Developer Account required!
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
  echo "==> Signing with Developer ID identity: ${CODESIGN_IDENTITY}"
  codesign --force --deep --options runtime --timestamp --sign "$CODESIGN_IDENTITY" "$APP_BUNDLE"
elif security find-identity -v -p codesigning 2>/dev/null | grep -q "\"${LOCAL_CERT_NAME}\""; then
  echo "==> Signing with local self-signed cert: ${LOCAL_CERT_NAME}"
  codesign --force --deep --sign "$LOCAL_CERT_NAME" "$APP_BUNDLE"
else
  echo "==> Applying ad-hoc signature (no Apple Developer account required)..."
  codesign --force --deep --sign - "$APP_BUNDLE"
fi
xattr -cr "$APP_BUNDLE" 2>/dev/null || true
codesign --verify --deep --strict "$APP_BUNDLE"

# 5. Create ZIP archive (preferred for fast silent in-app self-updates)
ZIP_NAME="${APP_NAME}-${VERSION}-macOS-${ARCH_LABEL}.zip"
ZIP_PATH="$OUTPUT_DIR/${ZIP_NAME}"
echo "==> Creating ZIP archive: ${ZIP_NAME}"
ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"

# 6. Create DMG disk image with /Applications drag-and-drop symlink
DMG_NAME="${APP_NAME}-${VERSION}-macOS-${ARCH_LABEL}.dmg"
DMG_PATH="$OUTPUT_DIR/${DMG_NAME}"
echo "==> Creating DMG disk image: ${DMG_NAME}"
rm -rf "$DMG_STAGING"
mkdir -p "$DMG_STAGING"
cp -R "$APP_BUNDLE" "$DMG_STAGING/"
ln -s /Applications "$DMG_STAGING/Applications"

hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$DMG_STAGING" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$DMG_STAGING" "$ICON_PATH"

# 7. Generate SHA256SUMS.txt (used by Teamora in-app Auto-Update cryptographic verifier)
echo "==> Generating SHA256SUMS.txt..."
(
  cd "$OUTPUT_DIR"
  shasum -a 256 "$DMG_NAME" "$ZIP_NAME" > SHA256SUMS.txt
)

echo "==> Packaging complete! Artifacts in ${OUTPUT_DIR}:"
ls -lh "$OUTPUT_DIR"
cat "$OUTPUT_DIR/SHA256SUMS.txt"
