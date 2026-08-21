#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
DRY_RUN=0
[[ ${1:-} == "--dry-run" ]] && DRY_RUN=1
ACTIVE=$(active_image_unit || true)
SELF_UNIT=${FORENSICS_UNIT_NAME:-}
if [[ -n "$ACTIVE" ]]; then
  if [[ -n "$SELF_UNIT" && "$ACTIVE" == "$SELF_UNIT.service" ]]; then
    :
  else
    printf 'busy active_unit=%s queue_depth=%s\n' "$ACTIVE" "$(queue_depth)"
    exit 0
  fi
fi
NEXT=$(find "$QUEUE_DIR" -maxdepth 1 -type f -name '*.json' | sort | head -n 1 || true)
if [[ -z "$NEXT" ]]; then
  echo "queue empty"
  exit 0
fi
CID=$(jq -r '.case_id' "$NEXT")
DEV=$(jq -r '.device' "$NEXT")
if [[ "$DRY_RUN" -eq 1 ]]; then
  printf 'next file=%s case_id=%s device=%s\n' "$NEXT" "$CID" "$DEV"
  exit 0
fi
$SCRIPT_DIR/start-image.sh "$DEV" "$CID"
rm -f "$NEXT"
printf 'dispatched file=%s case_id=%s\n' "$NEXT" "$CID"
