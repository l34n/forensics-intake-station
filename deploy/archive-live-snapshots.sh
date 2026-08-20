#!/usr/bin/env bash
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
SNAPSHOT_SRC=${SNAPSHOT_SRC:-$REPO_DIR/config/live-snapshots}
ARCHIVE_ROOT=${ARCHIVE_ROOT:-$REPO_DIR/.local/snapshot-archive}
STAMP=${STAMP:-$(date +%Y%m%d-%H%M%S)}
DEST="$ARCHIVE_ROOT/$STAMP"
LATEST_LINK="$ARCHIVE_ROOT/latest"

[[ -d "$SNAPSHOT_SRC" ]] || { echo "snapshot source missing: $SNAPSHOT_SRC" >&2; exit 1; }
mkdir -p "$DEST"

cp -a "$SNAPSHOT_SRC/." "$DEST/"

python3 - <<'PY' "$DEST"
import hashlib, json, pathlib, sys
root = pathlib.Path(sys.argv[1])
manifest = {"files": []}
for path in sorted(p for p in root.rglob('*') if p.is_file()):
    data = path.read_bytes()
    manifest["files"].append({
        "path": str(path.relative_to(root)),
        "size": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
    })
(root / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n')
PY

ln -sfn "$DEST" "$LATEST_LINK"

echo "Archived live snapshots to: $DEST"
echo "Latest link: $LATEST_LINK"
