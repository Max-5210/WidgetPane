#!/usr/bin/env bash
set -euo pipefail

APP_NAME="WidgetPane"
BUNDLE_ID="com.widgetpane.app"
CERT_NAME="WidgetPane Dev Cert"
KEYCHAIN_PATH="${HOME}/Library/Keychains/login.keychain-db"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SOURCES_DIR="${PROJECT_DIR}/Sources"
SCRIPTS_DIR="${PROJECT_DIR}/Scripts"
BUILD_DIR="${PROJECT_DIR}/.build"
APP_BUNDLE="/Applications/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
FRAMEWORKS_DIR="${CONTENTS_DIR}/Frameworks"
BINARY_PATH="${BUILD_DIR}/${APP_NAME}"
ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"
ICNS_PATH="${BUILD_DIR}/AppIcon.icns"
DMG_PATH="${PROJECT_DIR}/${APP_NAME}.dmg"

ensure_dev_cert() {
    # Fast path: valid trusted codesigning identity already exists
    if security find-identity -v -p codesigning "${KEYCHAIN_PATH}" 2>/dev/null | grep -q "\"${CERT_NAME}\""; then
        echo "==> Found trusted code-signing certificate: ${CERT_NAME}"
        return 0
    fi

    # Check if cert exists in login keychain (maybe imported without trust yet)
    if security find-certificate -c "${CERT_NAME}" "${KEYCHAIN_PATH}" >/dev/null 2>&1; then
        echo "==> Found existing '${CERT_NAME}' certificate in keychain; ensuring code-signing trust..."
        local TMP_CER
        TMP_CER="$(mktemp -t widgetpane_cert.XXXXXX.cer)"
        if security find-certificate -c "${CERT_NAME}" -p "${KEYCHAIN_PATH}" > "${TMP_CER}" 2>/dev/null; then
            security add-trusted-cert -d -r trustRoot -p codeSign -k "${KEYCHAIN_PATH}" "${TMP_CER}" >/dev/null 2>&1 || true
        fi
        rm -f "${TMP_CER}"
        if security find-identity -v -p codesigning "${KEYCHAIN_PATH}" 2>/dev/null | grep -q "\"${CERT_NAME}\""; then
            return 0
        fi
    fi

    echo "==> Creating persistent self-signed code-signing certificate: ${CERT_NAME}..."
    local TMP_DIR
    TMP_DIR="$(mktemp -d -t widgetpane_cert.XXXXXX)"
    # shellcheck disable=SC2064
    trap "rm -rf '${TMP_DIR}'" RETURN

    cat > "${TMP_DIR}/cert.conf" <<EOF
[ req ]
default_bits       = 2048
distinguished_name = req_distinguished_name
x509_extensions    = v3_req
prompt             = no

[ req_distinguished_name ]
CN = ${CERT_NAME}
O  = WidgetPane Local Dev

[ v3_req ]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = codeSigning
subjectKeyIdentifier = hash
EOF

    local P12_PASS="widgetpane-local-signing"
    openssl req -x509 -newkey rsa:2048 -nodes \
        -keyout "${TMP_DIR}/key.pem" \
        -out "${TMP_DIR}/cert.pem" \
        -days 3650 \
        -config "${TMP_DIR}/cert.conf" >/dev/null 2>&1

    openssl pkcs12 -export \
        -inkey "${TMP_DIR}/key.pem" \
        -in "${TMP_DIR}/cert.pem" \
        -out "${TMP_DIR}/cert.p12" \
        -name "${CERT_NAME}" \
        -passout "pass:${P12_PASS}" >/dev/null 2>&1

    security import "${TMP_DIR}/cert.p12" \
        -k "${KEYCHAIN_PATH}" \
        -P "${P12_PASS}" \
        -T /usr/bin/codesign \
        -T /usr/bin/security \
        -A >/dev/null 2>&1 || true

    security add-trusted-cert -d -r trustRoot -p codeSign -k "${KEYCHAIN_PATH}" "${TMP_DIR}/cert.pem" >/dev/null 2>&1 || \
        echo "NOTE: Could not auto-trust '${CERT_NAME}' non-interactively. Trust it once in Keychain Access if prompted."
}

echo "==> Checking dependencies..."
if ! command -v swiftc >/dev/null 2>&1; then
    echo "ERROR: swiftc not found. Install Xcode Command Line Tools (xcode-select --install)." >&2
    exit 1
fi

if ! command -v media-control >/dev/null 2>&1 && [[ ! -x /opt/homebrew/bin/media-control ]] && [[ ! -x /usr/local/bin/media-control ]]; then
    echo "WARNING: media-control not found. Install via: brew install media-control" >&2
fi

ARCH="$(uname -m)"
TARGET_TRIPLE="${ARCH}-apple-macosx14.0"

echo "==> Building ${APP_NAME} (${BUNDLE_ID}) for ${TARGET_TRIPLE}..."
rm -rf "${BUILD_DIR}"
mkdir -p "${BUILD_DIR}"

echo "==> Generating minimalist Liquid Glass AppIcon.icns..."
swift "${SCRIPTS_DIR}/generate_icon.swift" "${ICONSET_DIR}"
iconutil -c icns "${ICONSET_DIR}" -o "${ICNS_PATH}"

SWIFT_FILES=()
while IFS= read -r file; do
    SWIFT_FILES+=("$file")
done < <(find "${SOURCES_DIR}" -name '*.swift' | sort)

if [[ ${#SWIFT_FILES[@]} -eq 0 ]]; then
    echo "ERROR: No Swift source files found in ${SOURCES_DIR}" >&2
    exit 1
fi

swiftc \
    -O \
    -swift-version 5 \
    -target "${TARGET_TRIPLE}" \
    -framework AppKit \
    -framework SwiftUI \
    -framework Combine \
    -framework Foundation \
    -framework ServiceManagement \
    -framework ScreenCaptureKit \
    -framework Accelerate \
    -framework CoreMedia \
    -framework AVFoundation \
    -framework CoreAudio \
    -framework AudioToolbox \
    -framework IOKit \
    -framework CoreLocation \
    -framework CoreWLAN \
    -framework IOBluetooth \
    -framework EventKit \
    -framework CoreGraphics \
    -framework ApplicationServices \
    -framework Carbon \
    -framework Security \
    -framework Network \
    -framework UniformTypeIdentifiers \
    -Xlinker -weak_framework -Xlinker FoundationModels \
    "${SWIFT_FILES[@]}" \
    -o "${BINARY_PATH}"

echo "==> Stopping any running WidgetPane / legacy GlassWall instances..."
pkill -x "${APP_NAME}" >/dev/null 2>&1 || true
pkill -x "GlassWall" >/dev/null 2>&1 || true
sleep 0.3

echo "==> Packaging ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}" "${FRAMEWORKS_DIR}"

cp "${BINARY_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"
cp "${PROJECT_DIR}/Info.plist" "${CONTENTS_DIR}/Info.plist"
cp "${ICNS_PATH}" "${RESOURCES_DIR}/AppIcon.icns"

# Bundle self-contained media-control helper + MediaRemoteAdapter.framework so Music & Lyrics
# work out-of-the-box on any Apple Silicon Mac without Homebrew or separate CLI installation.
MEDIA_CONTROL_SRC=""
for candidate in \
    "${PROJECT_DIR}/Vendor/media-control" \
    "/opt/homebrew/opt/media-control" \
    "/usr/local/opt/media-control"; do
    if [[ -f "${candidate}/bin/media-control" && -d "${candidate}/Frameworks/MediaRemoteAdapter.framework" ]]; then
        MEDIA_CONTROL_SRC="${candidate}"
        break
    fi
done

if [[ -n "${MEDIA_CONTROL_SRC}" ]]; then
    echo "==> Bundling media-control from ${MEDIA_CONTROL_SRC}..."
    mkdir -p "${RESOURCES_DIR}/media-control/bin" "${RESOURCES_DIR}/media-control/lib/media-control"
    cp "${MEDIA_CONTROL_SRC}/bin/media-control" "${RESOURCES_DIR}/media-control/bin/media-control"
    cp "${MEDIA_CONTROL_SRC}/lib/media-control/mediaremote-adapter.pl" "${RESOURCES_DIR}/media-control/lib/media-control/mediaremote-adapter.pl"
    chmod +x "${RESOURCES_DIR}/media-control/bin/media-control" "${RESOURCES_DIR}/media-control/lib/media-control/mediaremote-adapter.pl"
    cp -R "${MEDIA_CONTROL_SRC}/Frameworks/MediaRemoteAdapter.framework" "${FRAMEWORKS_DIR}/MediaRemoteAdapter.framework"
    install_name_tool -id "@rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" \
        "${FRAMEWORKS_DIR}/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter" 2>/dev/null || true
    # Ensure bundled media-control resolves Contents/Frameworks/MediaRemoteAdapter.framework
    if ! grep -q "Contents/Frameworks" "${RESOURCES_DIR}/media-control/bin/media-control"; then
        perl -0777 -i -pe 's/my \$framework_path = File::Spec->rel2abs\(\s*File::Spec->catdir\(\s*\$FindBin::Bin,\s*'\''\.\.'\'',\s*'\''Frameworks'\'',\s*'\''MediaRemoteAdapter\.framework'\''\s*\)\s*\);/my \$framework_path = File::Spec->rel2abs(File::Spec->catdir(\$FindBin::Bin, '\''..'\'', '\''Frameworks'\'', '\''MediaRemoteAdapter.framework'\''));\nif (!-d \$framework_path) {\n  # Embedded inside WidgetPane.app\/Contents\/Resources\/media-control\/bin -> Contents\/Frameworks\n  \$framework_path = File::Spec->rel2abs(File::Spec->catdir(\$FindBin::Bin, '\''..'\'', '\''..'\'', '\''..'\'', '\''Frameworks'\'', '\''MediaRemoteAdapter.framework'\''));\n}/s' "${RESOURCES_DIR}/media-control/bin/media-control"
    fi
    if [[ -f "${MEDIA_CONTROL_SRC}/README.md" ]]; then
        cp "${MEDIA_CONTROL_SRC}/README.md" "${RESOURCES_DIR}/media-control/README.md"
    fi
else
    echo "WARNING: media-control not found in Vendor/ or Homebrew; Music & Lyrics will require Homebrew media-control." >&2
fi

# Locate developer profile image (profile.jpg / profile.png) in project or Downloads and bundle into Resources
PROFILE_IMG_SRC=""
for candidate in \
    "${PROJECT_DIR}/profile.jpg" \
    "${PROJECT_DIR}/profile.png" \
    "${PROJECT_DIR}/Resources/profile.jpg" \
    "${PROJECT_DIR}/Resources/profile.png" \
    "${HOME}/Downloads/profile.jpg" \
    "${HOME}/Downloads/profile.png"; do
    if [[ -f "${candidate}" ]]; then
        PROFILE_IMG_SRC="${candidate}"
        break
    fi
done
if [[ -z "${PROFILE_IMG_SRC}" ]]; then
    PROFILE_IMG_SRC="$(find "${PROJECT_DIR}" -maxdepth 4 -not -path "${BUILD_DIR}/*" \( -iname "profile.jpg" -o -iname "profile.jpeg" -o -iname "profile.png" \) -print -quit 2>/dev/null || true)"
fi
if [[ -n "${PROFILE_IMG_SRC}" && -f "${PROFILE_IMG_SRC}" ]]; then
    PROFILE_EXT="$(echo "${PROFILE_IMG_SRC##*.}" | tr '[:upper:]' '[:lower:]')"
    [[ "${PROFILE_EXT}" == "jpeg" ]] && PROFILE_EXT="jpg"
    cp "${PROFILE_IMG_SRC}" "${RESOURCES_DIR}/profile.${PROFILE_EXT}"
    echo "==> Bundled developer profile image: ${PROFILE_IMG_SRC} -> Resources/profile.${PROFILE_EXT}"
else
    echo "WARNING: Developer profile image (profile.jpg / profile.png) not found; About section will use fallback icon." >&2
fi

ensure_dev_cert

SIGN_IDENTITY=""
if security find-identity -v -p codesigning "${KEYCHAIN_PATH}" 2>/dev/null | grep -q "\"${CERT_NAME}\""; then
    SIGN_IDENTITY="${CERT_NAME}"
elif security find-certificate -c "${CERT_NAME}" "${KEYCHAIN_PATH}" >/dev/null 2>&1; then
    SIGN_IDENTITY="${CERT_NAME}"
fi

if [[ -n "${SIGN_IDENTITY}" ]]; then
    echo "==> Code-signing ${APP_BUNDLE} with persistent identity '${SIGN_IDENTITY}'..."
    if [[ -d "${FRAMEWORKS_DIR}/MediaRemoteAdapter.framework" ]]; then
        codesign --force --sign "${SIGN_IDENTITY}" "${FRAMEWORKS_DIR}/MediaRemoteAdapter.framework" || true
    fi
    if ! codesign --force --deep --sign "${SIGN_IDENTITY}" --identifier "${BUNDLE_ID}" --entitlements "${PROJECT_DIR}/Entitlements.plist" "${APP_BUNDLE}"; then
        echo "WARNING: Signing with '${SIGN_IDENTITY}' failed; falling back to ad-hoc signing." >&2
        if [[ -d "${FRAMEWORKS_DIR}/MediaRemoteAdapter.framework" ]]; then
            codesign --force --sign - "${FRAMEWORKS_DIR}/MediaRemoteAdapter.framework" || true
        fi
        codesign --force --deep --sign - --identifier "${BUNDLE_ID}" "${APP_BUNDLE}"
    fi
else
    echo "WARNING: '${CERT_NAME}' not available; falling back to ad-hoc signing." >&2
    if [[ -d "${FRAMEWORKS_DIR}/MediaRemoteAdapter.framework" ]]; then
        codesign --force --sign - "${FRAMEWORKS_DIR}/MediaRemoteAdapter.framework" || true
    fi
    codesign --force --deep --sign - --identifier "${BUNDLE_ID}" "${APP_BUNDLE}"
fi

codesign --verify --deep --strict "${APP_BUNDLE}"
echo "==> Signature details:"
SIG_INFO="$(codesign -dvv "${APP_BUNDLE}" 2>&1)"
echo "${SIG_INFO}" | grep -E "Identifier|Authority|Signature|TeamIdentifier" || true
if echo "${SIG_INFO}" | grep -q "Signature=adhoc"; then
    echo "WARNING: App is ad-hoc signed; TCC permissions will reset on every rebuild." >&2
fi

echo "==> Packaging polished installer DMG at ${DMG_PATH}..."
DMG_STAGING="${BUILD_DIR}/dmg_staging"
rm -rf "${DMG_STAGING}" "${DMG_PATH}"
mkdir -p "${DMG_STAGING}"
cp -R "${APP_BUNDLE}" "${DMG_STAGING}/${APP_NAME}.app"
ln -s /Applications "${DMG_STAGING}/Applications"
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${DMG_STAGING}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}" >/dev/null
rm -rf "${DMG_STAGING}"
echo "==> Created DMG: ${DMG_PATH} ($(du -h "${DMG_PATH}" | awk '{print $1}'))"

DOWNLOADS_DMG="${HOME}/Downloads/${APP_NAME}.dmg"
mkdir -p "${HOME}/Downloads"
cp -f "${DMG_PATH}" "${DOWNLOADS_DMG}"
echo "==> Copied DMG to: ${DOWNLOADS_DMG}"

if [[ "${SKIP_LAUNCH:-0}" != "1" ]]; then
    echo "==> Launching ${APP_BUNDLE}..."
    open "${APP_BUNDLE}"
    echo "==> Done! ${APP_NAME}.app is installed and running in /Applications."
else
    echo "==> Done! Built ${DMG_PATH} (SKIP_LAUNCH=1; skipped launching app)."
fi
