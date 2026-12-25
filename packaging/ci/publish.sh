#!/usr/bin/env bash
set -euo pipefail
cd dist
sha256sum --check SHA256SUMS
tag=${RELEASE_TAG:-v$VERSION}
repo="repos/$GITHUB_REPOSITORY"
if [[ $GITHUB_EVENT_NAME == workflow_dispatch ]]; then
    # Always build a new version in a draft. Never retarget a pre-existing tag.
    refs=$(git ls-remote --tags origin "refs/tags/$tag")
    [[ -z $refs ]] || { echo "Tag $tag already exists"; exit 1; }
    gh release create "$tag" --target "$GITHUB_SHA" --title "Tsuki $VERSION" --draft --generate-notes
    RELEASE_ID=$(gh release view "$tag" --json databaseId --jq .databaseId)
else
    # A release tag might have been moved or re-created while the runners built.
    [[ $(gh api "$repo/commits/$tag" --jq .sha) == "$GITHUB_SHA" ]]
fi
release="$repo/releases/$RELEASE_ID"
[[ $(gh api "$release" --jq .tag_name) == "$tag" ]]
assets=$(gh api --paginate "$release/assets" --jq '.[] | [.name, .digest] | @tsv')
pending=()
for file in Tsuki-* SHA256SUMS; do
    digest="sha256:$(sha256sum "$file" | cut -d' ' -f1)"
    if grep -Fqx "$file"$'\t'"$digest" <<< "$assets"; then
        continue
    fi
    if cut -f1 <<< "$assets" | grep -Fqx "$file"; then
        echo "Conflicting uploaded asset $file. Refusing to replace it." >&2
        exit 1
    fi
    pending+=("$file")
done
if (( ${#pending[@]} )); then
    gh release upload "$tag" "${pending[@]}"
fi
assets=$(gh api --paginate "$release/assets" --jq '.[] | select(.state == "uploaded") | [.name, .digest] | @tsv')
for file in Tsuki-* SHA256SUMS; do
    digest="sha256:$(sha256sum "$file" | cut -d' ' -f1)"
    grep -Fqx "$file"$'\t'"$digest" <<< "$assets" || { echo "Bad upload: $file"; exit 1; }
done
if [[ $GITHUB_EVENT_NAME == workflow_dispatch ]]; then
    gh release edit "$tag" --draft=false
fi
