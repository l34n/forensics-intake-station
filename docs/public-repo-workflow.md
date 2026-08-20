# Example deployment notes

This repo is intended to be public-safe by default.

What stays local only
- `config/live-snapshots/`
- any evidence data, case manifests, images, hashes, reports, browse mounts, queue state, or runtime artifacts
- any personal/private `.env` files

What is safe to publish
- `scripts/`
- `web/`
- `systemd/`
- `config/examples/`
- `docs/`
- `README.md`

Typical public workflow
1. Keep using the repo locally on your workstation
2. Pull fresh code/config snapshots from pv1 when you want, but let `.gitignore` keep `config/live-snapshots/` untracked
3. Make source-of-truth edits in the tracked files
4. Commit and push the tracked tree to GitHub
5. Deploy back to pv1 separately

Suggested next improvement
- add a `deploy/` script that rsyncs tracked files back to pv1
- add a `pull-from-pv1/` script that refreshes local live snapshots without tracking them
