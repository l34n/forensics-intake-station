#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in jq icat; do require_cmd "$cmd"; done
usage(){ echo "usage: export-case-inode.sh <case-id> <start-sector> <inode> <relative-output-name>" >&2; }
[[ $# -eq 4 ]] || { usage; exit 1; }
CID="$1"; START="$2"; INODE="$3"; REL="$4"
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
IMG=$(jq -r '.image_path // empty' "$MANIFEST")
[[ -n "$IMG" && -f "$IMG" ]] || { echo "missing image for case $CID" >&2; exit 1; }
OUTDIR="$ROOT_DIR/reports/$CID/exports/manual"
mkdir -p "$OUTDIR"
SAFE=$(printf '%s' "$REL" | tr '/' '_' )
OUT="$OUTDIR/$SAFE"
icat -o "$START" "$IMG" "$INODE" > "$OUT"
echo "$OUT"
