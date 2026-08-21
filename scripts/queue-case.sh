#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in jq python3; do require_cmd "$cmd"; done
usage() { echo "usage: queue-case.sh <device> [case-id] [--hold]" >&2; }
[[ $# -ge 1 ]] || { usage; exit 1; }
HOLD=0
ARGS=()
for a in "$@"; do
  if [[ "$a" == "--hold" ]]; then HOLD=1; else ARGS+=("$a"); fi
done
[[ ${#ARGS[@]} -ge 1 ]] || { usage; exit 1; }
DEV=$(assert_block_device "${ARGS[0]}")
CID=${ARGS[1]:-}
if [[ -z "$CID" ]]; then
  $SCRIPT_DIR/intake-drive.sh "$DEV" >/dev/null
  CID=$(cat "$STATE_DIR/last_case_id")
fi
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
[[ -f "$MANIFEST" ]] || { echo "missing manifest for case: $CID" >&2; exit 1; }
STATUS=$(jq -r '.status // "unknown"' "$MANIFEST")
if [[ "$STATUS" == "image_complete" ]]; then
  echo "refusing to queue completed case: $CID" >&2
  exit 1
fi
if find "$QUEUE_DIR" -maxdepth 1 -type f -name '*.json' -print0 | grep -zq .; then
  if find "$QUEUE_DIR" -maxdepth 1 -type f -name '*.json' -print0 | xargs -0 grep -l '"case_id": *"'$CID'"' >/dev/null 2>&1; then
    echo "case already queued: $CID" >&2
    exit 1
  fi
fi
ACTIVE=$(active_image_unit || true)
UNIT=$(unit_name_for_case "$CID")
if [[ "$ACTIVE" == "$UNIT.service" ]]; then
  echo "case already active: $CID" >&2
  exit 1
fi
QFILE="$QUEUE_DIR/$(date +%Y%m%d-%H%M%S)_$(sanitize "$CID").json"
python3 - <<PY > "$QFILE"
import json, datetime
print(json.dumps({
  'case_id': ${CID@Q},
  'device': ${DEV@Q},
  'queued_time': datetime.datetime.now().astimezone().isoformat(),
  'status': 'queued'
}, indent=2))
PY
if [[ "$HOLD" -eq 0 ]]; then
  $SCRIPT_DIR/forensics-queue-runner.sh >/dev/null || true
fi
printf 'queued case_id=%s device=%s file=%s active=%s\n' "$CID" "$DEV" "$QFILE" "${ACTIVE:-none}"
