#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ "${CI:-}" == "true" ]] || { echo "Only for CI: this changes system permissions."; exit 1; }
OUT="$PWD/build/e2e"; mkdir -p "$OUT"

for client in "local.taschenmesser 0" "$OUT/driver 1" "/bin/bash 1"; do
    set -- $client
    sudo sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "INSERT OR REPLACE INTO access
        (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier, flags)
        VALUES ('kTCCServiceAccessibility', '$1', $2, 2, 4, 1, 'UNUSED', 0);"
done
defaults write local.taschenmesser awake.onLaunch -bool true
defaults write com.apple.TextEdit NSShowAppCentricOpenPanelInsteadOfUntitledFile -bool false

pkill -x Taschenmesser || true
while pgrep -xq Taschenmesser; do sleep 0.1; done
open /Applications/Taschenmesser.app

touch "$OUT/note.txt"
swiftc -swift-version 5 Tests/e2e/driver.swift -o "$OUT/driver" &
open -a TextEdit "$OUT/note.txt"
wait $!
"$OUT/driver" "$OUT"
