#!/usr/bin/env bash
set -euo pipefail
BROWSE_STATE_DIR=/var/lib/forensics/browse
python3 - <<'PY'
import json, pathlib
root = pathlib.Path('/var/lib/forensics/browse')
rows=[]
for p in sorted(root.glob('*.json')):
    try:
        d=json.loads(p.read_text())
        rows.append(d)
    except Exception:
        pass
print(json.dumps(rows, indent=2))
PY
