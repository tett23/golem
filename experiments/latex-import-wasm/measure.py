"""measure.py HOST WASM CASES WORK [--expected DIR] [--native PROGRAM]

Runs the trial (root ADR 0883) and writes WORK/results.json and lines to read.
--native writes DIR (WORK/expected) with the native program first; every
output of the wasm is compared with the file of that name there.
"""
import argparse, json, os, platform, re, subprocess, time
a = argparse.ArgumentParser()
for n in ('host', 'wasm', 'cases', 'work'): a.add_argument(n)
a.add_argument('--expected'); a.add_argument('--native')
a.add_argument('--chosen', action='store_true', help='only the limits that the ADR chooses')
a.add_argument('--limits', action='store_true', help='only the manuscripts that reach a limit')
o = a.parse_args()
os.makedirs(o.work, exist_ok=True)
R = {'platform': platform.platform(), 'machine': platform.machine(), 'cpus': os.cpu_count(), 'compile': {}, 'native': {}, 'runs': []}
at = lambda *p: os.path.join(o.work, *p)
def said(*x): print(*x, flush=True)
def sh(cmd, env=None, limit=900):
    t = time.time()
    try: p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=limit, env=dict(os.environ, **(env or {})))
    except subprocess.TimeoutExpired: return -99, 'TIMEOUT', time.time() - t
    return p.returncode, (p.stdout + p.stderr).decode('utf-8', 'replace').replace('\r', ''), time.time() - t
said('platform', R['platform'], R['machine'], R['cpus'], 'CPUs')
cases = sorted(f[:-4] for f in os.listdir(o.cases) if f.endswith('.tex'))
if o.limits: cases = [c for c in cases if re.search(r'29$|60$|^tower|^thesis$', c)]
heavy = [c for c in cases if re.search(r'29$|60$|^tower|^q1m', c)]
if o.native:
    o.expected = at('expected'); os.makedirs(o.expected, exist_ok=True)
    for c in cases:
        out = os.path.join(o.expected, c + '.out')
        r, text, wall = sh([o.native, os.path.join(o.cases, c + '.tex'), out, '+RTS', '-M4g', '-t' + at('rts.txt'), '--machine-readable'])
        stats = dict(re.findall(r'"([a-zA-Z_]+)", "([\d.]+)"', open(at('rts.txt')).read())) if os.path.exists(at('rts.txt')) else {}
        R['native'][c] = {'exit': r, 'wall': round(wall, 2), 'cpu': float(stats.get('total_cpu_seconds', stats.get('mutator_cpu_seconds', 0))), 'rss_mb': int(stats.get('peak_megabytes_allocated', 0)), 'said': text[:200]}
        if r != 0 and os.path.exists(out): os.remove(out)
        said('native', c, R['native'][c])
for name, flags in (('fuel', 'f'),) if o.limits or o.chosen else (('fuel', 'f'), ('fuel+epoch', 'fe'), ('fuel, small', 'fs'), ('none', '-'), ('fuel, parallel', 'fj'), ('fuel, pulley', 'fp')):
    out = at('m-%s.cwasm' % flags)
    r, text, wall = sh([o.host, 'compile', flags, o.wasm, out])
    R['compile'][name] = {'exit': r, 'wall': round(wall, 2), 'bytes': os.path.getsize(out) if r == 0 else 0, 'said': text[:1500]}
    said('compile', name, r, '%.2f s' % wall, text.split('\n')[0][:200])
def run(case, flags, *opts, env=None, module=None):
    out = at('out.bin')
    if os.path.exists(out): os.remove(out)
    e = dict({'SHOW': '1'}, **(env or {}))
    r, text, wall = sh([o.host, 'run', flags, module or at('m-%s.cwasm' % flags), os.path.join(o.cases, case + '.tex'), out] + list(opts), e)
    m = {k: float(v) for k, v in re.findall(r'(load|init|cpu|init-fuel|instantiate-fuel|fuel|asked|wasm-memory|rss)=([\d.]+)', text)}
    how = re.search(r'(stopped: [^=]*?|ok) cpu=', text)
    want = os.path.join(o.expected, case + '.out') if o.expected else ''
    same = open(out, 'rb').read() == open(want, 'rb').read() if r == 0 and os.path.exists(want) and os.path.exists(out) else None
    rec = {'case': case, 'flags': flags, 'opts': list(opts), 'env': env or {}, 'exit': r, 'how': how[1] if how else text[-300:], 'same': same, 'wall': round(wall, 2), **m}
    if how and how[1] != 'ok': rec['said'] = text[:300]
    R['runs'].append(rec)
    said('run', case, flags, ' '.join(opts), '|', rec['how'], '| same', same, '|', ' '.join('%s=%g' % kv for kv in m.items()), 'wall=%.2f' % wall)
    json.dump(R, open(at('results.json'), 'w'), ensure_ascii=False, indent=1)
said('== every manuscript, 4 GiB')
for c in cases:
    if c not in heavy: run(c, 'f')
if o.chosen:
    said('== the limits of the ADR')
    for c in heavy: run(c, 'f', 'memory=1024', 'fuel=300000000000')
    raise SystemExit
said('== variants')
for c in () if o.limits else ('thesis', 'thesis4'):
    for v in ('-', 'fe', 'fs', 'fp'): run(c, v)
    for m in ('128', '256', '512', '1024'): run(c, 'f', 'memory=' + m)
if not o.limits:
    run('thesis', 'f', env={'MEM': '1'})
    run('thesis', 'f', env={'MEM': '1'}, module=o.wasm)
    run('empty', 'f', env={'CALLS': '1'})
said('== limits')
for c in heavy:
    for m in ('1024', '2048', '4096'): run(c, 'f', 'memory=' + m, 'fuel=2000000000000')
if o.limits: raise SystemExit
for _ in range(2): run('q60', 'f', 'memory=4096', 'fuel=10000000000')
run('q60', 'fe', 'ms=3000')
for _ in range(2): run('empty', 'f', 'fuel=10000000000', 'spin')
run('empty', 'fe', 'ms=3000', 'spin')
json.dump(R, open(at('results.json'), 'w'), ensure_ascii=False, indent=1)
