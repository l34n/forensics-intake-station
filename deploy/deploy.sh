#!/usr/bin/env bash
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
TARGET_HOST=${TARGET_HOST:-${1:-}}
TARGET_ROOT=${TARGET_ROOT:-/}
RSYNC_SSH=${RSYNC_SSH:-ssh}
DRY_RUN=${DRY_RUN:-0}
PRUNE=${PRUNE:-0}

usage() {
  cat <<'EOF'
Usage:
  deploy/deploy.sh <host>

Environment overrides:
  TARGET_HOST       SSH host alias or user@host
  TARGET_ROOT       Root prefix on the target host (default: /)
  RSYNC_SSH         SSH command for rsync (default: ssh)
  DRY_RUN=1         Preview changes without copying files
  PRUNE=1           Allow rsync --delete inside managed directories

What it deploys:
  scripts/  -> /opt/forensics/bin/
  web/      -> /opt/forensics/web/
  systemd/  -> /etc/systemd/system/

What it does not deploy automatically:
  - config/live-snapshots/
  - evidence data
  - git metadata
EOF
}

[[ -n "$TARGET_HOST" ]] || { usage >&2; exit 1; }

run() {
  if [[ "$DRY_RUN" == "1" ]]; then
    printf '+ %q' "$@"
    printf '\n'
  else
    "$@"
  fi
}

rsync_copy() {
  local src="$1" dst="$2"
  local -a cmd=(rsync -av -e "$RSYNC_SSH" --exclude='__pycache__/' --exclude='*.pyc' --exclude='*.pre-*')
  if [[ "$PRUNE" == "1" ]]; then
    cmd+=(--delete)
  fi
  if [[ "$DRY_RUN" == "1" ]]; then
    cmd+=(--dry-run --itemize-changes)
  fi
  cmd+=("$src" "$TARGET_HOST:$dst")
  "${cmd[@]}"
}

target_path() {
  local rel="$1"
  if [[ "$TARGET_ROOT" == "/" ]]; then
    printf '/%s' "${rel#/}"
  else
    printf '%s/%s' "${TARGET_ROOT%/}" "${rel#/}"
  fi
}

BIN_DST=$(target_path /opt/forensics/bin/)
WEB_DST=$(target_path /opt/forensics/web/)
SYSTEMD_DST=$(target_path /etc/systemd/system/)

run "$RSYNC_SSH" "$TARGET_HOST" "install -d '$BIN_DST' '$WEB_DST' '$SYSTEMD_DST'"
rsync_copy "$REPO_DIR/scripts/" "$BIN_DST"
rsync_copy "$REPO_DIR/web/" "$WEB_DST"
rsync_copy "$REPO_DIR/systemd/" "$SYSTEMD_DST"

run "$RSYNC_SSH" "$TARGET_HOST" "chmod 755 '$BIN_DST'/*.sh '$WEB_DST'/*.py && systemctl daemon-reload"

cat <<EOF
Deploy complete.
Target host: $TARGET_HOST
Deployed:
  $BIN_DST
  $WEB_DST
  $SYSTEMD_DST
Next steps on the host if needed:
  systemctl restart forensics-status-page.service
  systemctl restart forensics-browse-gui.service
EOF
