#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in jq python3 file blkid fdisk hexdump strings; do require_cmd "$cmd"; done
usage(){ echo "usage: recon-opaque-image.sh <case-id>" >&2; }
[[ $# -eq 1 ]] || { usage; exit 1; }
CID="$1"
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
[[ -f "$MANIFEST" ]] || { echo "missing manifest: $MANIFEST" >&2; exit 1; }
IMG=$(jq -r '.image_path // empty' "$MANIFEST")
[[ -n "$IMG" && -f "$IMG" ]] || { echo "missing image for case $CID" >&2; exit 1; }
RDIR="$ROOT_DIR/reports/$CID/recon"
mkdir -p "$RDIR"
FILE_TXT="$RDIR/file.txt"
BLKID_TXT="$RDIR/blkid-probe.txt"
FDISK_TXT="$RDIR/fdisk.txt"
HEX_TXT="$RDIR/header-hex.txt"
STR_TXT="$RDIR/strings-head.txt"
SUMMARY_JSON="$RDIR/summary.json"
NOTES_MD="$RDIR/recon-notes.md"
file -bs "$IMG" > "$FILE_TXT" 2>&1 || true
blkid -p "$IMG" > "$BLKID_TXT" 2>&1 || true
fdisk -l "$IMG" > "$FDISK_TXT" 2>&1 || true
hexdump -C -n 4096 "$IMG" > "$HEX_TXT" 2>&1 || true
strings -a -n 6 "$IMG" | head -n 400 > "$STR_TXT" 2>&1 || true
python3 - <<PY
import json, pathlib, re, subprocess
cid = ${CID@Q}
img = pathlib.Path(${IMG@Q})
rdir = pathlib.Path(${RDIR@Q})
text = {
    'file': pathlib.Path(${FILE_TXT@Q}).read_text(errors='replace'),
    'blkid': pathlib.Path(${BLKID_TXT@Q}).read_text(errors='replace'),
    'fdisk': pathlib.Path(${FDISK_TXT@Q}).read_text(errors='replace'),
    'hex': pathlib.Path(${HEX_TXT@Q}).read_text(errors='replace'),
    'strings': pathlib.Path(${STR_TXT@Q}).read_text(errors='replace'),
}
markers = []
def hit(name, why):
    markers.append({'name': name, 'why': why})
combo = '\n'.join(text.values()).lower()
if 'ntfs' in combo:
    hit('ntfs', 'NTFS markers seen in blkid/file/strings output')
if 'exfat' in combo:
    hit('exfat', 'exFAT markers seen')
if 'fat32' in combo or 'fat16' in combo or 'msdos' in combo:
    hit('fat', 'FAT/msdos markers seen')
if 'ext4' in combo or 'ext3' in combo or 'ext2' in combo:
    hit('ext', 'ext filesystem markers seen')
if 'bitlocker' in combo or '-fve-fs-' in combo:
    hit('bitlocker', 'BitLocker/FVE markers seen')
if 'luks' in combo:
    hit('luks', 'LUKS markers seen')
if 'veracrypt' in combo or 'truecrypt' in combo:
    hit('truecrypt_veracrypt', 'TrueCrypt/VeraCrypt markers seen')
if 'apple' in combo and ('hfs' in combo or 'apfs' in combo):
    hit('apple_fs', 'Possible HFS/APFS markers seen')
if 'zfs' in combo or 'uberblock' in combo:
    hit('zfs', 'Possible ZFS markers seen')
if 'lvm2' in combo:
    hit('lvm2', 'LVM2 markers seen')
if 'linux_raid_member' in combo or 'raid' in combo and 'member' in combo:
    hit('raid_member', 'Possible RAID member signature seen')
if not markers:
    # crude direct header checks
    hex_txt = text['hex']
    if '45 52 46 53' in hex_txt or '46 56 45 2d 46 53' in hex_txt:
        hit('bitlocker_maybe', 'Header contains ERFS/FVE-style bytes')
recon_status = 'identified-signature' if markers else 'unknown-opaque'
notes = []
notes.append(f'# Opaque image reconnaissance for {cid}')
notes.append('')
notes.append(f'- Image: {img}')
notes.append(f'- Recon status: {recon_status}')
notes.append('')
if markers:
    notes.append('## Signature hits')
    for m in markers:
        notes.append(f"- {m['name']}: {m['why']}")
else:
    notes.append('No strong container/filesystem signature was identified from basic probes.')
notes.append('')
notes.append('## Suggested next step')
if any(m['name'].startswith('bitlocker') for m in markers):
    notes.append('- Treat as likely BitLocker/FVE; look for recovery keys or Windows provenance.')
elif any(m['name']=='luks' for m in markers):
    notes.append('- Treat as likely LUKS container; attempt luksDump only with correct tooling and copy-safe workflow.')
elif any(m['name']=='zfs' for m in markers):
    notes.append('- Treat as possible ZFS member/device; inspect labels and pool metadata, not normal file browsing.')
elif any(m['name']=='raid_member' for m in markers):
    notes.append('- Treat as a possible RAID member; reconstruction may require sibling disks.')
else:
    notes.append('- Continue with deeper signature/offset/container reconnaissance before any recovery promises.')
summary = {
    'case_id': cid,
    'image_path': str(img),
    'recon_status': recon_status,
    'signature_hits': markers,
    'file_probe': text['file'].strip() or None,
    'blkid_probe': text['blkid'].strip() or None,
}
(rdir / 'recon-notes.md').write_text('\n'.join(notes) + '\n')
(rdir / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
PY
printf '%s\n' "$RDIR"
