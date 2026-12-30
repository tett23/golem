"""run.py ROUNDS BOOKS(comma) BIN[@TRIALS]... : (RTSN=N1 by default; RTSN= for the binary's own) interleaved warm builds with +RTS -N1 -s; appends it/runs.tsv"""
import sys,os,re,subprocess,hashlib,glob,json
P='/private/tmp/claude-clones/ps-logs/';I=P+'it/'
rounds,books,*bins=sys.argv[1:]
def sha(f):return hashlib.sha256(open(f,'rb').read()).hexdigest()[:10]
for i in range(int(rounds)):
  for n in books.split(','):
    for spec in bins:
        b,_,tr=spec.partition('@')
        cwd=I+n;env={**os.environ,'XDG_CACHE_HOME':I+'xdg'};env.pop('GOLEM_POC_FLOW_CACHE',None);env['GOLEM_POC_IR']=tr
        tm=I+f'tm-{spec}-{n}-{i}.json'
        if os.path.exists(tm):os.remove(tm)
        r=subprocess.run(['/usr/bin/time','-l',P+'bin20/'+b,'build','--target','pdf','--format','json','--no-notices','--source-map','--timings',tm,'--timings-detail','+RTS',*(['-'+os.environ.get('RTSN','N1')] if os.environ.get('RTSN','N1') else []),'-s','-RTS'],cwd=cwd,env=env,capture_output=True,text=True)
        s=r.stderr
        def g(p):
            m=re.search(p,s);return float(m.group(1).replace(',','')) if m else float('nan')
        fs=sorted(glob.glob(cwd+'/build/pdf/*.pdf')+glob.glob(cwd+'/build/pdf/*.json'))
        h=hashlib.sha256(''.join(sha(f) for f in fs).encode()).hexdigest()[:10]
        c={}
        def walk(x):
            c[x['phase']]=c.get(x['phase'],0)+x['selfCpuNs']/1e9
            for y in x['children']:walk(y)
        try:walk(json.load(open(tm))['root'])
        except Exception as e:print(e)
        st=' '.join(f"{k.split('.')[-1]}={v:.2f}" for k,v in c.items() if k in('layout.compose','layout.flow','layout.paginate','pdf.draw','pdf.serialize'))
        row=f"{n}\t{spec}\tN={os.environ.get('RTSN','N1')}\texit={r.returncode}\tG={g(r'(\d+)  instructions')/1e9:.2f}\talloc={g(r'([\d,]+) bytes allocated')/1e9:.3f}\tcopied={g(r'([\d,]+) bytes copied')/1e9:.2f}\tmut={g(r'MUT +time +([\d.]+)s')}\tgc={g(r'GC +time +([\d.]+)s')}\trss={g(r'(\d+)  maximum')/1e6:.0f}\t{st}\tout={h}\tload={os.getloadavg()[0]:.0f}"
        open(I+'runs.tsv','a').write(row+'\n');print(row,flush=True)
        if 'IRCOUNT' in s:open(I+f'ircount-{n}.txt','w').write(s)
        if r.returncode:print(r.stdout[-500:],s[:500])
