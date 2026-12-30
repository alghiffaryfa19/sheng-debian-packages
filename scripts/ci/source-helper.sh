#!/usr/bin/env bash
set -euo pipefail

json_get() {
    local file=$1
    local query=$2
    jq -er "$query" "$file"
}

download() {
    local url=$1
    local dest=$2
    curl -fsSL --retry 3 --retry-delay 5 -o "$dest" "$url"
}

# Fetch any git ref (commit SHA, tag, or branch) into dest_dir.
# Pass keep_git=1 to retain .git metadata.
fetch_git() {
    local repo=$1
    local ref=$2
    local dest=$3
    local keep_git=${4:-0}

    rm -rf "$dest"
    mkdir -p "$dest"
    git init -q "$dest"
    git -C "$dest" remote add origin "$repo"
    if git -C "$dest" fetch --depth 1 origin "$ref" >/dev/null 2>&1; then
        git -C "$dest" checkout -q --detach FETCH_HEAD
    else
        git -C "$dest" fetch origin >/dev/null 2>&1
        git -C "$dest" checkout -q --detach "$ref"
    fi

    if [[ "$keep_git" != "1" ]]; then
        rm -rf "$dest/.git"
    fi
}
