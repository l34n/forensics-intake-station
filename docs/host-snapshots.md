# Host snapshot notes

These files were copied from pv1 so you can keep a local record of the live operating context when exported.

Files
- `forensics-config.yaml`
- `fstab`
- `interfaces`

Status
- This directory is intentionally ignored by git.
- That lets you keep using the same repo locally without publishing host-specific details.

Warning
- These are host-specific snapshots, not generic templates.
- They may contain private network addresses, mount targets, bridge names, and other environment-specific details.
- Do not manually force-add them to a public repo unless you have redacted them.

Public-safe alternative
- Use `config/examples/` for tracked templates.
