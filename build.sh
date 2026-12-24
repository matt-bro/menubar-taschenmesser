#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

IDENTITY="Taschenmesser Local"
APP="build/Taschenmesser.app"

XCODE="/Applications/Xcode.app/Contents/Developer"
if [[ -z "${DEVELOPER_DIR:-}" && "$(xcode-select -p 2>/dev/null)" == */CommandLineTools* && -d "$XCODE" ]]; then
    export DEVELOPER_DIR="$XCODE"
fi

swift build -c release --product Taschenmesser
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Taschenmesser" "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

if security find-certificate -c "$IDENTITY" >/dev/null 2>&1; then
    codesign --force --options runtime --sign "$IDENTITY" "$APP"
else
    codesign --force --options runtime --sign - "$APP"
    echo "Note: signed without a certificate, so macOS will ask for the Accessibility permission"
    echo "again after every rebuild. Run ./make-signing-cert.sh once to avoid that."
fi
codesign --verify --strict "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    osascript -e 'quit app id "local.taschenmesser"' >/dev/null 2>&1 || true
    for _ in {1..20}; do pgrep -xq Taschenmesser || break; sleep 0.2; done
    rm -rf /Applications/Taschenmesser.app
    ditto "$APP" /Applications/Taschenmesser.app
    open /Applications/Taschenmesser.app
    echo "Installed and started /Applications/Taschenmesser.app"
fi
