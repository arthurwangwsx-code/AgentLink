#!/usr/bin/env bash
set -euo pipefail
umask 077
cd "$(git rev-parse --show-toplevel)"
[[ $# == 1 && $1 == --publish ]] || { echo 'Usage: bash release/publish.sh --publish' >&2; exit 2; }
[[ -z $(git status --porcelain) ]]
repo=arthurwangwsx-code/AgentLink
source_commit=$(git rev-parse HEAD)
vb=$(awk '/^version: / {print $2; exit}' pubspec.yaml)
[[ $vb =~ ^[0-9]+\.[0-9]+\.[0-9]+\+[0-9]+$ ]]
tag=v$vb
out="$PWD/build/releases/$tag"
apk="AgentLink-$vb-android-arm64-preview.apk"
ipa="AgentLink-$vb-ios-unsigned.ipa"
[[ $(cat "$out/SOURCE-COMMIT") == "$source_commit" ]]
(cd "$out" && shasum -a 256 "$apk" "$ipa" SOURCE-COMMIT | cmp - SHA256SUMS)
[[ $(gh repo view "$repo" --json nameWithOwner,visibility --jq '.nameWithOwner+":"+.visibility') == "$repo:PUBLIC" ]]
remote=$(git ls-remote "https://github.com/$repo.git" "refs/tags/$tag" "refs/tags/$tag^{}" | awk '$2 ~ /\^\{\}$/ {p=$1} NR==1 {f=$1} END {print (p?p:f)}')
[[ $remote == "$source_commit" ]] || { echo 'Push the reviewed exact tag first.' >&2; exit 2; }
if ! gh release view "$tag" -R "$repo" --json isDraft >/dev/null 2>&1; then
  gh release create "$tag" -R "$repo" --verify-tag --draft --prerelease \
    --title "AgentLink $vb" \
    --notes 'Android preview APK (local test signature); iOS IPA is unsigned and cannot be installed without Apple signing. 安卓包为预览版；iOS IPA 未签名，不能直接安装。'
fi
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
draft=$(gh release view "$tag" -R "$repo" --json isDraft --jq .isDraft)
for f in "$apk" "$ipa" SHA256SUMS SOURCE-COMMIT; do
  present=$(gh release view "$tag" -R "$repo" --json assets --jq '.assets[].name')
  if ! grep -Fxq "$f" <<<"$present"; then
    [[ $draft == true ]] || { echo 'Published release differs; refusing mutation.' >&2; exit 3; }
    gh release upload "$tag" "$out/$f" -R "$repo"
  fi
  gh release download "$tag" -R "$repo" --pattern "$f" --dir "$tmp"
  cmp "$out/$f" "$tmp/$f"
done
assets=$(gh release view "$tag" -R "$repo" --json assets --jq '.assets[].name' | LC_ALL=C sort)
[[ $assets == "$(printf '%s\n' "$apk" "$ipa" SHA256SUMS SOURCE-COMMIT | LC_ALL=C sort)" ]]
if [[ $draft == true ]]; then
  gh release edit "$tag" -R "$repo" --draft=false
fi
gh release view "$tag" -R "$repo" --json url,isDraft,tagName
