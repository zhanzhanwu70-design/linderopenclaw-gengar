#!/usr/bin/env bash
# Verify the 12-03 heartbeat-gengar fixes (timeout 1200s + explicit Discord delivery
# + cross-vendor model fallback) actually took effect on a real scheduled run.
# Any run newer than the 2026-12-03T02:09:42 error is a POST-FIX run.
set -u
JOB=c29eca0f-2c60-46e0-90fc-169706dcdca1
CUTOFF=1796234982885   # ts of the last pre-fix run (the 600s timeout failure)
OUT=/home/amr/.openclaw/workspace-gengar/.state/heartbeat-fix-verify.txt
mkdir -p "$(dirname "$OUT")"

openclaw automations runs "$JOB" --limit 12 2>&1 | python3 -c "
import sys, json
cutoff = $CUTOFF
raw = sys.stdin.read()
try:
    d = json.loads(raw)
except Exception:
    d = {}
runs = d.get('runs') or d.get('items') or []
if not runs:
    # fall back: the CLI nests runs under a different key
    for k, v in d.items():
        if isinstance(v, list) and v and isinstance(v[0], dict) and 'runId' in v[0]:
            runs = v
            break

post = [r for r in runs if (r.get('ts') or 0) > cutoff]
post.sort(key=lambda r: r.get('ts') or 0, reverse=True)
print('=== heartbeat-gengar post-fix check @ %s ===' % __import__('datetime').datetime.now().strftime('%Y-%m-%d %H:%M:%S'))
if not post:
    print('VERDICT: NO POST-FIX RUN YET (last run is still the pre-fix 600s timeout failure)')
    print('  -> the heartbeat cannot execute while the gengar agent is busy; it fires once the agent goes idle.')
    sys.exit(0)
r = post[0]
dur = r.get('durationMs') or 0
dl  = r.get('deliveryStatus')
print('POST-FIX RUN  ts=%s status=%s duration=%ss delivered=%s deliveryStatus=%s'
      % (r.get('tsIso'), r.get('status'), round(dur/1000), r.get('delivered'), dl))
err = r.get('error')
if err:
    print('  error: %s' % str(err)[:220])
d = r.get('delivery') or {}
res = d.get('resolved') or {}
if res.get('to'):
    print('  delivery target: %s %s (account %s)' % (res.get('channel'), res.get('to'), res.get('accountId')))
if res.get('error'):
    print('  delivery error: %s' % str(res.get('error'))[:220])
supp = r.get('deliverySuppressionReason')
# Benign silent case: the run produced no final text (NO_REPLY), so OpenClaw
# suppressed the announce. The target itself resolved fine (resolved.ok=True),
# so nothing was lost - this is NOT a delivery failure.
benign = (dl == 'not-delivered' and supp == 'silent' and bool(res.get('ok')))
if benign:
    print('  delivery suppressed as silent (run returned no final text) - target resolved ok, nothing to send')
ok = r.get('status') == 'ok' and dur < 1200000 and (dl == 'delivered' or benign)
print('VERDICT: %s' % ('PASS - timeout 1200s respected, run completed, delivery path healthy'
                        if ok else
                        'FAIL - status=%s duration=%ss delivery=%s (need status=ok, dur<1200s, delivery=delivered or benign silent suppression)'
                        % (r.get('status'), round(dur/1000), dl)))
" > "$OUT" 2>&1
cat "$OUT"
