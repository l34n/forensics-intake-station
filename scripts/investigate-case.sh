#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR=$(cd -- "$(dirname -- "$0")" && pwd)
. "$SCRIPT_DIR/common.sh"
ensure_dirs
for cmd in jq python3; do require_cmd "$cmd"; done
usage(){ echo "usage: investigate-case.sh <case-id>" >&2; }
[[ $# -eq 1 ]] || { usage; exit 1; }
CID="$1"
MANIFEST="$ROOT_DIR/incoming/$CID/manifest.json"
[[ -f "$MANIFEST" ]] || { echo "missing manifest: $MANIFEST" >&2; exit 1; }
STATUS=$(jq -r '.status // empty' "$MANIFEST")
if [[ "$STATUS" != "image_complete" ]]; then
  echo "case not ready for investigation: status=$STATUS" >&2
  exit 1
fi
$SCRIPT_DIR/triage-image.sh "$CID" >/dev/null
TDIR="$ROOT_DIR/reports/$CID/triage"
SUMMARY_JSON="$TDIR/summary.json"
OUT_CSV="$TDIR/path-hits.csv"
TYPE_CSV="$TDIR/type-summary.csv"
CANDIDATES_MD="$TDIR/recovery-candidates.md"
python3 - <<PY
import csv, json, pathlib, re, collections
cid = ${CID@Q}
tdir = pathlib.Path(${TDIR@Q})
summary = json.loads(pathlib.Path(${SUMMARY_JSON@Q}).read_text())
rows = []
type_counts = collections.Counter()
cat_counts = collections.Counter()
cat_examples = collections.defaultdict(list)
def category_for(path, ext):
    p = path.lower()
    ext = ext.lower()
    if ext in {'doc','docx','xls','xlsx','ppt','pptx','pdf','txt','rtf','odt','ods','odp','csv','md'}:
        return 'documents'
    if ext in {'jpg','jpeg','png','gif','bmp','tif','tiff','heic','webp','raw','nef','cr2','cr3','dng','arw','psd'}:
        return 'photos'
    if ext in {'mp4','mov','avi','mkv','wmv','mts','m2ts','m4v','3gp'}:
        return 'video'
    if ext in {'mp3','wav','flac','m4a','aac','ogg','wma'}:
        return 'audio'
    if ext in {'zip','7z','rar','tar','gz','tgz','bz2','xz','iso'}:
        return 'archives'
    if ext in {'pst','ost','mbox','eml','msg'}:
        return 'email'
    if ext in {'sqlite','db','mdb','accdb','sql','qbw','qbb','qbm'}:
        return 'databases'
    if ext in {'py','js','ts','java','c','cc','cpp','h','hpp','go','rs','sh','ps1','bat','psm1','yaml','yml','json','toml','ini'}:
        return 'code'
    if ext in {'vmdk','vdi','vhd','vhdx','qcow2','ova','ovf'}:
        return 'vm_disks'
    if ext in {'kdbx'} or 'wallet.dat' in p:
        return 'credentials_crypto'
    if any(tok in p for tok in ['/users/','/documents and settings/','/home/','/desktop','/downloads','/documents','/pictures','/photos','/videos']):
        return 'user_data'
    if any(tok in p for tok in ['/windows/system32','/program files/','/programdata/']):
        return 'system'
    return 'other'
for p in sorted((tdir / 'filesystems').glob('fs*/recursive-fls.txt')):
    fsdir = p.parent
    part = json.loads((fsdir / 'partition.json').read_text())
    fs_name = fsdir.name
    for line in p.read_text(errors='replace').splitlines():
        if ':\t' not in line:
            continue
        if line.startswith(('Classified','Error','Cannot','Invalid')):
            continue
        m = re.match(r'^(?P<entry>\S+)(?:\s+\*)?\s+(?P<inode>[0-9\-]+):\t(?P<path>.+)$', line)
        if not m:
            continue
        entry = m.group('entry')
        inode = m.group('inode')
        path = m.group('path').strip()
        if not path or path.endswith('/'):
            continue
        ext = path.rsplit('.',1)[1].lower() if '.' in path.rsplit('/',1)[-1] else ''
        cat = category_for(path, ext)
        type_counts[ext or '(none)'] += 1
        cat_counts[cat] += 1
        row = {
            'filesystem': fs_name,
            'start_sector': part.get('start_sector', 0),
            'inode': inode,
            'entry_type': entry,
            'path': path,
            'extension': ext,
            'category': cat,
        }
        rows.append(row)
        if len(cat_examples[cat]) < 12:
            cat_examples[cat].append(path)
with open(${OUT_CSV@Q}, 'w', newline='') as f:
    w = csv.DictWriter(f, fieldnames=['filesystem','start_sector','inode','entry_type','path','extension','category'])
    w.writeheader(); w.writerows(rows)
with open(${TYPE_CSV@Q}, 'w', newline='') as f:
    w = csv.writer(f)
    w.writerow(['category','count'])
    for cat,count in cat_counts.most_common():
        w.writerow([cat,count])
    w.writerow([])
    w.writerow(['extension','count'])
    for ext,count in type_counts.most_common(200):
        w.writerow([ext,count])
lines = [f'# Recovery candidates for {cid}','']
lines.append(f'- Triage status: {summary.get("triage_status")}')
lines.append(f'- Total parsed file-like paths: {len(rows)}')
lines.append('')
if summary.get('triage_status') != 'complete':
    lines.append('This image did not expose a readable filesystem map to Sleuth Kit. Investigate as encrypted/opaque/special-container before attempting selective export.')
else:
    lines.append('## Category counts')
    for cat,count in cat_counts.most_common():
        lines.append(f'- {cat}: {count}')
    lines.append('')
    for cat,count in cat_counts.most_common(10):
        lines.append(f'## {cat} ({count})')
        for ex in cat_examples.get(cat, [])[:8]:
            lines.append(f'- {ex}')
        lines.append('')
pathlib.Path(${CANDIDATES_MD@Q}).write_text('\n'.join(lines) + '\n')
PY
printf '%s\n' "$TDIR"
