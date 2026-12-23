#!/usr/bin/env bash
# Export the staged source tree without host build caches or local test data.
set -euo pipefail
cd "$(dirname "$0")/.."
out=artifacts/group-p550
mkdir -p "$out"
name=keystone-p550-group-source.tar.gz
stage="$(mktemp -d "$out/stage.XXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
id=$(python3 scripts/group-source-id.py)
git archive --format=tar.gz -o "$stage/$name" "$(git write-tree)"
mkdir "$stage/check"
tar -xzf "$stage/$name" -C "$stage/check"
[[ "$(python3 "$stage/check/scripts/group-source-id.py")" == "$id" ]] || {
  echo "Archive fingerprint mismatch. Retry with an unchanged source tree." >&2
  exit 3
}
mv -f "$stage/$name" "$out/$name"
(cd "$out"; sha256sum "$name" > "$name.sha256")
echo "Group $id packaged at $out/$name"
