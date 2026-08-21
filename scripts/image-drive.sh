#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in ddrescue ddrescuelog jq sha256sum b3sum smartctl lsblk stat flock; do require_cmd "$cmd"; done
if [[ $# -lt 1 ]]; then echo "usage: image-drive.sh <device> [case-id]" >&2; exit 1; fi
DEV=$(assert_block_device "$1")
CID=${2:-$(case_id "$DEV")}
SDIR="$ROOT_DIR/incoming/$CID"
IDIR="$ROOT_DIR/images/$CID"
LDIR="$ROOT_DIR/logs/$CID"
MDIR="$ROOT_DIR/maps/$CID"
RDIR="$ROOT_DIR/reports/$CID"
FDIR="$ROOT_DIR/failed/$CID"
install -d "$SDIR" "$IDIR" "$LDIR" "$MDIR" "$RDIR" "$FDIR"
LOCKFILE="$LOCK_DIR/${CID}.lock"
exec 9>"$LOCKFILE"
flock -n 9 || { echo "case already locked: $CID" >&2; exit 1; }
IMG="$IDIR/disk.img"
MAP="$MDIR/disk.map"
LOG="$LDIR/ddrescue.log"
MANIFEST="$SDIR/manifest.json"
UNIT_NAME=${FORENSICS_UNIT_NAME:-$(unit_name_for_case "$CID")}
printf '%s\n' "$CID" > "$STATE_DIR/last_case_id"
printf '%s\n' "$UNIT_NAME" > "$STATE_DIR/current_unit_name"
printf '%s\n' "$CID" > "$STATE_DIR/current_case_id"
cleanup() {
  local rc=$?
  rm -f "$STATE_DIR/current_unit_name" "$STATE_DIR/current_case_id"
  if [[ $rc -ne 0 ]]; then
    jq --arg status "image_failed" --arg failed_time "$(date -Is)" '. + {status:$status,failed_time:$failed_time}' "$MANIFEST" > "$MANIFEST.tmp" 2>/dev/null && mv "$MANIFEST.tmp" "$MANIFEST" || true
    cp -a "$SDIR/." "$FDIR/" 2>/dev/null || true
    printf "[%s] imaging failed for %s (exit %s)\n" "$(date -Is)" "$CID" "$rc" >> "$LOG" 2>/dev/null || true
  fi
}
trap cleanup EXIT
exec > >(tee -a "$LOG") 2>&1
printf "[%s] imaging start for %s -> %s\n" "$(date -Is)" "$DEV" "$IMG"
if [[ ! -f "$MANIFEST" ]]; then $SCRIPT_DIR/intake-drive.sh "$DEV"; fi
SMART_BEFORE="$RDIR/smart-before.txt"
SMART_AFTER="$RDIR/smart-after.txt"
smartctl -x "$DEV" > "$SMART_BEFORE" 2>&1 || true
ddrescue -f -n "$DEV" "$IMG" "$MAP"
ddrescue -d -f -r3 "$DEV" "$IMG" "$MAP" || true
smartctl -x "$DEV" > "$SMART_AFTER" 2>&1 || true
SHA_FILE="$RDIR/disk.img.sha256"
B3_FILE="$RDIR/disk.img.b3"
sha256sum "$IMG" > "$SHA_FILE"
b3sum "$IMG" > "$B3_FILE"
IMG_SIZE=$(stat -c %s "$IMG")
MAP_STATUS=$(ddrescuelog -t "$MAP" 2>/dev/null || true)
jq --arg image_path "$IMG" \
   --arg map_path "$MAP" \
   --arg completed_time "$(date -Is)" \
   --arg sha256_file "$SHA_FILE" \
   --arg b3_file "$B3_FILE" \
   --arg map_status "$MAP_STATUS" \
   --argjson image_size "$IMG_SIZE" \
   '. + {status:"image_complete",image_path:$image_path,map_path:$map_path,completed_time:$completed_time,sha256_file:$sha256_file,b3_file:$b3_file,image_size:$image_size,map_status:$map_status}' "$MANIFEST" > "$MANIFEST.tmp"
mv "$MANIFEST.tmp" "$MANIFEST"
rm -rf "$ROOT_DIR/completed/$CID"
cp -a "$SDIR" "$ROOT_DIR/completed/"
printf "[%s] imaging complete for %s\n" "$(date -Is)" "$CID"
printf "[%s] post-image investigation start for %s\n" "$(date -Is)" "$CID"
$SCRIPT_DIR/investigate-case.sh "$CID" >> "$LOG" 2>&1 || printf "[%s] investigate-case failed for %s\n" "$(date -Is)" "$CID" >> "$LOG"
$SCRIPT_DIR/recon-opaque-image.sh "$CID" >> "$LOG" 2>&1 || printf "[%s] recon-opaque-image failed for %s\n" "$(date -Is)" "$CID" >> "$LOG"
printf "[%s] post-image investigation complete for %s\n" "$(date -Is)" "$CID"
TRIAGE_SUMMARY="$ROOT_DIR/reports/$CID/triage/summary.json"
if [[ -f "$TRIAGE_SUMMARY" ]]; then
  TRIAGE_STATUS=$(jq -r '.triage_status // empty' "$TRIAGE_SUMMARY" 2>/dev/null || true)
  if [[ "$TRIAGE_STATUS" == "complete" ]]; then
    printf "[%s] auto-browse start for %s\n" "$(date -Is)" "$CID"
    $SCRIPT_DIR/browse-image.sh "$CID" >> "$LOG" 2>&1 || printf "[%s] browse-image failed for %s\n" "$(date -Is)" "$CID" >> "$LOG"
  else
    printf "[%s] auto-browse skipped for %s triage_status=%s\n" "$(date -Is)" "$CID" "$TRIAGE_STATUS"
  fi
else
  printf "[%s] auto-browse skipped for %s missing triage summary\n" "$(date -Is)" "$CID"
fi
