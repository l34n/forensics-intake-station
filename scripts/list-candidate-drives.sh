#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
printf '%-8s %-10s %-8s %-8s %-12s %-22s %-20s %-32s %s\n' BAY DEVICE TYPE TRAN HOTPLUG SERIAL MODEL BY_ID PATH
while read -r name type tran hotplug serial model path; do
  case "$name" in
    nvme0n1|nvme1n1|nvme2n1|zd*|dm-*|loop*|md*) continue ;;
  esac
  dev="/dev/$name"
  bay=$(device_bay "$dev")
  by_id=$(basename "$(device_by_id "$dev" || true)")
  printf '%-8s %-10s %-8s %-8s %-12s %-22s %-20s %-32s %s\n' "$bay" "$name" "$type" "${tran:--}" "$hotplug" "${serial:--}" "${model:--}" "${by_id:--}" "$path"
done < <(lsblk -dn -P -o NAME,TYPE,TRAN,HOTPLUG,SERIAL,MODEL,PATH | sed -E 's/(\w+)="([^"]*)"/\2/g')
echo
echo 'by-id:'
ls -1 /dev/disk/by-id 2>/dev/null | egrep -i 'usb|ata|scsi' || true
