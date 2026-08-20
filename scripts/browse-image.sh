#!/usr/bin/env bash
set -euo pipefail
. /opt/forensics/bin/common.sh
ensure_dirs
BROWSE_ROOT="$ROOT_DIR/browse"
BROWSE_STATE_DIR=/var/lib/forensics/browse
for cmd in jq python3 mount findmnt losetup; do require_cmd "$cmd"; done
usage(){ echo "usage: browse-image.sh <case-id>" >&2; }
[[ $# -eq 1 ]] || { usage; exit 1; }
CID="$1"
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
[[ -f "$MANIFEST" ]] || { echo "missing manifest: $MANIFEST" >&2; exit 1; }
IMG=$(jq -r '.image_path // empty' "$MANIFEST")
[[ -n "$IMG" && -f "$IMG" ]] || { echo "case has no completed image_path: $CID" >&2; exit 1; }
TRIAGE="$ROOT_DIR/reports/$CID/triage/summary.json"
[[ -f "$TRIAGE" ]] || { echo "missing triage summary: $TRIAGE" >&2; exit 1; }
install -d "$BROWSE_ROOT/$CID" "$BROWSE_STATE_DIR"
python3 - <<PY
import json, pathlib, subprocess, sys, os
cid = ${CID@Q}
img = ${IMG@Q}
triage = json.loads(pathlib.Path(${TRIAGE@Q}).read_text())
browse_root = pathlib.Path(${BROWSE_ROOT@Q}) / cid
state_dir = pathlib.Path(${BROWSE_STATE_DIR@Q})
mounts = []
parts = triage.get('partitions') or []
if not parts:
    raise SystemExit('no partitions in triage summary')
for idx, part in enumerate(parts, start=1):
    fs_type = (part.get('fs_type') or '').lower()
    if not (part.get('fsstat_ok') or part.get('fls_top_ok') or fs_type):
        continue
    start = int(part.get('start_sector') or 0)
    offset = start * 512
    mnt = browse_root / f'fs{idx}'
    mnt.mkdir(parents=True, exist_ok=True)
    if subprocess.run(['findmnt','-n',str(mnt)], capture_output=True, text=True).returncode == 0:
        mounts.append({'mountpoint': str(mnt), 'status': 'already-mounted', 'start_sector': start, 'fs_type': part.get('fs_type')})
        continue
    cmd = ['mount','-o',f'ro,loop,offset={offset}', img, str(mnt)]
    if fs_type.startswith('ntfs'):
        cmd = ['mount','-t','ntfs-3g','-o',f'ro,loop,offset={offset}', img, str(mnt)]
    elif fs_type.startswith('fat'):
        cmd = ['mount','-t','vfat','-o',f'ro,loop,offset={offset}', img, str(mnt)]
    cp = subprocess.run(cmd, capture_output=True, text=True)
    if cp.returncode != 0:
        mounts.append({'mountpoint': str(mnt), 'status': 'mount-failed', 'start_sector': start, 'fs_type': part.get('fs_type'), 'error': (cp.stderr or cp.stdout).strip()})
        continue
    mounts.append({'mountpoint': str(mnt), 'status': 'mounted', 'start_sector': start, 'fs_type': part.get('fs_type')})
state = {'case_id': cid, 'image_path': img, 'mounts': mounts}
(state_dir / f'{cid}.json').write_text(json.dumps(state, indent=2) + '\n')
print(json.dumps(state, indent=2))
PY
