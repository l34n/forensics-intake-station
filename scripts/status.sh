#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
CID=${1:-$(cat "$STATE_DIR/last_case_id" 2>/dev/null || true)}
echo "== forensic status =="
echo "host: $(hostname)"
echo "time: $(date -Is)"
echo "root_dir: $ROOT_DIR"
echo
ACTIVE=$(active_image_unit || true)
echo "-- queue --"
echo "active_unit: ${ACTIVE:-none}"
echo "queue_depth: $(queue_depth)"
find "$QUEUE_DIR" -maxdepth 1 -type f -name '*.json' -printf '%f\n' | sort | sed 's/^/queued: /' || true
echo
if mountpoint -q "$ROOT_DIR"; then
  echo "-- storage --"
  df -h "$ROOT_DIR"
  echo
fi
if [[ -n "$CID" && -f "$ROOT_DIR/incoming/$CID/manifest.json" ]]; then
  echo "-- case --"
  echo "case_id: $CID"
  jq . "$ROOT_DIR/incoming/$CID/manifest.json"
  echo
  echo "-- artifacts --"
  ls -lh "$ROOT_DIR/images/$CID/disk.img" "$ROOT_DIR/maps/$CID/disk.map" 2>/dev/null || true
  echo
  echo "-- ddrescue tail --"
  tail -n 20 "$ROOT_DIR/logs/$CID/ddrescue.log" 2>/dev/null || true
  echo
fi
echo "-- candidate drives --"
$SCRIPT_DIR/list-candidate-drives.sh || true
