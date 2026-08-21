# Repository maintenance workflow

This repository is designed to support a simple loop:

1. edit tracked code locally
2. run local checks
3. deploy tracked files to the host
4. refresh local snapshots from the host when needed
5. commit only the public-safe tracked tree

## Convenience commands

From the repo root:

```bash
make check
make smoke
make deploy HOST=pv1
make refresh HOST=pv1
make deploy-named HOST_NAME=pv1
make refresh-named HOST_NAME=pv1 ARCHIVE_AFTER_REFRESH=1
make archive-snapshots
make git-status
```

## Named host inventory

To avoid repeating host arguments, copy the example inventory:

```bash
mkdir -p .local
cp config/examples/hosts.env.example .local/hosts.env
```

Then edit `.local/hosts.env` with your real hosts.

Example commands:

```bash
make deploy-named HOST_NAME=pv1
make refresh-named HOST_NAME=pv1
```

## What the helper scripts do

### `deploy/deploy.sh`

Syncs tracked runtime code to a target host:

- `scripts/` -> `/opt/forensics/bin/`
- `web/` -> `/opt/forensics/web/`
- `systemd/` -> `/etc/systemd/system/`

It uses `rsync`, creates target directories if needed, fixes executable bits, and runs `systemctl daemon-reload` on the target.
By default it does not use `--delete`, so deployment is conservative. Set `PRUNE=1` only when the managed directories should be aggressively cleaned.

Dry-run example:

```bash
DRY_RUN=1 make deploy HOST=pv1
```

Prune example:

```bash
PRUNE=1 make deploy HOST=pv1
```

### `deploy/refresh-from-host.sh`

Pulls current live files back into the local working tree:

- `/opt/forensics/bin/` -> `scripts/`
- `/opt/forensics/web/` -> `web/`
- selected systemd units -> `systemd/`
- host snapshots -> `config/live-snapshots/`

This is useful when an operational hotfix was made on the host and needs to be captured back into git.
If `ARCHIVE_AFTER_REFRESH=1` is set, the refreshed live snapshots are also archived locally under `.local/snapshot-archive/`.

Dry-run example:

```bash
DRY_RUN=1 make refresh HOST=pv1
```

## Suggested maintenance loop

```bash
make check
make smoke
git status --short
make deploy-named HOST_NAME=pv1
make refresh-named HOST_NAME=pv1 ARCHIVE_AFTER_REFRESH=1
git diff
git add .
git commit -m "Describe the change"
```

## Public/private split

Tracked code and docs stay in git.
Local operational snapshots remain in `config/live-snapshots/` and are ignored by git.
Local host inventory stays in `.local/hosts.env`, and snapshot archives stay in `.local/snapshot-archive/`.
That keeps the repository usable as a public codebase while still making it practical to operate a private live system.
