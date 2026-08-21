# Forensics Intake Station

Forensics Intake Station is a host-native acquisition and triage toolkit for a Linux imaging workstation.
It is designed for a simple operational flow:

- intake a newly attached evidence drive
- image it with `ddrescue`
- record manifests, logs, SMART data, and hashes
- queue additional jobs behind the active image
- triage completed images
- mount readable images read-only for browser access
- expose live status and browse views over HTTP

The repository tracks the code, web apps, and service units.
Host-specific snapshots and runtime evidence data stay local and are excluded from git.

## Repository layout

- `scripts/` — shell scripts for intake, imaging, queueing, triage, investigation, browse mounts, and exports
- `web/` — Python web apps for the live status page and read-only image browser
- `systemd/` — service units for the status page and browse GUI
- `config/examples/` — public-safe configuration examples, including optional service environment files
- `config/live-snapshots/` — local host snapshots ignored by git
- `docs/` — supporting notes for public/private workflow

## Features

- bay-aware drive intake metadata
- durable imaging via `systemd` transient units
- serialized image queue runner
- automatic queued-job handoff at the end of an imaging run, with a manual dashboard trigger as backup
- live status dashboard with SSE updates
- swap-readiness panel that tells the operator when it is safe to pull/swap drives
- queue-control action to start the next queued imaging job from the dashboard when the runner stalls
- post-image triage and investigation workflow
- opaque-image reconnaissance helpers
- read-only browser GUI for readable filesystems inside saved images
- automatic post-image investigation
- automatic browse mounting for readable completed images when triage succeeds

## Runtime layout on the host

The scripts assume this host layout by default:

- scripts: `/opt/forensics/bin`
- web apps: `/opt/forensics/web`
- config: `/etc/forensics/config.yaml`
- runtime state: `/var/lib/forensics/{state,queue,locks}`
- evidence root: configured by `root_dir` in `config.yaml`

The evidence root is expected to contain:

- `incoming/`
- `images/`
- `logs/`
- `manifests/`
- `reports/`
- `queue/`
- `maps/`
- `staging/`
- `completed/`
- `failed/`
- `browse/`

## Core dependencies

Required command-line tools used directly by the scripts include:

- `bash`
- `python3`
- `jq`
- `ddrescue`
- `smartctl`
- `hdparm`
- `lsblk`
- `blkid`
- `fdisk`
- `udevadm`
- `findmnt`
- `sha256sum`
- `b3sum`
- `blockdev`

Additional investigation helpers used by the triage/export workflow include:

- Sleuth Kit tools such as `mmls`, `fls`, `fsstat`, `icat`, `img_stat`
- `file`
- `strings`

For read-only browse mounting of intact images, the host should also have filesystem tools appropriate to the target media, such as FAT/NTFS/ext read-only mount support.

## Configuration

Example config:

`config/examples/forensics-config.yaml.example`

Current fields:

- `root_dir` — evidence root on mounted storage
- `batch_id` — operator batch label
- `hash_algo` — primary hash label
- `intake_prefix` — case ID prefix

Optional runtime/environment overrides are also documented in:

- `config/examples/forensics-runtime.env.example`
- `config/examples/forensics-status-page.env.example`
- `config/examples/forensics-browse-gui.env.example`

## Setup

For ongoing maintenance after initial install, see `docs/maintenance-workflow.md` and the helper targets in `Makefile`.
The repo includes named-host deploy/refresh helpers, smoke tests, and private local snapshot archiving.

### 1. Clone the repository

```bash
git clone <repo-url>
cd forensics-intake-station-project
```

### 2. Install host packages

Package names vary by distribution, but the host needs the tools listed in `Core dependencies` above.
On Debian/Ubuntu-class systems this typically means packages such as:

- `gddrescue`
- `smartmontools`
- `jq`
- `coreutils`
- `util-linux`
- `hdparm`
- `udev`
- `sleuthkit`
- `file`

### 3. Create runtime directories on the host

```bash
sudo install -d /opt/forensics/bin /opt/forensics/web /etc/forensics /var/lib/forensics/state /var/lib/forensics/queue /var/lib/forensics/locks
```

### 4. Copy scripts and web apps into place

```bash
sudo cp scripts/*.sh /opt/forensics/bin/
sudo chmod 755 /opt/forensics/bin/*.sh
sudo cp web/*.py /opt/forensics/web/
sudo chmod 755 /opt/forensics/web/*.py
```

### 5. Install configuration

Start from the example config:

```bash
sudo cp config/examples/forensics-config.yaml.example /etc/forensics/config.yaml
sudo editor /etc/forensics/config.yaml
```

At minimum, set `root_dir` to mounted evidence storage with enough capacity for acquired images.

### 6. Prepare the evidence root

```bash
sudo install -d \
  "$(awk -F': ' '/^root_dir:/{print $2}' /etc/forensics/config.yaml)"/{incoming,images,logs,manifests,reports,queue,maps,staging,completed,failed,browse}
```

### 7. Install the web services

```bash
sudo cp systemd/forensics-status-page.service /etc/systemd/system/
sudo cp systemd/forensics-browse-gui.service /etc/systemd/system/
```

By default the status service uses environment lines inside the unit, but the tracked service files also support optional environment files for local overrides.
The web apps now default to generic bind/root values, so environment files are the preferred place for host-specific settings.

- `/etc/default/forensics-status-page`
- `/etc/default/forensics-browse-gui`
- `FORENSICS_STATUS_BIND`
- `FORENSICS_STATUS_PORT`
- `FORENSICS_BROWSE_BIND`
- `FORENSICS_BROWSE_PORT`
- `FORENSICS_BROWSE_ROOT`
- `FORENSICS_BROWSE_STATE_DIR`

### 8. Enable and start the web services

```bash
sudo systemctl daemon-reload
sudo systemctl enable --now forensics-status-page.service
sudo systemctl enable --now forensics-browse-gui.service
```

### 9. Run preflight validation

```bash
sudo /opt/forensics/bin/preflight.sh
```

A successful run confirms the configured evidence root is mounted and the required base tools are available.

## Basic usage

### Intake a drive

```bash
sudo /opt/forensics/bin/intake-drive.sh /dev/disk/by-id/<drive-id>
```

### Start imaging immediately

```bash
sudo /opt/forensics/bin/start-image.sh /dev/disk/by-id/<drive-id> <case-id>
```

### Queue a case behind the active job

```bash
sudo /opt/forensics/bin/queue-case.sh /dev/disk/by-id/<drive-id> <case-id>
```

### Show a summary for a case

```bash
/opt/forensics/bin/show-intake-summary.sh <case-id>
```

### Triage a completed image manually

```bash
/opt/forensics/bin/investigate-case.sh <case-id>
/opt/forensics/bin/recon-opaque-image.sh <case-id>
```

### Mount a readable image into the browse GUI manually

```bash
/opt/forensics/bin/browse-image.sh <case-id>
```

### Remove browse mounts for a case

```bash
/opt/forensics/bin/unbrowse-image.sh <case-id>
```

## Web interfaces

Once the services are running:

- status page: `http://<host>:8088/`
- browse GUI: `http://<host>:8089/`

The status page is not just passive telemetry anymore. It now shows:

- live acquisition and queue state
- completion-artifact status
- swap-readiness status, including why a swap is or is not safe yet
- a queue-start action button for kicking the next queued job when the runner needs a shove

The browse GUI only shows images that have been mounted into the browse tree.
Readable completed images can be mounted manually with `browse-image.sh`, and newer pipeline runs can auto-mount them after successful triage.

## Public repo / private local workflow

This repository is set up so the tracked tree stays public-safe by default.

Tracked:

- `scripts/`
- `web/`
- `systemd/`
- `config/examples/`
- `deploy/`
- `Makefile`
- `docs/`
- `README.md`

Ignored locally:

- `config/live-snapshots/`
- runtime evidence data
- local env files
- scratch or mount directories created during local work

That allows a public GitHub repo to hold the code while local host snapshots and private operational data remain untracked.

## Current limitations

- this repository is an exported working stack, not yet a polished installer
- deployment is file-copy based rather than package-managed
- investigation quality depends on the underlying filesystem and available host tools
- opaque or encrypted images will not become browseable unless separately unlocked or decoded

## Next maintenance steps

Repository maintenance is now centered on:

- `make check`
- `make deploy HOST=<host>`
- `make refresh HOST=<host>`
- `docs/maintenance-workflow.md`

Further useful improvements:

- add shell linting beyond `bash -n`
- convert more host-specific assumptions into configuration
- add a sample deploy target inventory for multiple hosts
- add automated smoke tests for the web routes
