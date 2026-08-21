#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in lsblk blkid fdisk jq smartctl hdparm udevadm blockdev; do require_cmd "$cmd"; done
if [[ $# -lt 1 ]]; then echo "usage: intake-drive.sh <device>" >&2; exit 1; fi
DEV=$(assert_block_device "$1")
CID=$(case_id "$DEV")
CDIR="$ROOT_DIR/incoming/$CID"
install -d "$CDIR"
exec > >(tee -a "$CDIR/run.log") 2>&1
printf "[%s] intake start for %s\n" "$(date -Is)" "$DEV"
lsblk -OJ "$DEV" > "$CDIR/lsblk.json"
lsblk -dn -o NAME,MODEL,SERIAL,SIZE,TRAN,TYPE "$DEV" > "$CDIR/summary.txt"
blkid "$DEV" > "$CDIR/blkid.txt" 2>&1 || true
fdisk -l "$DEV" > "$CDIR/fdisk.txt" 2>&1 || true
udevadm info --query=all --name="$DEV" > "$CDIR/udevadm.txt" 2>&1 || true
smartctl -x "$DEV" > "$CDIR/smart.txt" 2>&1 || true
hdparm -I "$DEV" > "$CDIR/hdparm.txt" 2>&1 || true
SERIAL=$(serial_or_fallback "$DEV")
MODEL=$(lsblk -dn -o MODEL "$DEV" | sed 's/^ *//;s/ *$//')
SIZE_BYTES=$(blockdev --getsize64 "$DEV")
MOUNTED=$(lsblk -nr -o MOUNTPOINT "$DEV" | awk 'NF{c++} END{print c+0}')
BAY=$(device_bay "$DEV")
ID_PATH=$(device_id_path "$DEV")
BY_ID=$(device_by_id "$DEV")
jq -n \
  --arg case_id "$CID" \
  --arg device "$DEV" \
  --arg serial "$SERIAL" \
  --arg model "$MODEL" \
  --arg bay "$BAY" \
  --arg id_path "$ID_PATH" \
  --arg by_id "$BY_ID" \
  --argjson size_bytes "$SIZE_BYTES" \
  --arg batch_id "$BATCH_ID" \
  --arg intake_time "$(date -Is)" \
  --argjson mounted_count "$MOUNTED" \
  '{case_id:$case_id,batch_id:$batch_id,device:$device,by_id:$by_id,id_path:$id_path,bay:$bay,serial:$serial,model:$model,size_bytes:$size_bytes,intake_time:$intake_time,mounted_count:$mounted_count,status:"intake_complete"}' > "$CDIR/manifest.json"
printf "%s\n" "$CID" > "$STATE_DIR/last_case_id"
printf "[%s] intake complete: %s\n" "$(date -Is)" "$CDIR"
