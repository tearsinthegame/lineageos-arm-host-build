#!/usr/bin/env bash
# Apply the ARM64-host r1 patch series to an already-synced repo checkout.
# This script deliberately never runs repo init, repo sync, or any network command.

set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
release_root="$(cd "$script_dir/.." && pwd -P)"
top="$(cd "$script_dir/../../.." && pwd -P)"
index="$release_root/patches/release-index.tsv"
overlay_source="$release_root/overlays/prebuilts/openssl"

fail() {
    echo "error: $*" >&2
    exit 1
}

[[ -d "$top/.repo" ]] || fail "run this from a repo checkout"
[[ -f "$index" ]] || fail "release index is missing: $index"
[[ -f "$overlay_source/Android.bp" && -f "$overlay_source/.gitignore" ]] || \
    fail "OpenSSL overlay is incomplete"

copy_overlay_file() {
    local source="$1"
    local destination="$2"

    if [[ -e "$destination" ]]; then
        cmp -s "$source" "$destination" || \
            fail "refusing to overwrite differing overlay file: ${destination#$top/}"
        return
    fi

    mkdir -p "$(dirname "$destination")"
    cp "$source" "$destination"
}

while IFS=$'\t' read -r project base_sha patch_dir; do
    [[ -n "$project" && "${project:0:1}" != "#" ]] || continue

    project_dir="$top/$project"
    [[ -d "$project_dir/.git" ]] || fail "missing project: $project"
    [[ "$(git -C "$project_dir" status --porcelain)" == "" ]] || \
        fail "project is not clean: $project"
    [[ "$(git -C "$project_dir" rev-parse HEAD)" == "$base_sha" ]] || \
        fail "unexpected base for $project; run repo sync -c yourself, then retry"

    patch_root="$release_root/$patch_dir"
    [[ -d "$patch_root" ]] || fail "missing patch directory: $patch_dir"
    shopt -s nullglob
    patches=("$patch_root"/*.patch)
    shopt -u nullglob
    ((${#patches[@]})) || fail "no patches found for $project"
done < "$index"

copy_overlay_file "$overlay_source/Android.bp" "$top/prebuilts/openssl/Android.bp"
copy_overlay_file "$overlay_source/.gitignore" "$top/prebuilts/openssl/.gitignore"

while IFS=$'\t' read -r project _ patch_dir; do
    [[ -n "$project" && "${project:0:1}" != "#" ]] || continue
    patch_root="$release_root/$patch_dir"
    shopt -s nullglob
    patches=("$patch_root"/*.patch)
    shopt -u nullglob
    echo "Applying ${#patches[@]} patch(es) to $project"
    git -C "$top/$project" am --3way "${patches[@]}"
done < "$index"

echo "ARM64-host r1 patches applied. Source the host setup helper before envsetup."
