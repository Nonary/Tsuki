#!/usr/bin/env bash
# Exercise both publish paths with local files only. Exported functions replace
# the GitHub and git clients in the publish subprocess. Never pass it a token.
set -euo pipefail
ci=$PWD/packaging/ci
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$scratch"/{client,packaging/windows/setup,dist}
cp client/Cargo.toml "$scratch/client/"
cp Cargo.lock "$scratch/"
cp packaging/windows/setup/Product.json "$scratch/packaging/windows/setup/"
cd "$scratch"
export VERSION=1.2.345
[[ $(python3 "$ci/version.py" "v$VERSION") == "$VERSION" ]]
[[ $(python3 "$ci/version.py" '') == "$VERSION" ]]
for invalid in 'v' '1.0' '1.0.0-rc1' '1.2.65536' '256.0.0' '1.02.3' '../bad'; do
    if python3 "$ci/version.py" "$invalid" 2>/dev/null; then exit 1; fi
done
expect_failure() {
    if "$@" >out 2>&1; then echo "Unexpected success: $*"; exit 1; fi
}
for suffix in Linux-x64-1.2.345.{AppImage,flatpak} macOS-{x64,arm64}-1.2.345.dmg Windows-x64-1.2.345-{portable.zip,setup.exe}; do
    echo "test $suffix" > "dist/Tsuki-$suffix"
done
mv dist/*setup.exe setup
expect_failure bash "$ci/verify.sh"
mv setup dist/Tsuki-Windows-x64-1.2.345-setup.exe
touch dist/extra
expect_failure bash "$ci/verify.sh"
mv dist/extra extra
bash "$ci/verify.sh"

unset GH_TOKEN GITHUB_TOKEN
export GITHUB_REPOSITORY=example/test GITHUB_SHA=example GITHUB_EVENT_NAME=workflow_dispatch
export RELEASE_TAG='' RELEASE_ID=''
git() { [[ $1 == ls-remote ]]; }
gh() {
    echo "$*" >> ../commands
    case "$1 $2" in
        'release create') [[ " $* " == *' --draft '* ]] ;;
        'release view') echo 12 ;;
        'release upload')
            shift 3
            for file; do
                printf '%s\tsha256:%s\n' "$file" "$(sha256sum "$file" | cut -d' ' -f1)" >> ../assets
            done ;;
        'release edit') [[ $(wc -l < ../assets) == 7 ]] ;;
        'api --paginate')
            case "$3" in
                */releases) echo "${DRAFT_ID:-}" ;;
                */assets) cat ../assets ;;
                *) return 1 ;;
            esac ;;
        "api repos/example/test/releases/12")
            if [[ "$4" == .tag_name ]]; then echo "v$VERSION"; else echo "${DRAFT_SHA:-example}"; fi ;;
        "api repos/example/test/commits/v$VERSION") echo "${TAG_SHA:-example}" ;;
        *) echo "Unexpected request $*" >&2; return 1 ;;
    esac
}
export -f git gh
touch assets
bash "$ci/publish.sh"
grep -q '^release edit ' commands
: > commands
DRAFT_ID=12 DRAFT_SHA=other expect_failure bash "$ci/publish.sh"
DRAFT_ID=12 bash "$ci/publish.sh"
if grep -Eq '^release (create|upload) ' commands; then exit 1; fi
grep -q '^release edit ' commands
export GITHUB_EVENT_NAME=release RELEASE_TAG=v$VERSION RELEASE_ID=12
: > commands
bash "$ci/publish.sh"
if grep -q '^release ' commands; then exit 1; fi
TAG_SHA=moved expect_failure bash "$ci/publish.sh"
sed -i '1s/sha256:/sha256:wrong/' assets
expect_failure bash "$ci/publish.sh"
: > assets
bash "$ci/publish.sh"
[[ $(wc -l < assets) == 7 ]]
echo corrupted >> dist/*setup.exe
expect_failure bash "$ci/publish.sh"
