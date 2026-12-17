#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(git rev-parse --show-toplevel)"
[[ $(uname -s) == Darwin ]] || { echo 'The combined build requires macOS/Xcode.' >&2; exit 2; }
[[ -z $(git status --porcelain) ]] || { echo 'Build from a clean checkout.' >&2; exit 2; }
source_commit=$(git rev-parse HEAD)
vb=$(awk '/^version: / {print $2; exit}' pubspec.yaml)
[[ $vb =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]]
version=${vb%+*}
build=${vb##*+}
tag=v$vb
mkdir -p build/releases
out="$PWD/build/releases/$tag"
[[ ! -e $out ]] || { echo "Existing artifacts: $out" >&2; exit 2; }
tmp=$(mktemp -d "$PWD/build/releases/.stage.XXXXXX")
trap '[[ ! -d "$tmp" ]] || rm -rf -- "$tmp"' EXIT
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --target-platform android-arm64
apk="AgentLink-$vb-android-arm64-preview.apk"
cp build/app/outputs/flutter-apk/app-release.apk "$tmp/$apk"
sdk=${ANDROID_SDK_ROOT:-${ANDROID_HOME:-"$HOME/Library/Android/sdk"}}
tools=$(python3 - "$sdk" <<'PY'
from pathlib import Path
import re,sys
p=Path(sys.argv[1])/'build-tools'
dirs=[d for d in p.iterdir() if re.fullmatch(r'\d+\.\d+\.\d+',d.name) and (d/'aapt').is_file() and (d/'apksigner').is_file()]
print(max(dirs,key=lambda d:tuple(map(int,d.name.split('.')))))
PY
)
"$tools/aapt" dump badging "$tmp/$apk" > "$tmp/badging.txt"
grep -Fq "package: name='com.arthur.agent_chat_flutter' versionCode='$build' versionName='$version'" "$tmp/badging.txt"
grep -Fq "application: label='AgentLink'" "$tmp/badging.txt"
grep -Fq "native-code: 'arm64-v8a'" "$tmp/badging.txt"
"$tools/apksigner" verify "$tmp/$apk"
rm "$tmp/badging.txt"
flutter build ios --release --no-pub --no-codesign
app=build/ios/iphoneos/Runner.app
meta() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Info.plist"; }
[[ $(meta CFBundleSupportedPlatforms:0) == iPhoneOS ]]
[[ $(meta CFBundleIdentifier) == com.arthur.agentChatFlutter ]]
[[ $(meta CFBundleDisplayName) == AgentLink ]]
[[ $(meta CFBundleVersion) == "$build" ]]
[[ $(meta CFBundleShortVersionString) == "$version" ]]
[[ ! -e "$app/_CodeSignature" ]]
[[ -z $(find "$app" \( -name embedded.mobileprovision -o -name embedded.provisionprofile \) -print) ]]
mkdir "$tmp/Payload"
ditto "$app" "$tmp/Payload/Runner.app"
ipa="AgentLink-$vb-ios-unsigned.ipa"
(cd "$tmp" && zip -qry "$ipa" Payload)
rm -rf -- "$tmp/Payload"
[[ $(git rev-parse HEAD) == "$source_commit" && -z $(git status --porcelain) ]]
printf '%s\n' "$source_commit" > "$tmp/SOURCE-COMMIT"
(cd "$tmp" && shasum -a 256 "$apk" "$ipa" SOURCE-COMMIT >SHA256SUMS && shasum -a 256 -c SHA256SUMS)
mv "$tmp" "$out"
printf '%s\n' "$out"
