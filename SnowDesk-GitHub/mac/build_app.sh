#!/bin/bash
# Собирает SnowDesk.app в папке build/. Нужны Xcode или Command Line Tools (xcode-select --install).
# ./build_app.sh --dist  — ещё и упаковывает dist/SnowDesk.zip и dist/SnowDesk.dmg (с ярлыком «Программы»).
set -euo pipefail
cd "$(dirname "$0")"

VERSION="1.3"
BUILD="4"

# Нативная сборка только под Apple Silicon (ARM64) напрямую через swiftc
OUTPUT=build
BIN=.build/release
BUNDLE=local.snowdesk.SnowDesk
if [[ "${1:-}" == "--store" || "${1:-}" == "--polar" || "${1:-}" == "--transfer" || "${1:-}" == "--gumroad" ]]; then
    [[ ${2:-} =~ ^(live|test)$ || ( "$1" == "--polar" && ${2:-} == local ) ]] || { echo "Select test or live." >&2; exit 1; }
    if [[ "$1" == "--polar" ]]; then
        UUID='^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$'
        [[ ${3:-} =~ $UUID && ${4:-} =~ $UUID ]] || { echo "Use Sales/Polar.command." >&2; exit 1; }
        BUNDLE="app.snowdesk.mac.polar.$2"
    elif [[ "$1" == "--transfer" || "$1" == "--gumroad" ]]; then
        [[ ${3:-} =~ ^https://[a-zA-Z0-9.-]+(:[0-9]+)?$ ]] || { echo "Supply the checkout HTTPS origin." >&2; exit 1; }
        BUNDLE="app.snowdesk.mac.${1#--}.$2"
    else
        [[ ${3:-} =~ ^pdt_[A-Za-z0-9]+$ ]] || { echo "Use Sales/Prepare.command." >&2; exit 1; }
        BUNDLE="app.snowdesk.mac.$2"
    fi
    BIN=".build/${1#--}-$2"
    OUTPUT="build/${1#--}-$2"
    mkdir -p "$BIN"
    swiftc -O -D STORE_BUILD -target arm64-apple-macosx12.0 -module-name SnowDesk Sources/SnowDesk/*.swift -o "$BIN/SnowDesk"
else
    mkdir -p "$BIN"
    swiftc -O -target arm64-apple-macosx12.0 -module-name SnowDesk Sources/SnowDesk/*.swift -o "$BIN/SnowDesk"
fi

APP="$OUTPUT/SnowDesk.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "Icon/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "Sources/SnowDesk/Resources/Fir.png" "$APP/Contents/Resources/Fir.png"
cp "$BIN/SnowDesk" "$APP/Contents/MacOS/SnowDesk"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>SnowDesk</string>
    <key>CFBundleDisplayName</key><string>SnowDesk</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE</string>
    <key>CFBundleExecutable</key><string>SnowDesk</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

if [[ "${1:-}" == "--store" || "${1:-}" == "--polar" || "${1:-}" == "--transfer" || "${1:-}" == "--gumroad" ]]; then
    PRODUCT="$3"
    if [[ "$1" == "--transfer" || "$1" == "--gumroad" ]]; then
        PRODUCT="snowdesk-mac-${1#--}"
        plutil -insert TransferOrigin -string "$3" "$APP/Contents/Info.plist"
    fi
    plutil -insert StoreProduct -string "$PRODUCT" "$APP/Contents/Info.plist"
    plutil -insert StoreMode -string "$2" "$APP/Contents/Info.plist"
    if [[ "$1" == "--polar" ]]; then
        plutil -insert PolarOrganization -string "$4" "$APP/Contents/Info.plist"
    fi
    if [[ "$2" == live ]]; then
        [[ "${SIGN_IDENTITY:-}" == "Developer ID Application:"* && -n "${NOTARY_PROFILE:-}" ]] || {
            echo "Developer ID Application and Apple notarytool Keychain profile required for release." >&2
            exit 1
        }
        codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
        ditto -c -k --keepParent "$APP" "$OUTPUT/submit.zip"
        xcrun notarytool submit "$OUTPUT/submit.zip" --keychain-profile "$NOTARY_PROFILE" --wait
        xcrun stapler staple "$APP"
        xcrun stapler validate "$APP"
        spctl --assess --type execute --verbose "$APP"
    else
        codesign --force --sign - "$APP"
    fi
    codesign --verify --deep --strict "$APP"
    if [[ "$2" == local ]]; then
        echo "Local license check only. No distribution ZIP has been generated."
        exit 0
    fi
    ZIP="SnowDesk-$PRODUCT.zip"
    if [[ "$1" == "--transfer" ]]; then
        ZIP="SnowDesk-Mac-Apple-Silicon.zip"
    fi
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUTPUT/$ZIP"
    echo "$OUTPUT/$ZIP"
    exit 0
fi
codesign --force --sign - "$APP" >/dev/null 2>&1 || echo "codesign пропущен"
echo "Готово: $APP (версия $VERSION)"

if [[ "${1:-}" == "--dist" ]]; then
    mkdir -p dist
    rm -f dist/SnowDesk.zip dist/SnowDesk.dmg
    ditto -c -k --sequesterRsrc --keepParent "$APP" dist/SnowDesk.zip

    ./make_dmg.sh
    echo "Упаковано: dist/SnowDesk.zip, dist/SnowDesk.dmg"
fi

echo "Запуск: open $APP"
