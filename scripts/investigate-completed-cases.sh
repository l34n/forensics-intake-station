#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
shopt -s nullglob
count=0
for manifest in "$ROOT_DIR"/incoming/*/manifest.json; do
  cid=$(basename "$(dirname "$manifest")")
  status=$(jq -r '.status // empty' "$manifest")
  if [[ "$status" == "image_complete" ]]; then
    echo "investigating $cid"
    $SCRIPT_DIR/investigate-case.sh "$cid" >/dev/null
    count=$((count+1))
  fi
done
printf 'investigated=%d\n' "$count"
