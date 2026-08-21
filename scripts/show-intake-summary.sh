#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
CID=${1:-$(cat "$STATE_DIR/last_case_id" 2>/dev/null || true)}
[[ -n "$CID" ]] || { echo "no case id supplied and no last_case_id recorded" >&2; exit 1; }
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
[[ -f "$MANIFEST" ]] || { echo "manifest not found: $MANIFEST" >&2; exit 1; }
jq '{case_id,device,serial,model,size_bytes,intake_time,status,mounted_count}' "$MANIFEST"
