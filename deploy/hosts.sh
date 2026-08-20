#!/usr/bin/env bash
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
HOSTS_FILE=${HOSTS_FILE:-$REPO_DIR/.local/hosts.env}

usage() {
  cat <<'EOF'
Named host inventory helper.

Expected file:
  .local/hosts.env

Format:
  HOST_<name>_TARGET_HOST=<ssh-host>
  HOST_<name>_TARGET_ROOT=/
  HOST_<name>_RSYNC_SSH=ssh

Example:
  HOST_pv1_TARGET_HOST=pv1
  HOST_pv1_TARGET_ROOT=/

Usage:
  source deploy/hosts.sh
  resolve_host_profile pv1
EOF
}

resolve_host_profile() {
  local name=${1:-}
  [[ -n "$name" ]] || { echo "missing host profile name" >&2; return 1; }
  [[ -f "$HOSTS_FILE" ]] || {
    echo "host inventory not found: $HOSTS_FILE" >&2
    echo "copy config/examples/hosts.env.example to .local/hosts.env and edit it" >&2
    return 1
  }

  # shellcheck disable=SC1090
  . "$HOSTS_FILE"

  local prefix="HOST_${name}_"
  local target_host_var="${prefix}TARGET_HOST"
  local target_root_var="${prefix}TARGET_ROOT"
  local rsync_ssh_var="${prefix}RSYNC_SSH"

  local resolved_target_host=${!target_host_var:-}
  local resolved_target_root=${!target_root_var:-/}
  local resolved_rsync_ssh=${!rsync_ssh_var:-ssh}

  [[ -n "$resolved_target_host" ]] || {
    echo "host profile not defined: $name" >&2
    echo "expected at least $target_host_var in $HOSTS_FILE" >&2
    return 1
  }

  export TARGET_HOST="$resolved_target_host"
  export TARGET_ROOT="$resolved_target_root"
  export RSYNC_SSH="$resolved_rsync_ssh"
}

if [[ ${1:-} == "--help" ]]; then
  usage
fi
