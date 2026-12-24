#!/usr/bin/env bash
# Copyright (c) 2026-present アクゼスティア
# SPDX-License-Identifier: LicenseRef-rexui-1.0
set -euo pipefail
app=${1:?usage: sign.sh <app>}
name="rexui local signing"
kc="$HOME/Library/Keychains/rexui-signing.keychain-db"
pass="$HOME/Library/Application Support/rexui/signing.pass"

adhoc() {
    echo "sign: $1; signed ad hoc (permissions will be asked for again after each install)" >&2
    codesign --force --deep --sign - "$app"
    exit 0
}

make_identity() {
    local t
    t=$(mktemp -d)
    mkdir -p "$(dirname "$pass")"
    (umask 077 && /usr/bin/openssl rand -hex 32 > "$pass")
    cat > "$t/cert.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -keyout "$t/key.pem" -out "$t/cert.pem" -days 7300 \
        -config "$t/cert.cnf" 2>/dev/null
    /usr/bin/openssl pkcs12 -export -inkey "$t/key.pem" -in "$t/cert.pem" -out "$t/id.p12" -passout pass:rexui -name "$name"
    rm -f "$kc"
    security create-keychain -p "$(cat "$pass")" "$kc"
    security set-keychain-settings "$kc"
    security unlock-keychain -p "$(cat "$pass")" "$kc"
    security import "$t/id.p12" -k "$kc" -P rexui -T /usr/bin/codesign >/dev/null
    security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$(cat "$pass")" "$kc" >/dev/null
    rm -rf "$t"
    echo "sign: made the certificate \"$name\" (in $kc)"
}

if [ ! -f "$kc" ] || [ ! -f "$pass" ]; then make_identity || true; fi
security unlock-keychain -p "$(cat "$pass" 2>/dev/null)" "$kc" 2>/dev/null || adhoc "couldn't unlock $kc"
security find-identity -p codesigning "$kc" | grep -q "\"$name\"" || adhoc "no certificate \"$name\" in $kc"

lists=()
while IFS= read -r l; do
    l=${l#"${l%%[![:space:]]*}"}
    l=${l#\"}
    l=${l%\"}
    [ -n "$l" ] && [ "$l" != "$kc" ] && lists+=("$l")
done < <(security list-keychains -d user)
restore() { security list-keychains -d user -s "${lists[@]}"; }
trap restore EXIT
security list-keychains -d user -s "${lists[@]}" "$kc"
if codesign --force --deep --keychain "$kc" --sign "$name" "$app" 2>/dev/null; then
    echo "sign: $app signed by \"$name\""
else
    restore
    trap - EXIT
    adhoc "codesign refused \"$name\""
fi
