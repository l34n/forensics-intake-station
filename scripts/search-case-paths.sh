#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
usage(){ echo "usage: search-case-paths.sh <case-id> <regex>" >&2; }
[[ $# -eq 2 ]] || { usage; exit 1; }
CID="$1"
REGEX="$2"
CSV="$ROOT_DIR/reports/$CID/triage/path-hits.csv"
[[ -f "$CSV" ]] || $SCRIPT_DIR/investigate-case.sh "$CID" >/dev/null
python3 - <<PY
import csv, re, sys
path = ${CSV@Q}
regex = re.compile(${REGEX@Q}, re.I)
with open(path, newline='') as f:
    rows = list(csv.DictReader(f))
matched = [r for r in rows if regex.search(r['path']) or regex.search(r['category']) or regex.search(r['extension'])]
for r in matched[:200]:
    print(f"{r['category']:20} fs={r['filesystem']} off={r['start_sector']} inode={r['inode']:12} {r['path']}")
print(f"\nmatched={len(matched)}")
PY
