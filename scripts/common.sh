#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
WEB_DIR=${WEB_DIR:-$(cd -- "$SCRIPT_DIR/../web" && pwd)}
CONFIG_FILE=${FORENSICS_CONFIG:-/etc/forensics/config.yaml}
ROOT_DIR=${ROOT_DIR:-$(awk -F': ' '/^root_dir:/{print $2}' "$CONFIG_FILE")}
BATCH_ID=${BATCH_ID:-$(awk -F': ' '/^batch_id:/{print $2}' "$CONFIG_FILE")}
HASH_ALGO=${HASH_ALGO:-$(awk -F': ' '/^hash_algo:/{print $2}' "$CONFIG_FILE")}
INTAKE_PREFIX=${INTAKE_PREFIX:-$(awk -F': ' '/^intake_prefix:/{print $2}' "$CONFIG_FILE")}
RUNTIME_BASE=${FORENSICS_RUNTIME_BASE:-/var/lib/forensics}
STATE_DIR=${FORENSICS_STATE_DIR:-$RUNTIME_BASE/state}
LOCK_DIR=${FORENSICS_LOCK_DIR:-$RUNTIME_BASE/locks}
QUEUE_DIR=${FORENSICS_QUEUE_DIR:-$RUNTIME_BASE/queue}
BROWSE_STATE_DIR=${FORENSICS_BROWSE_STATE_DIR:-$RUNTIME_BASE/browse}
BROWSE_ROOT=${FORENSICS_BROWSE_ROOT:-$ROOT_DIR/browse}
require_cmd() { command -v "$1" >/dev/null 2>&1 || { echo "missing command: $1" >&2; exit 1; }; }
ensure_dirs() {
  install -d "$ROOT_DIR" "$ROOT_DIR/incoming" "$ROOT_DIR/images" "$ROOT_DIR/logs" "$ROOT_DIR/manifests" "$ROOT_DIR/reports" "$ROOT_DIR/queue" "$ROOT_DIR/maps" "$ROOT_DIR/staging" "$ROOT_DIR/completed" "$ROOT_DIR/failed" "$STATE_DIR" "$LOCK_DIR" "$QUEUE_DIR"
}
normalize_device() {
  local dev="$1"
  if [[ "$dev" != /dev/* ]]; then dev="/dev/$dev"; fi
  readlink -f "$dev"
}
assert_block_device() {
  local dev
  dev=$(normalize_device "$1")
  [[ -b "$dev" ]] || { echo "not a block device: $dev" >&2; exit 1; }
  case "$(basename "$dev")" in
    nvme0n1|nvme1n1|nvme2n1|dm-*|loop*|md*|zd*)
      echo "refusing likely system/virtual device: $dev" >&2
      exit 1
      ;;
  esac
  echo "$dev"
}
serial_or_fallback() {
  local dev="$1" out
  out=$(lsblk -dn -o SERIAL "$dev" 2>/dev/null | tr -d '[:space:]') || true
  if [[ -n "$out" ]]; then printf "%s" "$out"; return; fi
  out=$(udevadm info --query=property --name="$dev" 2>/dev/null | awk -F= '/^(ID_SERIAL_SHORT|ID_SERIAL)=/{print $2; exit}') || true
  if [[ -n "$out" ]]; then printf "%s" "$out"; return; fi
  printf "%s" "$(basename "$dev")"
}
sanitize() { printf "%s" "$1" | tr ' /:' '___' | tr -cd '[:alnum:]_.-'; }
case_id() {
  local dev="$1" serial ts
  serial=$(sanitize "$(serial_or_fallback "$dev")")
  ts=$(date +%Y%m%d-%H%M%S)
  printf "%s_%s_%s" "$INTAKE_PREFIX" "$ts" "$serial"
}
unit_name_for_case() {
  local cid="$1"
  printf "forensics-image-%s" "$(sanitize "$cid")"
}
active_image_unit() {
  systemctl list-units --type=service --state=activating,running --plain --no-legend 'forensics-image-*.service' 2>/dev/null | awk 'NR==1{print $1}'
}
queue_depth() {
  find "$QUEUE_DIR" -maxdepth 1 -type f -name '*.json' 2>/dev/null | wc -l
}
device_id_path() {
  local dev="$1"
  udevadm info --query=property --name="$dev" 2>/dev/null | awk -F= '/^ID_PATH=/{print $2; exit}'
}
device_by_id() {
  local dev="$1" real
  real=$(readlink -f "$dev")
  for p in /dev/disk/by-id/*; do
    [[ -e "$p" ]] || continue
    [[ "$(readlink -f "$p")" == "$real" ]] || continue
    case "$(basename "$p")" in
      ata-*) echo "$p"; return ;;
    esac
  done
  for p in /dev/disk/by-id/*; do
    [[ -e "$p" ]] || continue
    [[ "$(readlink -f "$p")" == "$real" ]] || continue
    case "$(basename "$p")" in
      usb-*|scsi-*) echo "$p"; return ;;
    esac
  done
}
device_bay() {
  local dev="$1" path slot
  path=$(device_id_path "$dev")
  if [[ "$path" =~ scsi-0:0:0:([0-9]+)$ ]]; then
    slot="${BASH_REMATCH[1]}"
    printf 'bay-%s' "$((slot + 1))"
    return
  fi
  echo unknown
}
