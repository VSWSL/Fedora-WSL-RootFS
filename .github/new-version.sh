#!/usr/bin/env bash
# Prints version=<tag to publish>, or version= when there is nothing new.
# Never picks a version that already has a tag, so no release is replaced.
# Usage: .github/new-version.sh [version]
set -euo pipefail

if [ "$GITHUB_REF_TYPE" = tag ]; then
    version=$GITHUB_REF_NAME
elif [ "$GITHUB_REF" = refs/heads/main ]; then
    version=${1:-$(basename -s .md .github/release-notes/v*.md | sort -V | tail -n 1)}
    if [ -n "$(git ls-remote --tags origin "refs/tags/$version")" ]; then
        if [ "$GITHUB_EVENT_NAME" = workflow_dispatch ]; then
            echo "::error::$version is already published" >&2
            exit 1
        fi
        echo "$version is already published" >&2
        version=
    fi
else
    version=
fi

if [[ -n $version && ! $version =~ ^v[0-9]+(\.[0-9]+)+$ ]]; then
    echo "::error::$version is not a version like v1.2.3" >&2
    exit 1
fi
echo "version=$version"
