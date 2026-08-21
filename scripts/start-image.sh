#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
require_cmd systemd-run
usage() { echo "usage: start-image.sh <device> [case-id]" >&2; }
[[ $# -ge 1 ]] || { usage; exit 1; }
DEV=$(assert_block_device "$1")
CID=${2:-}
if [[ -z "$CID" ]]; then
  $SCRIPT_DIR/intake-drive.sh "$DEV" >/dev/null
  CID=$(cat "$STATE_DIR/last_case_id")
fi
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
[[ -f "$MANIFEST" ]] || { echo "missing manifest for case: $CID" >&2; exit 1; }
STATUS=$(jq -r '.status // "unknown"' "$MANIFEST")
if [[ "$STATUS" == "image_complete" ]]; then
  echo "case already complete: $CID" >&2
  exit 1
fi
ACTIVE=$(active_image_unit || true)
UNIT="$(unit_name_for_case "$CID")"
if [[ -n "$ACTIVE" && "$ACTIVE" != "$UNIT.service" ]]; then
  echo "another imaging unit is active: $ACTIVE" >&2
  exit 1
fi
printf '%s\n' "$UNIT" > "$STATE_DIR/current_unit_name"
printf '%s\n' "$CID" > "$STATE_DIR/current_case_id"
CMD=$(printf "export FORENSICS_UNIT_NAME=%q; %q %q %q; rc=\$?; %q >/dev/null 2>&1 || true; exit \$rc" "$UNIT" "$SCRIPT_DIR/image-drive.sh" "$DEV" "$CID" "$SCRIPT_DIR/forensics-queue-runner.sh")
systemd-run --unit="$UNIT" --description="Forensic imaging $CID" --collect /bin/bash -lc "$CMD" >/dev/null
printf 'unit=%s.service case_id=%s device=%s\n' "$UNIT" "$CID" "$DEV"
