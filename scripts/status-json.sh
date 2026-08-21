#!/usr/bin/env python3
import datetime as dt
import json
import os
import pathlib
import re
import shlex
import socket
import subprocess

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
CONFIG_FILE = pathlib.Path(os.environ.get('FORENSICS_CONFIG', '/etc/forensics/config.yaml'))

def read_config_value(key: str, default: str | None = None) -> str | None:
    try:
        for line in CONFIG_FILE.read_text().splitlines():
            if line.startswith(f'{key}:'):
                return line.split(':', 1)[1].strip()
    except FileNotFoundError:
        return default
    return default

ROOT_DIR = pathlib.Path(os.environ.get('ROOT_DIR') or read_config_value('root_dir', '/mnt/pve/forensics-share/forensics')).resolve()
RUNTIME_BASE = pathlib.Path(os.environ.get('FORENSICS_RUNTIME_BASE', '/var/lib/forensics'))
STATE_DIR = pathlib.Path(os.environ.get('FORENSICS_STATE_DIR', str(RUNTIME_BASE / 'state')))
QUEUE_DIR = pathlib.Path(os.environ.get('FORENSICS_QUEUE_DIR', str(RUNTIME_BASE / 'queue')))
COMMON_SH = SCRIPT_DIR / 'common.sh'
START_IMAGE_SH = SCRIPT_DIR / 'start-image.sh'

def run(*args):
    return subprocess.run(args, capture_output=True, text=True, check=False)

def run_shell(script: str):
    return run('bash', '-lc', script)

def common_cmd(func: str, dev: str) -> str:
    return f'. {shlex.quote(str(COMMON_SH))}; {func} {shlex.quote(dev)}'

def last_case_id():
    p = STATE_DIR / 'last_case_id'
    return p.read_text().strip() if p.exists() else None

def active_unit():
    p = STATE_DIR / 'current_unit_name'
    if p.exists() and p.read_text().strip():
        return p.read_text().strip() + '.service'
    cp = run('systemctl', 'list-units', '--type=service', '--state=activating,running', '--plain', '--no-legend', 'forensics-image-*.service')
    for line in cp.stdout.splitlines():
        if line.strip():
            return line.split()[0]
    return None

def queue_entries():
    rows=[]
    for p in sorted(QUEUE_DIR.glob('*.json')):
        try:
            data=json.loads(p.read_text())
            data['queue_file']=p.name
            rows.append(data)
        except Exception:
            rows.append({'queue_file': p.name, 'status': 'unreadable'})
    return rows

def mount_source():
    cp = run('findmnt', '-T', str(ROOT_DIR), '-n', '-o', 'SOURCE')
    return cp.stdout.strip() if cp.returncode == 0 else None

def storage_info():
    cp = run('df', '-B1', '--output=size,used,avail,pcent,target', str(ROOT_DIR))
    if cp.returncode != 0:
        return None
    lines = cp.stdout.strip().splitlines()
    if len(lines) < 2:
        return None
    size, used, avail, pcent, target = lines[1].split(None, 4)
    return {'size_bytes': int(size), 'used_bytes': int(used), 'avail_bytes': int(avail), 'used_percent': pcent, 'target': target}

def candidates():
    cp = run('lsblk', '-dn', '-P', '-o', 'NAME,TYPE,TRAN,HOTPLUG,SERIAL,MODEL,PATH')
    rows=[]
    for line in cp.stdout.splitlines():
        item = dict(re.findall(r'(\w+)="([^"]*)"', line))
        name = item.get('NAME', '')
        if name.startswith(('nvme0n1','nvme1n1','nvme2n1','zd','dm-','loop','md')):
            continue
        dev = '/dev/' + name
        bay = run_shell(common_cmd('device_bay', dev)).stdout.strip()
        by_id = run_shell(common_cmd('device_by_id', dev)).stdout.strip()
        id_path = run_shell(common_cmd('device_id_path', dev)).stdout.strip()
        rows.append({'name': name, 'type': item.get('TYPE'), 'tran': item.get('TRAN'), 'hotplug': item.get('HOTPLUG'), 'serial': item.get('SERIAL'), 'model': item.get('MODEL'), 'path': item.get('PATH'), 'bay': bay or None, 'by_id': by_id or None, 'id_path': id_path or None})
    return rows

def triage_summary(cid):
    if not cid:
        return None
    p = ROOT_DIR / 'reports' / cid / 'triage' / 'summary.json'
    if not p.exists():
        return None
    try:
        return json.loads(p.read_text())
    except Exception:
        return None

def recon_summary(cid):
    if not cid:
        return None
    p = ROOT_DIR / 'reports' / cid / 'recon' / 'summary.json'
    if not p.exists():
        return None
    try:
        return json.loads(p.read_text())
    except Exception:
        return None

def case_history():
    rows=[]
    incoming = ROOT_DIR / 'incoming'
    for manifest in sorted(incoming.glob('*/manifest.json'), key=lambda p: p.stat().st_mtime, reverse=True)[:10]:
        try:
            data=json.loads(manifest.read_text())
            row = {k: data.get(k) for k in ('case_id','device','by_id','id_path','bay','serial','model','status','intake_time','completed_time','image_size')}
            ts = triage_summary(data.get('case_id'))
            rs = recon_summary(data.get('case_id'))
            row['triage_status'] = ts.get('triage_status') if ts else None
            row['recon_status'] = rs.get('recon_status') if rs else None
            row['signature_hits'] = [m.get('name') for m in (rs.get('signature_hits') or [])] if rs else []
            rows.append(row)
        except Exception:
            pass
    return rows

def manifest_for(cid):
    if not cid:
        return None
    p = ROOT_DIR / 'incoming' / cid / 'manifest.json'
    if not p.exists():
        return None
    return json.loads(p.read_text())

def img_path(cid): return ROOT_DIR / 'images' / cid / 'disk.img'
def map_path(cid): return ROOT_DIR / 'maps' / cid / 'disk.map'
def log_path(cid): return ROOT_DIR / 'logs' / cid / 'ddrescue.log'
def report_dir(cid): return ROOT_DIR / 'reports' / cid

def image_size(cid):
    p = img_path(cid)
    return p.stat().st_size if cid and p.exists() else None

def map_info(cid):
    p = map_path(cid)
    if not cid or not p.exists(): return None
    return run('ddrescuelog', '-t', str(p)).stdout.strip() or None

def ddrescue_tail(cid):
    p = log_path(cid)
    if not cid or not p.exists(): return []
    return p.read_text(errors='replace').splitlines()[-20:]

def parse_size_rate(text):
    if not text:
        return None
    m = re.match(r'^(\d+(?:\.\d+)?)\s*([KMGTP]?B)/s$', text.strip(), re.I)
    if not m:
        return None
    n = float(m.group(1))
    unit = m.group(2).upper()
    scale = {'B':1,'KB':1000,'MB':1000**2,'GB':1000**3,'TB':1000**4,'PB':1000**5}
    return int(n * scale[unit])

def parse_duration_text(text):
    if not text:
        return None
    total = 0
    for n,u in re.findall(r'(\d+)\s*([dhms])', text.lower()):
        n = int(n)
        total += n * {'d':86400,'h':3600,'m':60,'s':1}[u]
    return total or None

def human_duration(secs):
    if secs is None:
        return None
    secs = int(max(secs,0))
    parts = []
    for unit, div in [('d',86400),('h',3600),('m',60),('s',1)]:
        if secs >= div or (unit == 's' and not parts):
            v, secs = divmod(secs, div)
            if v:
                parts.append(f'{v}{unit}')
        if len(parts) == 2:
            break
    return ' '.join(parts)

def queue_forecast(active_cid, active_manifest, queue_rows):
    active = ddrescue_summary(active_cid) if active_cid else None
    active_eta_sec = parse_duration_text((active or {}).get('remaining_time'))
    active_rate_bps = parse_size_rate((active or {}).get('average_rate')) or parse_size_rate((active or {}).get('current_rate'))
    forecasts = []
    running_total = active_eta_sec or 0
    for row in queue_rows:
        cid = row.get('case_id')
        man = manifest_for(cid) if cid else None
        size_bytes = (man or {}).get('size_bytes')
        est_seconds = int(size_bytes / active_rate_bps) if (size_bytes and active_rate_bps) else None
        forecasts.append({
            'case_id': cid,
            'device': row.get('device'),
            'size_bytes': size_bytes,
            'estimated_run_seconds': est_seconds,
            'estimated_run': human_duration(est_seconds),
            'estimated_start_after_seconds': running_total if (active_eta_sec is not None) else None,
            'estimated_start_after': human_duration(running_total) if (active_eta_sec is not None) else None,
            'estimated_finish_after_seconds': (running_total + est_seconds) if (active_eta_sec is not None and est_seconds is not None) else None,
            'estimated_finish_after': human_duration(running_total + est_seconds) if (active_eta_sec is not None and est_seconds is not None) else None,
        })
        if est_seconds is not None:
            running_total += est_seconds
    return {
        'active_remaining_seconds': active_eta_sec,
        'active_remaining': human_duration(active_eta_sec),
        'active_rate_bps': active_rate_bps,
        'pipeline_remaining_seconds': running_total if (active_eta_sec is not None and forecasts) else active_eta_sec,
        'pipeline_remaining': human_duration(running_total if (active_eta_sec is not None and forecasts) else active_eta_sec),
        'entries': forecasts,
    }

def ddrescue_summary(cid):
    p = log_path(cid)
    if not cid or not p.exists(): return None
    text = p.read_text(errors='replace').replace('\r','\n')
    lines = [l.strip() for l in text.splitlines() if l.strip()]
    summary = {'current_rate':None,'average_rate':None,'rescued':None,'pct_rescued':None,'read_errors':None,'remaining_time':None,'run_time':None}
    pats = {
        'current_rate': r'current rate:\s+([^,]+)',
        'average_rate': r'average rate:\s+([^,]+)',
        'rescued': r'^rescued:\s+([^,]+)',
        'pct_rescued': r'pct rescued:\s+([^,]+)',
        'read_errors': r'read errors:\s+([^,]+)',
        'remaining_time': r'remaining time:\s+(.+)$',
        'run_time': r'run time:\s+([^,]+)',
    }
    for line in reversed(lines[-100:]):
        for k, pat in pats.items():
            if summary[k] is None:
                m = re.search(pat, line)
                if m:
                    summary[k] = m.group(1).strip()
        if all(v is not None for v in summary.values()):
            break
    return summary

def completion_info(cid, manifest):
    if not cid: return None
    img = img_path(cid); mapf = map_path(cid); log = log_path(cid); rpt = report_dir(cid)
    sha = rpt / 'disk.img.sha256'; b3 = rpt / 'disk.img.b3'; sb = rpt / 'smart-before.txt'; sa = rpt / 'smart-after.txt'; complete_dir = ROOT_DIR / 'completed' / cid
    image_complete = bool(manifest and manifest.get('status') == 'image_complete')
    return {
        'image_complete': image_complete,
        'hashes_ready': sha.exists() and b3.exists(),
        'smart_before_ready': sb.exists(),
        'smart_after_ready': sa.exists(),
        'map_ready': mapf.exists(),
        'log_ready': log.exists(),
        'completed_snapshot_ready': complete_dir.exists(),
        'image_mtime': dt.datetime.fromtimestamp(img.stat().st_mtime).astimezone().isoformat() if img.exists() else None,
        'log_mtime': dt.datetime.fromtimestamp(log.stat().st_mtime).astimezone().isoformat() if log.exists() else None,
        'sha256_path': str(sha) if sha.exists() else None,
        'b3_path': str(b3) if b3.exists() else None,
        'smart_before_path': str(sb) if sb.exists() else None,
        'smart_after_path': str(sa) if sa.exists() else None,
        'resume_command': f'{START_IMAGE_SH} {manifest.get("device") if manifest else "/dev/sdX"} {cid}',
    }


def swap_ready_info(active_unit_name, queue_rows, manifest, completion, candidate_rows):
    checks = {
        'no_active_unit': not bool(active_unit_name),
        'queue_empty': len(queue_rows) == 0,
        'current_case_complete': bool(manifest and manifest.get('status') == 'image_complete'),
        'current_case_artifacts_complete': bool(completion and all([
            completion.get('image_complete'),
            completion.get('hashes_ready'),
            completion.get('smart_before_ready'),
            completion.get('smart_after_ready'),
            completion.get('map_ready'),
            completion.get('log_ready'),
            completion.get('completed_snapshot_ready'),
        ])),
    }
    ready = all(checks.values())
    next_case = queue_rows[0].get('case_id') if queue_rows else None
    if ready:
        summary = 'Acquisition pipeline is idle and the current case is fully buttoned up. Safe to swap drives.'
        reason = 'no_active_unit + queue_empty + complete artifacts'
    elif active_unit_name:
        summary = 'Hold the drives where they are. Imaging is still active.'
        reason = f'active imaging unit: {active_unit_name}'
    elif queue_rows:
        summary = 'Do not swap yet. There is still queued work waiting to start.'
        reason = f'queued case waiting: {next_case}'
    elif not checks['current_case_complete']:
        summary = 'Do not swap yet. The current case is not marked image_complete.'
        reason = 'current case incomplete'
    else:
        summary = 'Do not swap yet. Post-image artifacts are not all present.'
        reason = 'completion artifacts still missing'
    return {
        'ready': ready,
        'summary': summary,
        'reason': reason,
        'checks': checks,
        'next_queued_case': next_case,
        'detected_candidate_bays': [
            {
                'bay': row.get('bay'),
                'serial': row.get('serial'),
                'model': row.get('model'),
                'name': row.get('name'),
                'device': f"/dev/{row.get('name')}" if row.get('name') else None,
            }
            for row in candidate_rows
        ],
        'can_run_queue_now': (not active_unit_name) and bool(queue_rows),
        'next_queue_action': 'Start next queued job now' if ((not active_unit_name) and bool(queue_rows)) else ('Wait for active imaging to finish' if active_unit_name else 'No queued job pending'),
    }

cid = last_case_id()
manifest = manifest_for(cid)
queue = queue_entries()
active = active_unit()
candidate_rows = candidates()
completion = completion_info(cid, manifest)
payload = {
    'host': socket.gethostname(),
    'time': dt.datetime.now().astimezone().isoformat(),
    'root_dir': str(ROOT_DIR),
    'mount_source': mount_source(),
    'active_unit': active,
    'queue_depth': len(queue),
    'queue_entries': queue,
    'storage': storage_info(),
    'case_id': cid,
    'manifest': manifest,
    'image_size_bytes': image_size(cid),
    'map_info': map_info(cid),
    'ddrescue_tail': ddrescue_tail(cid),
    'ddrescue_summary': ddrescue_summary(cid),
    'completion': completion,
    'triage': triage_summary(cid),
    'recon': recon_summary(cid),
    'queue_forecast': queue_forecast(cid, manifest, queue),
    'candidates': candidate_rows,
    'swap_ready': swap_ready_info(active, queue, manifest, completion, candidate_rows),
    'case_history': case_history(),
}
print(json.dumps(payload))
