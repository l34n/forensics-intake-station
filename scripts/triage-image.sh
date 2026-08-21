#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in jq mmls fsstat fls img_stat python3 timeout fdisk blkid; do require_cmd "$cmd"; done
usage() { echo "usage: triage-image.sh <case-id>" >&2; }
[[ $# -eq 1 ]] || { usage; exit 1; }
CID="$1"
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
[[ -f "$MANIFEST" ]] || { echo "missing manifest: $MANIFEST" >&2; exit 1; }
IMG=$(jq -r '.image_path // empty' "$MANIFEST")
[[ -n "$IMG" && -f "$IMG" ]] || { echo "case has no completed image_path: $CID" >&2; exit 1; }
TDIR="$ROOT_DIR/reports/$CID/triage"
mkdir -p "$TDIR/filesystems"
SUMMARY_JSON="$TDIR/summary.json"
NOTES="$TDIR/notes.txt"
MMLS_TXT="$TDIR/partitions.txt"
IMGSTAT_TXT="$TDIR/image-stat.txt"
TOP_JSON="$TDIR/top-level.json"
LIKELY_TXT="$TDIR/likely-user-data.txt"
EXT_CSV="$TDIR/extension-summary.csv"
LARGEST_CSV="$TDIR/largest-paths.csv"
FLS_ALL="$TDIR/filesystems/all-recursive-fls.txt"
printf '[%s] triage start %s\n' "$(date -Is)" "$CID" > "$NOTES"
printf 'case_id=%s\nimage=%s\n\n' "$CID" "$IMG" >> "$NOTES"
img_stat "$IMG" > "$IMGSTAT_TXT" 2>&1 || true
mmls "$IMG" > "$MMLS_TXT" 2>&1 || true
FDISK_TXT="$TDIR/fdisk.txt"
BLKID_TXT="$TDIR/blkid.txt"
fdisk -l "$IMG" > "$FDISK_TXT" 2>&1 || true
blkid -p "$IMG" > "$BLKID_TXT" 2>&1 || true
python3 - <<PY
import csv, json, pathlib, re, subprocess, collections
cid = ${CID@Q}
img = pathlib.Path(${IMG@Q})
tdir = pathlib.Path(${TDIR@Q})
mmls_txt = pathlib.Path(${MMLS_TXT@Q}).read_text(errors='replace')
fdisk_txt = pathlib.Path(${FDISK_TXT@Q}).read_text(errors='replace')
blkid_txt = pathlib.Path(${BLKID_TXT@Q}).read_text(errors='replace')
notes = pathlib.Path(${NOTES@Q})
parts = []
for line in mmls_txt.splitlines():
    m = re.match(r'^\s*(\d{3}:\s*\d+)\s+(\S+)\s+(\d+)\s+(\d+)\s+(\d+)\s+(.*\S)\s*$', line)
    if not m:
        continue
    slot, start, end, length, desc = m.group(1), m.group(3), m.group(4), m.group(5), m.group(6)
    desc_l = desc.lower()
    if any(x in desc_l for x in ['unallocated', 'metadata', 'table']):
        continue
    parts.append({'slot': slot, 'start_sector': int(start), 'end_sector': int(end), 'length_sectors': int(length), 'description': desc})
if not parts:
    for line in fdisk_txt.splitlines():
        m = re.match(r'^.+\s+(\d+)\s+(\d+)\s+(\d+)\s+([0-9A-Fa-f]+|\S+)\s+(.+)$', line.strip())
        if not m:
            continue
        start, end, sectors, ptype, desc = m.groups()
        if start == 'Disk':
            continue
        if 'bytes' in desc and 'sectors' in desc:
            continue
        parts.append({'slot': f'fdisk-{len(parts)+1}', 'start_sector': int(start), 'end_sector': int(end), 'length_sectors': int(sectors), 'description': f'{ptype} {desc}'})
    if not parts and 'PTTYPE="dos"' in blkid_txt:
        notes.write_text(notes.read_text() + 'DOS partition table detected by blkid, but no fdisk rows parsed.\n')
    if not parts:
        notes.write_text(notes.read_text() + 'No partition entries parsed from mmls/fdisk; will try raw filesystem triage.\n')
        parts = [{'slot': 'raw', 'start_sector': 0, 'end_sector': None, 'length_sectors': None, 'description': 'raw-image'}]
summary = {'case_id': cid, 'image_path': str(img), 'partitions': [], 'triage_status': 'started'}
all_fls_lines = []
all_top = []
ext_counter = collections.Counter()
interesting = []
size_rows = []
for idx, part in enumerate(parts, start=1):
    pdir = tdir / 'filesystems' / f'fs{idx}'
    pdir.mkdir(parents=True, exist_ok=True)
    start = str(part['start_sector'])
    (pdir / 'partition.json').write_text(json.dumps(part, indent=2) + '\n')
    fsstat = subprocess.run(['timeout','120','fsstat','-o',start,str(img)], capture_output=True, text=True)
    fsstat_text = (fsstat.stdout or '') + (('\n' + fsstat.stderr) if fsstat.stderr else '')
    (pdir / 'fsstat.txt').write_text(fsstat_text)
    fs_type = None
    for line in fsstat_text.splitlines()[:80]:
        if ':' in line and any(k in line.lower() for k in ['file system type', 'ftype']):
            fs_type = line.split(':',1)[1].strip()
            break
    top = subprocess.run(['timeout','120','fls','-o',start,str(img)], capture_output=True, text=True)
    top_text = (top.stdout or '') + (('\n' + top.stderr) if top.stderr else '')
    (pdir / 'top-level.txt').write_text(top_text)
    recursive = subprocess.run(['timeout','300','fls','-r','-p','-o',start,str(img)], capture_output=True, text=True)
    recursive_text = (recursive.stdout or '') + (('\n' + recursive.stderr) if recursive.stderr else '')
    (pdir / 'recursive-fls.txt').write_text(recursive_text)
    all_fls_lines.append(f'===== fs{idx} start={start} {part["description"]} =====\n')
    all_fls_lines.append(recursive_text)
    partition_summary = {'slot': part['slot'], 'start_sector': part['start_sector'], 'description': part['description'], 'fs_type': fs_type, 'fsstat_ok': fsstat.returncode == 0, 'fls_top_ok': top.returncode == 0, 'fls_recursive_ok': recursive.returncode == 0}
    top_entries = []
    for line in top_text.splitlines():
        s=line.strip()
        if not s or s.startswith(('Classified','Error','Cannot','Invalid')):
            continue
        top_entries.append(s)
    partition_summary['top_level_sample'] = top_entries[:100]
    for line in recursive_text.splitlines():
        s=line.strip()
        if not s or s.startswith(('Classified','Error','Cannot','Invalid')):
            continue
        low = s.lower()
        if any(tok in low for tok in ['/users/', '/documents and settings/', '/windows/', '/program files/', '/home/', '/desktop', '/downloads', '/documents', '/pictures', '/photos', '/videos', '.pst', '.ost', '.mbox', '.sqlite', '.kdbx', '.qb', '.qbw', '.zip', '.7z', '.rar']):
            interesting.append(s)
        m_ext = re.search(r'\.([A-Za-z0-9]{1,10})$', s)
        if m_ext:
            ext_counter[m_ext.group(1).lower()] += 1
        m_size = re.search(r'\((\d+)\)\s*$', s)
        if m_size:
            size_rows.append((int(m_size.group(1)), s))
    all_top.append({'filesystem': f'fs{idx}', 'start_sector': part['start_sector'], 'description': part['description'], 'entries': top_entries[:100]})
    summary['partitions'].append(partition_summary)
(pathlib.Path(${FLS_ALL@Q})).write_text(''.join(all_fls_lines))
(pathlib.Path(${TOP_JSON@Q})).write_text(json.dumps(all_top, indent=2) + '\n')
interesting = interesting[:500]
(pathlib.Path(${LIKELY_TXT@Q})).write_text('\n'.join(interesting) + ('\n' if interesting else ''))
with open(${EXT_CSV@Q}, 'w', newline='') as f:
    w = csv.writer(f)
    w.writerow(['extension','count'])
    for ext, count in ext_counter.most_common(200):
        w.writerow([ext, count])
with open(${LARGEST_CSV@Q}, 'w', newline='') as f:
    w = csv.writer(f)
    w.writerow(['size_hint','path'])
    for size, path in sorted(size_rows, reverse=True)[:200]:
        w.writerow([size, path])
if not ext_counter and not interesting and not any(p['fsstat_ok'] or p['fls_top_ok'] or p['fls_recursive_ok'] for p in summary['partitions']):
    summary['triage_status'] = 'no-readable-filesystem'
else:
    summary['triage_status'] = 'complete'
summary['interesting_path_count'] = len(interesting)
summary['top_extensions'] = ext_counter.most_common(25)
summary['largest_path_rows'] = min(len(size_rows), 200)
pathlib.Path(${SUMMARY_JSON@Q}).write_text(json.dumps(summary, indent=2) + '\n')
PY
printf '[%s] triage complete %s\n' "$(date -Is)" "$CID" >> "$NOTES"
echo "$TDIR"
