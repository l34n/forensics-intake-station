#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in jq icat python3; do require_cmd "$cmd"; done
usage(){ echo "usage: export-case-matches.sh <case-id> <regex> [limit]" >&2; }
[[ $# -ge 2 && $# -le 3 ]] || { usage; exit 1; }
CID="$1"; REGEX="$2"; LIMIT="${3:-25}"
CSV="$ROOT_DIR/reports/$CID/triage/path-hits.csv"
[[ -f "$CSV" ]] || $SCRIPT_DIR/investigate-case.sh "$CID" >/dev/null
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
IMG=$(jq -r '.image_path // empty' "$MANIFEST")
[[ -n "$IMG" && -f "$IMG" ]] || { echo "missing image for case $CID" >&2; exit 1; }
OUTDIR="$ROOT_DIR/reports/$CID/exports/matches-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUTDIR"
python3 - <<PY
import csv, os, pathlib, re, subprocess
csv_path = ${CSV@Q}
regex = re.compile(${REGEX@Q}, re.I)
limit = int(${LIMIT@Q})
outdir = pathlib.Path(${OUTDIR@Q})
img = ${IMG@Q}
count = 0
manifest_rows = []
with open(csv_path, newline='') as f:
    for row in csv.DictReader(f):
        if count >= limit:
            break
        if row['category'] == 'system':
            continue
        if not regex.search(row['path']) and not regex.search(row['category']) and not regex.search(row['extension']):
            continue
        inode = row['inode']
        start = row['start_sector']
        leaf = pathlib.Path(row['path']).name or f"inode-{inode}"
        safe_leaf = re.sub(r'[^A-Za-z0-9._-]+', '_', leaf)[:120]
        dest = outdir / f"{count:03d}_fs{row['filesystem']}_off{start}_inode{inode}_{safe_leaf}"
        with open(dest, 'wb') as out:
            cp = subprocess.run(['icat','-o',str(start),img,str(inode)], stdout=out, stderr=subprocess.PIPE)
        if cp.returncode == 0:
            manifest_rows.append({**row, 'export_path': str(dest)})
            count += 1
        else:
            try:
                dest.unlink()
            except FileNotFoundError:
                pass
man = outdir / 'exports.csv'
with open(man, 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=['filesystem','start_sector','inode','entry_type','path','extension','category','export_path'])
    w.writeheader(); w.writerows(manifest_rows)
print(outdir)
print(f'exported={len(manifest_rows)}')
PY
