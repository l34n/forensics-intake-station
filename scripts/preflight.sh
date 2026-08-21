#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in lsblk blkid fdisk jq smartctl hdparm sha256sum b3sum ddrescue udevadm findmnt awk date blockdev; do require_cmd "$cmd"; done
findmnt -T "$ROOT_DIR" >/dev/null 2>&1 || { echo "root_dir not on a mounted filesystem: $ROOT_DIR" >&2; exit 1; }
printf "forensics root: %s\n" "$ROOT_DIR"
df -h "$ROOT_DIR"
printf "tools ok\n"
