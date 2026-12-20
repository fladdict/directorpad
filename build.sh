#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mode=${1:-build}
signer=${DIRECTORPAD_SIGN_IDENTITY:-}
local_signer=
if [[ -z "$signer" && -f .directorpad-signing-identity ]]; then
    local_signer=$(<.directorpad-signing-identity)
    if ! [[ "$local_signer" =~ ^[0-9A-Fa-f]{40}$ ]]; then
        echo "このMacの開発用署名の識別子を確認できません。更新を中止します。" >&2
        exit 1
    fi
    signer=$local_signer
fi
if [[ "$mode" == dev || "$mode" == prepare ]]; then
    mkdir -p .build/dev
    if [[ -f .build/dev/ready ]]; then mv .build/dev/ready .build/dev/previous; fi
    APP_OUT=.build/dev/DirectorPad.app
    # Keychain access belongs to the final install step. Tests run in isolation.
    if [[ -n "$local_signer" ]]; then signer=-; fi
elif [[ "$mode" == test && -z "${APP_OUT:-}" ]]; then
    APP_OUT=.build/tests/DirectorPad.app
    signer=-
fi
if [[ -z "$signer" && -d DirectorPad.app ]]; then
    current_signature=$(/usr/bin/codesign -dv DirectorPad.app 2>&1 || true)
    if [[ "$current_signature" != *"Signature=adhoc"* ]]; then
        echo "署名済みのアプリをアドホック署名に戻せません。開発用署名を指定してください。" >&2
        exit 1
    fi
fi
bundle=${APP_OUT:-DirectorPad.app}
out="$bundle/Contents"
mkdir -p "$out/MacOS" "$out/Resources" .build
sdk="$(xcrun --sdk macosx26.5 --show-sdk-path 2>/dev/null || xcrun --sdk macosx --show-sdk-path)"
flags=(-swift-version 5 -sdk "$sdk" -target "$(uname -m)-apple-macos14" -module-cache-path .build/modules)
swiftc "${flags[@]}" Sources/*.swift -o .build/DirectorPad
cp Info.plist "$out/"
cp .build/DirectorPad "$out/MacOS/"
cp LICENSE Resources/Sample.jpg Resources/Sample.json "$out/Resources/"
if [[ -f Icon.swift ]]; then
    swiftc "${flags[@]}" Icon.swift -o .build/icon
    .build/icon
    cp .build/DirectorPad.icns "$out/Resources/DirectorPad.icns"
fi
mkdir -p .build/claude/server
cp LICENSE Claude/manifest.json .build/claude/
cp .build/DirectorPad.iconset/icon_128x128.png .build/claude/icon.png
cp .build/DirectorPad .build/claude/server/
codesign --force --sign - .build/claude/server/DirectorPad
(cd .build/claude && /usr/bin/zip -q -X - manifest.json LICENSE icon.png server/DirectorPad) > "$out/Resources/DirectorPad.mcpb"
codesign --force --sign "${signer:--}" "$bundle"
codesign --verify --strict "$bundle"
if [[ "$mode" == test || "$mode" == dev || "$mode" == prepare ]]; then
    /usr/bin/unzip -tq "$out/Resources/DirectorPad.mcpb"
    python3 Tests/extension.py "$out/Resources/DirectorPad.mcpb"
    swiftc "${flags[@]}" $(find Sources -name '*.swift' ! -name main.swift) Tests/*.swift -o .build/test
    DIRECTORPAD_TEST_BUNDLE="$bundle" .build/test
fi
if [[ "$mode" == dev || "$mode" == prepare ]]; then
    swiftc "${flags[@]}" Scripts/Restart.swift -o .build/restart-directorpad
    printf '%s\n' "$local_signer" > .build/dev/ready
    if [[ "$mode" == dev ]]; then .build/restart-directorpad; fi
fi
