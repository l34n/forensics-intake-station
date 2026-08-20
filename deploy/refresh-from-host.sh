#!/usr/bin/env bash
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TARGET_HOST=${TARGET_HOST:-${1:-}}
RSYNC_SSH=${RSYNC_SSH:-ssh}
DRY_RUN=${DRY_RUN:-0}
ARCHIVE_AFTER_REFRESH=${ARCHIVE_AFTER_REFRESH:-0}

usage() {
  cat <<'EOF'
Usage:
  deploy/refresh-from-host.sh <host>

Environment overrides:
  TARGET_HOST       SSH host alias or user@host
  RSYNC_SSH         SSH command for rsync (default: ssh)
  DRY_RUN=1         Preview changes without copying files
  ARCHIVE_AFTER_REFRESH=1  Archive live snapshots locally after refresh

What it refreshes locally:
  /opt/forensics/bin/            -> scripts/
  /opt/forensics/web/            -> web/
  /etc/systemd/system/forensics* -> systemd/
  /etc/forensics/config.yaml     -> config/live-snapshots/
  /etc/fstab                     -> config/live-snapshots/
  /etc/network/interfaces        -> config/live-snapshots/
EOF
}

[[ -n "$TARGET_HOST" ]] || { usage >&2; exit 1; }

mkdir -p "$REPO_DIR/config/live-snapshots" "$REPO_DIR/systemd"

rsync_copy() {
  local src="$1" dst="$2"
  local -a cmd=(rsync -av -e "$RSYNC_SSH" --exclude='__pycache__/' --exclude='*.pyc' --exclude='*.pre-*')
  if [[ "$DRY_RUN" == "1" ]]; then
    cmd+=(--dry-run --itemize-changes)
  fi
  cmd+=("$TARGET_HOST:$src" "$dst")
  "${cmd[@]}"
}

rsync_copy /opt/forensics/bin/ "$REPO_DIR/scripts/"
rsync_copy /opt/forensics/web/ "$REPO_DIR/web/"
rsync_copy /etc/systemd/system/forensics-status-page.service "$REPO_DIR/systemd/"
rsync_copy /etc/systemd/system/forensics-browse-gui.service "$REPO_DIR/systemd/"
rsync_copy /etc/forensics/config.yaml "$REPO_DIR/config/live-snapshots/forensics-config.yaml"
rsync_copy /etc/fstab "$REPO_DIR/config/live-snapshots/fstab"
rsync_copy /etc/network/interfaces "$REPO_DIR/config/live-snapshots/interfaces"

cat <<EOF
Refresh complete.
Host: $TARGET_HOST
Updated local working tree from live host state.
Remember: config/live-snapshots/ stays ignored by git.
EOF

if [[ "$ARCHIVE_AFTER_REFRESH" == "1" && "$DRY_RUN" != "1" ]]; then
  "$REPO_DIR/deploy/archive-live-snapshots.sh"
fi
