#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
BROWSE_ROOT="$ROOT_DIR/browse"
usage(){ echo "usage: unbrowse-image.sh <case-id>" >&2; }
[[ $# -eq 1 ]] || { usage; exit 1; }
CID="$1"
STATE="$BROWSE_STATE_DIR/$CID.json"
if [[ -f "$STATE" ]]; then
  python3 - <<PY
import json, pathlib, subprocess
state = json.loads(pathlib.Path(${STATE@Q}).read_text())
for m in reversed(state.get('mounts', [])):
    mp = m.get('mountpoint')
    if mp and subprocess.run(['findmnt','-n',mp], capture_output=True).returncode == 0:
        subprocess.run(['umount', mp], check=False)
PY
fi
rm -f "$STATE"
rm -rf "$BROWSE_ROOT/$CID"
echo "unbrowsed $CID"
