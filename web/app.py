#!/usr/bin/env python3
import json
import os
import pathlib
import subprocess
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent


def default_helper(name: str) -> str:
    repo_candidate = SCRIPT_DIR.parent / 'scripts' / name
    live_candidate = SCRIPT_DIR.parent / 'bin' / name
    if repo_candidate.exists():
        return str(repo_candidate)
    if live_candidate.exists():
        return str(live_candidate)
    return str(repo_candidate)


STATUS_JSON = pathlib.Path(os.environ.get('FORENSICS_STATUS_JSON', default_helper('status-json.sh')))
QUEUE_RUNNER = pathlib.Path(os.environ.get('FORENSICS_QUEUE_RUNNER', default_helper('forensics-queue-runner.sh')))
BIND = os.environ.get('FORENSICS_STATUS_BIND', '0.0.0.0')
PORT = int(os.environ.get('FORENSICS_STATUS_PORT', '8088'))
INDEX_HTML = r'''<!doctype html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>pv1 forensic status</title>
<style>
body { font-family: system-ui, sans-serif; background:#0b1020; color:#e5e7eb; margin:0; padding:20px; }
.container { max-width: 1800px; margin: 0 auto; }
.grid { display:grid; grid-template-columns: repeat(12, minmax(0,1fr)); gap:16px; align-items:start; }
.card { background:#121934; border:1px solid #24304f; border-radius:12px; padding:16px; box-shadow:0 2px 16px rgba(0,0,0,.25); }
.hero { display:grid; grid-template-columns: repeat(8, minmax(0,1fr)); gap:12px; margin:18px 0; }
.pill { background:#121934; border:1px solid #24304f; border-radius:12px; padding:12px; min-width:0; }
h1,h2 { margin:.2em 0 .5em; }
.mono { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; white-space: pre-wrap; word-break: break-word; }
.nowrap { white-space: nowrap; }
.scrollx { overflow-x: auto; white-space: nowrap; display:block; max-width:100%; padding-bottom:2px; }
.kv { display:grid; grid-template-columns: 150px minmax(0,1fr); gap:6px 12px; align-items:start; }
.ok { color:#86efac; }
.warn { color:#fbbf24; }
.bad { color:#fca5a5; }
.small { opacity:.85; font-size:.92rem; }
ul { margin:.4em 0 0 1.1em; }
table { width:100%; border-collapse: collapse; font-size:.92rem; }
th, td { text-align:left; padding:6px 8px; border-bottom:1px solid #24304f; vertical-align:top; }
canvas { width:100%; height:120px; background:#0d1428; border-radius:8px; border:1px solid #24304f; }
.card.span-3 { grid-column: span 3; }
.card.span-4 { grid-column: span 4; }
.card.span-5 { grid-column: span 5; }
.card.span-6 { grid-column: span 6; }
.card.span-7 { grid-column: span 7; }
.card.span-8 { grid-column: span 8; }
.card.span-12 { grid-column: span 12; }
@media (max-width: 1400px) { .grid { grid-template-columns: repeat(6, minmax(0,1fr)); } .hero { grid-template-columns: repeat(4, minmax(0,1fr)); } .card[class*=span-] { grid-column: span 6; } }
@media (max-width: 900px) { .grid { grid-template-columns: 1fr; } .hero { grid-template-columns: repeat(2, minmax(0,1fr)); } .topstats { grid-template-columns: repeat(2, minmax(0,1fr)); } .card[class*=span-] { grid-column: span 1; } .kv { grid-template-columns: 1fr; } .controls { justify-content:flex-start; flex-wrap:wrap; } }
.badge { display:inline-block; padding:2px 8px; border-radius:999px; font-size:.82rem; font-weight:600; }
.badge.ok { background:#12311d; color:#86efac; }
.badge.warn { background:#3a2d0b; color:#fbbf24; }
.badge.bad { background:#3a1212; color:#fca5a5; }
.badge.dim { background:#1e293b; color:#cbd5e1; }
.checklist div { margin:4px 0; }
.topbar { position: sticky; top: 0; z-index: 20; background: rgba(11,16,32,.95); backdrop-filter: blur(8px); border:1px solid #24304f; border-radius:12px; padding:12px 14px; margin: 14px 0 18px; }
.topstats { display:grid; grid-template-columns: repeat(12, minmax(0,1fr)); gap:10px; }
.topstat { background:#121934; border:1px solid #24304f; border-radius:10px; padding:10px; min-width:0; }
.controls { display:flex; justify-content:flex-end; gap:10px; margin:8px 0 0; align-items:center; }
.toggle { cursor:pointer; background:#121934; color:#e5e7eb; border:1px solid #24304f; border-radius:999px; padding:8px 12px; }
.actionbtn { cursor:pointer; background:#1d4ed8; color:#eff6ff; border:1px solid #60a5fa; border-radius:10px; padding:8px 12px; font-weight:600; }
.actionbtn.secondary { background:#16213d; color:#dbeafe; border-color:#24304f; }
.actionbtn:disabled { cursor:not-allowed; opacity:.45; }
.operator .detail-card { display:none; }
.operator .focus-card { grid-column: span 6; }
.operator .tail-card { grid-column: span 12; }
.operator .history-card, .operator .queue-card, .operator .candidates-card { grid-column: span 4; }
.tailbox { max-height: 420px; overflow: auto; background:#0d1428; border:1px solid #24304f; border-radius:8px; padding:10px; }
.notice { margin-top:8px; min-height:1.2em; }
.notice.ok { color:#86efac; }
.notice.warn { color:#fbbf24; }
.notice.bad { color:#fca5a5; }
</style>
</head>
<body>
<div class="container">
<h1>pv1 forensic status</h1>
<div class="small">Live updates via server-sent events. No manual refresh needed, fancy pants.</div>
<div id="status" class="small warn">Connecting…</div>
<div class="topbar">
  <div id="topstats" class="topstats"></div>
  <div class="controls">
    <button id="runQueueBtn" class="actionbtn">Start next queued job</button>
    <button id="refreshBtn" class="actionbtn secondary">Refresh now</button>
    <button id="operatorToggle" class="toggle">Operator mode: off</button>
  </div>
  <div id="actionStatus" class="small notice"></div>
</div>
<div id="hero" class="hero"></div>
<div class="grid">
  <div class="card span-6 focus-card"><h2>Swap readiness</h2><div id="swapReadiness"></div></div>
  <div class="card span-3 detail-card"><h2>Host</h2><div id="host" class="kv"></div></div>
  <div class="card span-3 detail-card"><h2>Storage</h2><div id="storage" class="kv"></div></div>
  <div class="card span-6 focus-card"><h2>Active case</h2><div id="case" class="kv"></div></div>
  <div class="card span-6 focus-card"><h2>Artifacts</h2><div id="artifacts" class="kv"></div></div>
  <div class="card span-6 focus-card"><h2>Throughput</h2><canvas id="chart" width="600" height="120"></canvas><div id="throughput" class="kv" style="margin-top:10px"></div></div>
  <div class="card span-6 focus-card"><h2>Completion panel</h2><div id="completion"></div></div>
  <div class="card span-4 queue-card"><h2>Queue</h2><div id="queue"></div></div>
  <div class="card span-4 candidates-card"><h2>Candidate drives</h2><div id="candidates"></div></div>
  <div class="card span-4 history-card"><h2>Recent cases</h2><div id="history"></div></div>
  <div class="card span-12 tail-card"><h2>ddrescue tail</h2><div id="tail" class="mono tailbox"></div></div>
</div>
<script>
const samples=[];
let operatorMode=false;
let latestData=null;
let actionInFlight=false;
function setOperatorMode(on){ operatorMode=!!on; document.body.classList.toggle('operator', operatorMode); const b=document.getElementById('operatorToggle'); if(b) b.textContent = `Operator mode: ${operatorMode ? 'on' : 'off'}`; }
function esc(v){ return (v===null || v===undefined || v==='') ? '—' : String(v); }
function fmtBytes(n){ if(n===null || n===undefined || n==='null') return '—'; n=Number(n); if(!isFinite(n)) return '—'; const u=['B','KB','MB','GB','TB','PB']; let i=0; while(n>=1024 && i<u.length-1){n/=1024;i++;} return `${n.toFixed(i?2:0)} ${u[i]}`; }
function kv(el, rows){ el.innerHTML = rows.map(([k,v]) => `<div class="small">${k}</div><div>${v}</div>`).join(''); }
function clsForStatus(status){ status=(status||'').toLowerCase(); if(status.includes('complete') || status.includes('pass') || status==='true' || status==='ready') return 'ok'; if(status.includes('error')||status.includes('fail')||status.includes('bad')||status==='false') return 'bad'; return 'warn'; }
function badge(v){ const c=clsForStatus(v); return `<span class="badge ${c}">${esc(v)}</span>`; }
function yesno(v){ return badge(v ? 'ready' : 'pending'); }
function triageBadge(t){ if(!t || !t.triage_status) return '<span class="badge dim">none</span>'; if(t.triage_status === 'complete') return '<span class="badge ok">readable</span>'; if(t.triage_status === 'no-readable-filesystem') return '<span class="badge warn">opaque</span>'; return `<span class="badge dim">${esc(t.triage_status)}</span>`; }
function reconBadge(r){ if(!r || !r.recon_status) return '<span class="badge dim">none</span>'; if(r.recon_status === 'identified-signature') return '<span class="badge ok">signature</span>'; if(r.recon_status === 'unknown-opaque') return '<span class="badge warn">unknown</span>'; return `<span class="badge dim">${esc(r.recon_status)}</span>`; }
function signatureText(r){ if(!r || !r.signature_hits || !r.signature_hits.length) return '—'; return r.signature_hits.map(x => typeof x === 'string' ? x : x.name).join(', '); }
function addSample(data){ const now = Date.now()/1000; const size = Number(data.image_size_bytes || 0); if(!size) return; samples.push({t:now, size}); while(samples.length > 180) samples.shift(); }
function drawChart(){ const c=document.getElementById('chart'); const ctx=c.getContext('2d'); ctx.clearRect(0,0,c.width,c.height); ctx.fillStyle='#0d1428'; ctx.fillRect(0,0,c.width,c.height); if(samples.length < 2){ ctx.fillStyle='#8ca3c7'; ctx.fillText('Waiting for enough samples…', 12, 24); return; } const minT=samples[0].t, maxT=samples[samples.length-1].t; const minS=Math.min(...samples.map(s=>s.size)), maxS=Math.max(...samples.map(s=>s.size)); const spanT=Math.max(maxT-minT,1), spanS=Math.max(maxS-minS,1); ctx.strokeStyle='#2c3e66'; ctx.lineWidth=1; for(let i=1;i<4;i++){ const y=(c.height/4)*i; ctx.beginPath(); ctx.moveTo(0,y); ctx.lineTo(c.width,y); ctx.stroke(); } ctx.strokeStyle='#7dd3fc'; ctx.lineWidth=2; ctx.beginPath(); samples.forEach((s,i)=>{ const x=((s.t-minT)/spanT)*(c.width-20)+10; const y=c.height-10-(((s.size-minS)/spanS)*(c.height-20)); if(i===0) ctx.moveTo(x,y); else ctx.lineTo(x,y); }); ctx.stroke(); const latestRate = computeRate(); ctx.fillStyle='#cbd5e1'; ctx.fillText(`Δ ${fmtBytes(maxS-minS)} over ${Math.round(spanT)}s`, 12, 16); if(latestRate) ctx.fillText(`~${fmtBytes(latestRate)}/s`, c.width-150, 16); }
function computeRate(){ if(samples.length < 2) return null; const a=samples[0], b=samples[samples.length-1]; const dt=b.t-a.t; if(dt <= 0) return null; return (b.size-a.size)/dt; }
function renderTopStats(data){ const m=data.manifest||{}; const d=data.ddrescue_summary||{}; const t=data.triage||{}; const r=data.recon||{}; const qf=data.queue_forecast||{}; const next=(qf.entries||[])[0]||{}; const swap=data.swap_ready||{}; const stats=[['Current case', `<span class="mono nowrap">${esc(data.case_id)}</span>`],['Bay', esc(m.bay)],['Status', badge(m.status)],['Current rate', esc(d.current_rate)],['Rescued', esc(d.rescued)],['Read errors', esc(d.read_errors)],['Queue', esc(data.queue_depth)],['Swap', swap.ready ? '<span class="badge ok">ready</span>' : '<span class="badge warn">hold</span>'],['Active ETA', esc(qf.active_remaining)],['Next queued ETA', esc(next.estimated_run)],['Pipeline ETA', esc(qf.pipeline_remaining)],['Triage', triageBadge(t)],['Recon', reconBadge(r)]]; document.getElementById('topstats').innerHTML = stats.map(([k,v]) => `<div class="topstat"><div class="small">${k}</div><div>${v}</div></div>`).join(''); }
function renderHistory(rows){ if(!rows || !rows.length){ document.getElementById('history').innerHTML='<div class="small">No case history yet.</div>'; return; } const html=['<table><thead><tr><th>Case</th><th>Status</th><th>Triage</th><th>Recon</th><th>Model / Serial</th><th>Image</th></tr></thead><tbody>']; rows.forEach(r=> html.push(`<tr><td class="mono">${esc(r.case_id)}<br><span class="small">${esc(r.bay)}</span></td><td>${badge(r.status)}</td><td>${r.triage_status === 'complete' ? '<span class=\"badge ok\">readable</span>' : (r.triage_status === 'no-readable-filesystem' ? '<span class=\"badge warn\">opaque</span>' : '<span class=\"badge dim\">—</span>')}</td><td>${r.recon_status === 'identified-signature' ? '<span class=\"badge ok\">'+esc((r.signature_hits||[]).join(', ') || 'signature')+'</span>' : (r.recon_status ? '<span class=\"badge warn\">'+esc(r.recon_status)+'</span>' : '<span class=\"badge dim\">—</span>')}</td><td>${esc(r.model)}<br><span class="small mono">${esc(r.serial)}</span></td><td>${fmtBytes(r.image_size)}</td></tr>`)); html.push('</tbody></table>'); document.getElementById('history').innerHTML=html.join(''); }
function renderCompletion(c){ if(!c){ document.getElementById('completion').innerHTML='<div class="small">No completion info yet.</div>'; return; } document.getElementById('completion').innerHTML = `
  <div class="checklist">
    <div>Image complete: ${yesno(c.image_complete)}</div>
    <div>Hashes ready: ${yesno(c.hashes_ready)}</div>
    <div>SMART before: ${yesno(c.smart_before_ready)}</div>
    <div>SMART after: ${yesno(c.smart_after_ready)}</div>
    <div>Map ready: ${yesno(c.map_ready)}</div>
    <div>Log ready: ${yesno(c.log_ready)}</div>
    <div>Completed snapshot: ${yesno(c.completed_snapshot_ready)}</div>
  </div>
  <div class="kv" style="margin-top:10px">
    <div class="small">Image mtime</div><div>${esc(c.image_mtime)}</div>
    <div class="small">Log mtime</div><div>${esc(c.log_mtime)}</div>
    <div class="small">SHA256 path</div><div><span class="mono scrollx">${esc(c.sha256_path)}</span></div>
    <div class="small">BLAKE3 path</div><div><span class="mono scrollx">${esc(c.b3_path)}</span></div>
    <div class="small">Resume command</div><div><span class="mono scrollx">${esc(c.resume_command)}</span></div>
  </div>`; }
function renderSwapReadiness(data){ const swap=data.swap_ready||{}; const checklist=swap.checks||{}; const dock=(swap.detected_candidate_bays||[]).length ? (swap.detected_candidate_bays||[]).map(d => `${esc(d.bay)}: ${esc(d.serial || d.name || d.device)}`).join('<br>') : '—'; document.getElementById('swapReadiness').innerHTML = `
  <div style="margin-bottom:10px">Overall: ${swap.ready ? '<span class="badge ok">safe to swap drives</span>' : '<span class="badge warn">not ready to swap</span>'}</div>
  <div class="small" style="margin-bottom:10px">${esc(swap.summary)}</div>
  <div class="checklist">
    <div>No active imaging unit: ${yesno(checklist.no_active_unit)}</div>
    <div>Queue empty: ${yesno(checklist.queue_empty)}</div>
    <div>Current case complete: ${yesno(checklist.current_case_complete)}</div>
    <div>Post-image artifacts complete: ${yesno(checklist.current_case_artifacts_complete)}</div>
  </div>
  <div class="kv" style="margin-top:10px">
    <div class="small">Ready reason</div><div>${esc(swap.reason)}</div>
    <div class="small">Detected dock bays</div><div>${dock}</div>
    <div class="small">Next queued case</div><div><span class="mono nowrap">${esc(swap.next_queued_case)}</span></div>
  </div>`;
}
function renderQueue(data){ const rows=data.queue_entries||[]; const swap=data.swap_ready||{}; if(!rows.length){ document.getElementById('queue').innerHTML='<div class="small">Queue empty.</div>'; return; } const html=['<table><thead><tr><th>Case</th><th>Device</th><th>Queued</th><th>Status</th></tr></thead><tbody>']; rows.forEach(r=> html.push(`<tr><td class="mono">${esc(r.case_id)}</td><td>${esc(r.device)}</td><td>${esc(r.queued_time)}</td><td>${badge(r.status)}</td></tr>`)); html.push('</tbody></table>'); if (swap.next_queue_action) { html.push(`<div class="small" style="margin-top:10px">Next action: ${esc(swap.next_queue_action)}</div>`); } document.getElementById('queue').innerHTML=html.join(''); }
function renderCandidates(rows){ if(!rows || !rows.length){ document.getElementById('candidates').innerHTML='<div class="small">No candidate drives visible.</div>'; return; } const html=['<table><thead><tr><th>Bay</th><th>Device</th><th>Model / Serial</th><th>By-id</th></tr></thead><tbody>']; rows.forEach(r=> html.push(`<tr><td>${esc(r.bay)}</td><td class="mono">/dev/${esc(r.name)}</td><td>${esc(r.model)}<br><span class="small mono">${esc(r.serial)}</span></td><td><span class="mono scrollx">${esc(r.by_id)}</span></td></tr>`)); html.push('</tbody></table>'); document.getElementById('candidates').innerHTML=html.join(''); }
function setActionStatus(text, cls='warn'){ const el=document.getElementById('actionStatus'); el.className=`small notice ${cls}`; el.textContent=text || ''; }
function updateActionButtons(data){ const btn=document.getElementById('runQueueBtn'); const swap=data.swap_ready||{}; if(!btn) return; const disabled = actionInFlight || !swap.can_run_queue_now; btn.disabled = !!disabled; btn.textContent = actionInFlight ? 'Starting queued job…' : 'Start next queued job'; if (!actionInFlight) setActionStatus(swap.can_run_queue_now ? 'Queued job can be started from here if the runner stalls again.' : (swap.next_queue_action || 'No queued job ready to start.'), swap.can_run_queue_now ? 'ok' : 'warn'); }
async function triggerRunQueue(){ if(actionInFlight) return; actionInFlight=true; updateActionButtons(latestData || {}); setActionStatus('Starting next queued job…', 'warn'); try { const r = await fetch('/api/actions/run-queue', {method:'POST'}); const data = await r.json(); if(!r.ok || !data.ok){ throw new Error(data.error || `HTTP ${r.status}`); } setActionStatus(data.message || 'Queued job started.', 'ok'); await refreshNow(); } catch(err){ setActionStatus(`Queue start failed: ${err}`, 'bad'); } finally { actionInFlight=false; updateActionButtons(latestData || {}); } }
async function refreshNow(){ try { const r=await fetch('/api/status.json'); const data=await r.json(); render(data); } catch(err){ setActionStatus(`Refresh failed: ${err}`, 'bad'); } }
function render(data){ latestData=data; document.getElementById('status').innerHTML = '<span class="ok">Connected</span> · last update ' + esc(data.time); addSample(data); drawChart(); renderTopStats(data); renderSwapReadiness(data); updateActionButtons(data); const m = data.manifest || {}; const s = data.storage || {}; const d = data.ddrescue_summary || {}; const c = data.completion || {}; document.getElementById('hero').innerHTML = [['Current case', esc(data.case_id)], ['Case status', badge(m.status)], ['Active unit', esc(data.active_unit)], ['Queue depth', esc(data.queue_depth)], ['Image size', fmtBytes(data.image_size_bytes)], ['Current rate', esc(d.current_rate)], ['Read errors', esc(d.read_errors)], ['NFS free', fmtBytes(s.avail_bytes)]].map(([k,v]) => `<div class="pill"><div class="small">${k}</div><div>${v}</div></div>`).join(''); kv(document.getElementById('host'), [['Host', esc(data.host)], ['Time', esc(data.time)], ['Root dir', esc(data.root_dir)], ['Mount source', esc(data.mount_source)], ['Active unit', esc(data.active_unit)], ['Queue depth', esc(data.queue_depth)]]); kv(document.getElementById('storage'), [['Target', esc(s.target)], ['Used', fmtBytes(s.used_bytes)], ['Free', fmtBytes(s.avail_bytes)], ['Usage', esc(s.used_percent)]]); kv(document.getElementById('case'), [['Case ID', `<span class=\"mono nowrap\">${esc(data.case_id)}</span>`], ['Bay', esc(m.bay)], ['Device', `<span class=\"mono nowrap\">${esc(m.device)}</span>`], ['By-id', `<span class=\"mono scrollx\">${esc(m.by_id)}</span>`], ['Serial', `<span class=\"mono nowrap\">${esc(m.serial)}</span>`], ['Model', esc(m.model)], ['Source size', fmtBytes(m.size_bytes)], ['Status', badge(m.status)], ['Triage', triageBadge(data.triage)], ['Recon', reconBadge(data.recon)], ['Signatures', `<span class=\"mono scrollx\">${esc(signatureText(data.recon))}</span>`], ['Intake time', esc(m.intake_time)], ['Completed', esc(m.completed_time)]]); kv(document.getElementById('artifacts'), [['Image size', fmtBytes(data.image_size_bytes)], ['Image path', `<span class=\"mono scrollx\">${esc((m||{}).image_path)}</span>`], ['Map path', `<span class=\"mono scrollx\">${esc((m||{}).map_path)}</span>`], ['Mount source', esc(data.mount_source)], ['Queue depth', esc(data.queue_depth)], ['Resume hint', `<span class=\"mono scrollx\">${esc((c||{}).resume_command)}</span>`]]); kv(document.getElementById('throughput'), [['Current rate', esc(d.current_rate)], ['Average rate', esc(d.average_rate)], ['Rescued', esc(d.rescued)], ['Pct rescued', esc(d.pct_rescued)], ['Read errors', esc(d.read_errors)], ['Remaining time', esc(d.remaining_time)], ['Run time', esc(d.run_time)]]); renderCompletion(c); renderQueue(data); renderCandidates(data.candidates||[]); renderHistory(data.case_history||[]); document.getElementById('tail').textContent = (data.ddrescue_tail||[]).join('\n') || 'No ddrescue log yet.'; }
const ev = new EventSource('/events'); ev.onmessage = (e) => { try { render(JSON.parse(e.data)); } catch(err) { document.getElementById('status').innerHTML = '<span class="bad">Parse error</span> ' + err; } }; ev.onerror = () => { document.getElementById('status').innerHTML = '<span class="warn">Disconnected</span> — retrying'; }; document.addEventListener('DOMContentLoaded', () => { const b=document.getElementById('operatorToggle'); if(b){ b.addEventListener('click', () => setOperatorMode(!operatorMode)); } const q=document.getElementById('runQueueBtn'); if(q){ q.addEventListener('click', triggerRunQueue); } const r=document.getElementById('refreshBtn'); if(r){ r.addEventListener('click', refreshNow); } setOperatorMode(false); }); fetch('/api/status.json').then(r=>r.json()).then(render).catch(()=>{});
</script>
</div>
</body>
</html>
'''

def get_status_payload() -> dict:
    cp = subprocess.run([str(STATUS_JSON)], capture_output=True, text=True, check=True)
    return json.loads(cp.stdout)

def get_status_text() -> str:
    return json.dumps(get_status_payload())

def run_queue_action() -> dict:
    cp = subprocess.run([str(QUEUE_RUNNER)], capture_output=True, text=True, check=False)
    stdout = cp.stdout.strip()
    stderr = cp.stderr.strip()
    if cp.returncode != 0:
        raise RuntimeError(stderr or stdout or f'queue runner failed with exit {cp.returncode}')
    payload = get_status_payload()
    return {
        'ok': True,
        'message': stdout or 'Queue runner executed.',
        'status': payload,
    }

class Handler(BaseHTTPRequestHandler):
    def _send(self, code=200, ctype='text/plain; charset=utf-8'):
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()

    def _send_json(self, obj, code=200):
        self._send(code, 'application/json; charset=utf-8')
        self.wfile.write(json.dumps(obj).encode())

    def log_message(self, format, *args):
        return

    def do_HEAD(self):
        if self.path in ('/', '/index.html'):
            self._send(200, 'text/html; charset=utf-8')
            return
        if self.path.startswith('/api/') or self.path == '/events':
            self._send(200, 'application/json; charset=utf-8' if self.path != '/events' else 'text/event-stream; charset=utf-8')
            return
        self._send(404)

    def do_GET(self):
        if self.path in ('/', '/index.html'):
            self._send(200, 'text/html; charset=utf-8')
            self.wfile.write(INDEX_HTML.encode())
            return
        if self.path == '/api/status.json':
            payload = get_status_text().encode()
            self._send(200, 'application/json; charset=utf-8')
            self.wfile.write(payload)
            return
        if self.path == '/events':
            self.send_response(200)
            self.send_header('Content-Type', 'text/event-stream; charset=utf-8')
            self.send_header('Cache-Control', 'no-store')
            self.send_header('Connection', 'keep-alive')
            self.end_headers()
            last = None
            try:
                while True:
                    payload = get_status_text()
                    if payload != last:
                        self.wfile.write(f'data: {payload}\n\n'.encode())
                        self.wfile.flush()
                        last = payload
                    else:
                        self.wfile.write(b': keepalive\n\n')
                        self.wfile.flush()
                    time.sleep(2)
            except (BrokenPipeError, ConnectionResetError):
                return
        self._send(404)
        self.wfile.write(b'not found\n')

    def do_POST(self):
        if self.path == '/api/actions/run-queue':
            try:
                result = run_queue_action()
                self._send_json(result, 200)
            except Exception as exc:
                self._send_json({'ok': False, 'error': str(exc)}, 500)
            return
        self._send_json({'ok': False, 'error': 'not found'}, 404)

if __name__ == '__main__':
    srv = ThreadingHTTPServer((BIND, PORT), Handler)
    srv.serve_forever()
